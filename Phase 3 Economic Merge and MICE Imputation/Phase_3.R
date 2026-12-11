# Purpose: Canonical Phase 3 pipeline - hardware-independent MICE imputation
#          (m=100, Random Forest via ranger, fixed seed=42, sequential mice())
#          followed by Rubin's Rules pooling (v_w = 0, t-distribution df = M-1).
# Inputs:  Phase 2 Spatial Polygons and True Acreage/Data/R/R_Phase2_Acreage_Matched_v2.csv
# Outputs: Data/R/R_Imputed_Dataset_{1..100}.csv
#          Data/R/R_mice_mids.rds
#          Data/R/R_MICE_Convergence_Diagnostics.csv
#          Data/R/R_Imputed_Manifest_SHA256.csv
#          Data/R/R_Rubins_Rules_Summary.csv
#          Data/R/R_National_Acreage_Summary.csv


# === 1. LIBRARIES ===

local({
  cmd_args <- commandArgs(trailingOnly = FALSE)
  m <- grep("^--file=", cmd_args)
  if (length(m) == 0) return(invisible(NULL))
  script_path <- normalizePath(sub("^--file=", "", cmd_args[m]))
  proj_dir <- dirname(dirname(script_path))
  activate_r <- file.path(proj_dir, "renv", "activate.R")
  if (file.exists(activate_r)) {
    Sys.setenv(RENV_PROJECT = proj_dir)
    source(activate_r)
  }
})

suppressPackageStartupMessages({
  library(wooldridge)
  library(tidyverse)
  library(mice)
  library(digest)
  library(this.path)
})


# === 2. GLOBALS & PATHS ===

SCRIPT_DIR <- this.path::this.dir()
PROV_START <- Sys.time()
source(file.path(SCRIPT_DIR, "..", "provenance.R"))

INPUT_CSV <- file.path(
  SCRIPT_DIR, "..",
  "Phase 2 Spatial Polygons and True Acreage",
  "Data", "R",
  "R_Phase2_Acreage_Matched_v2.csv"
)
OUT_DIR         <- file.path(SCRIPT_DIR, "Data", "R")
OUT_MIDS        <- file.path(OUT_DIR, "R_mice_mids.rds")
OUT_DIAG_CSV    <- file.path(OUT_DIR, "R_MICE_Convergence_Diagnostics.csv")
OUT_MANIFEST    <- file.path(OUT_DIR, "R_Imputed_Manifest_SHA256.csv")
OUT_CSV         <- file.path(OUT_DIR, "R_Rubins_Rules_Summary.csv")
OUT_ACREAGE_CSV <- file.path(OUT_DIR, "R_National_Acreage_Summary.csv")

M           <- 100L
MAXIT       <- 10L
SEED        <- 42L
IMPUTE_COLS <- c("final_acreage", "Baseline_Value_Per_Acre")
PREDICTORS  <- c("Holes", "Ownership_Type", "county_type", "Longitude", "Latitude")
ID_COLS     <- c("course_id", "Course_Name", "FIPS", "County_Name", "State_Abbr",
                 "RUCC_2023", "acreage_source", "match_pass", "matched_osm_id",
                 "poly_share_k")


# === 3. FUNCTIONS ===

pool_acreage <- function(x) {
  q_bar <- mean(x)
  v_b   <- var(x)
  se    <- sqrt(v_b + v_b / length(x))
  df    <- length(x) - 1L
  t95   <- qt(0.975, df)
  t99   <- qt(0.995, df)
  list(
    mean    = q_bar,
    sd_b    = sqrt(v_b),
    se      = se,
    ci95_lo = q_bar - t95 * se,
    ci95_hi = q_bar + t95 * se,
    ci99_lo = q_bar - t99 * se,
    ci99_hi = q_bar + t99 * se
  )
}


# === 4. EXECUTION ===

cat("\n=== STEP 1: HARDWARE-INDEPENDENT MICE IMPUTATION ===\n")
cat("Loading data from:", INPUT_CSV, "\n")
if (!file.exists(INPUT_CSV)) stop("[FATAL] Input file not found: ", INPUT_CSV)

dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)

acreage_df <- read.csv(INPUT_CSV, stringsAsFactors = FALSE) |>
  mutate(FIPS = str_pad(as.character(FIPS), width = 5, pad = "0"))

cat(sprintf("Loaded %d rows x %d cols\n", nrow(acreage_df), ncol(acreage_df)))
cat(sprintf("  Missing final_acreage          : %d\n", sum(is.na(acreage_df$final_acreage))))
cat(sprintf("  Missing Baseline_Value_Per_Acre: %d\n", sum(is.na(acreage_df$Baseline_Value_Per_Acre))))

imp_df <- acreage_df[, c(PREDICTORS, IMPUTE_COLS)]
imp_df$Ownership_Type <- factor(imp_df$Ownership_Type)
imp_df$county_type    <- factor(imp_df$county_type)

method_vec <- setNames(rep("", ncol(imp_df)), names(imp_df))
method_vec[IMPUTE_COLS] <- "rf"

cat(sprintf("Running sequential mice::mice(m=%d, maxit=%d, method='rf', seed=%d)...\n",
            M, MAXIT, SEED))
set.seed(SEED)
imputed_mids <- mice(
  data      = imp_df,
  m         = M,
  method    = method_vec,
  maxit     = MAXIT,
  seed      = SEED,
  printFlag = TRUE
)

cat("Logged events:\n")
print(imputed_mids$loggedEvents)

saveRDS(imputed_mids, OUT_MIDS)
cat(sprintf("[OK] Saved mids object -> %s\n", OUT_MIDS))

# Export convergence diagnostics (chainMean and chainVar across iterations & chains)
diag_rows <- list()
for (v in IMPUTE_COLS) {
  cm <- imputed_mids$chainMean[v, , ]
  cv <- imputed_mids$chainVar[v, , ]
  for (it in seq_len(ncol(cm))) {
    diag_rows[[length(diag_rows) + 1L]] <- tibble(
      variable    = v,
      iteration   = it,
      mean_across_chains = mean(cm[, it], na.rm = TRUE),
      sd_across_chains   = sd(cm[, it], na.rm = TRUE),
      var_mean_within    = mean(cv[, it], na.rm = TRUE)
    )
  }
}
diag_df <- bind_rows(diag_rows)
write_csv(diag_df, OUT_DIAG_CSV)
cat(sprintf("[OK] Saved convergence diagnostics -> %s\n", OUT_DIAG_CSV))

# Save all M = 100 completed datasets and verify row counts + zero NAs + SHA-256
bvpa_obs_flag <- !is.na(acreage_df$Baseline_Value_Per_Acre)
manifest_rows <- vector("list", M)

for (i in seq_len(M)) {
  comp <- complete(imputed_mids, i)
  comp$final_acreage           <- pmax(comp$final_acreage, 0)
  comp$Baseline_Value_Per_Acre <- pmax(comp$Baseline_Value_Per_Acre, 0)

  out_df <- bind_cols(
    acreage_df[, intersect(ID_COLS, names(acreage_df))],
    tibble(bvpa_observed = bvpa_obs_flag),
    comp
  )

  if (nrow(out_df) != nrow(acreage_df)) stop("Row count mismatch in imputation ", i)
  if (anyNA(out_df$final_acreage) || anyNA(out_df$Baseline_Value_Per_Acre)) {
    stop("Remaining NA detected in imputation ", i)
  }

  dataset_file <- file.path(OUT_DIR, sprintf("R_Imputed_Dataset_%d.csv", i))
  write.csv(out_df, dataset_file, row.names = FALSE)

  manifest_rows[[i]] <- tibble(
    imputation = i,
    file       = basename(dataset_file),
    rows       = nrow(out_df),
    na_acreage = sum(is.na(out_df$final_acreage)),
    na_bvpa    = sum(is.na(out_df$Baseline_Value_Per_Acre)),
    sha256     = digest::digest(file = dataset_file, algo = "sha256")
  )
}

manifest_df <- bind_rows(manifest_rows)
write_csv(manifest_df, OUT_MANIFEST)
cat(sprintf("[OK] Saved %d imputed datasets and SHA-256 manifest -> %s\n", M, OUT_MANIFEST))


# --- Step 2: Rubin's Rules Pooling (National Dollar Aggregate) ---

cat("\n=== STEP 2: RUBIN'S RULES POOLING ===\n")
aggregates      <- numeric(M)
acreage_totals  <- numeric(M)
acreage_by_type <- vector("list", M)
value_by_type   <- vector("list", M)

for (i in seq_len(M)) {
  filepath <- file.path(OUT_DIR, sprintf("R_Imputed_Dataset_%d.csv", i))
  df <- read_csv(filepath, show_col_types = FALSE) |>
    mutate(Total_Opportunity_Cost = final_acreage * Baseline_Value_Per_Acre)

  aggregates[i]     <- sum(df$Total_Opportunity_Cost)
  acreage_totals[i] <- sum(df$final_acreage)

  by_ct <- df |>
    group_by(county_type) |>
    summarise(
      acreage = sum(final_acreage),
      value   = sum(Total_Opportunity_Cost),
      .groups = "drop"
    ) |>
    mutate(imputation = i)

  acreage_by_type[[i]] <- by_ct |> select(county_type, acreage, imputation)
  value_by_type[[i]]   <- by_ct |> select(county_type, value, imputation)
  rm(df); gc()
}

q_bar   <- mean(aggregates)
v_w     <- 0
v_b     <- var(aggregates)
v_t     <- v_w + v_b + v_b / M
se      <- sqrt(v_t)
df_dof  <- M - 1L
t95     <- qt(0.975, df_dof)
t99     <- qt(0.995, df_dof)
ci95_lo <- q_bar - t95 * se
ci95_hi <- q_bar + t95 * se
ci99_lo <- q_bar - t99 * se
ci99_hi <- q_bar + t99 * se

cat("\n=== RUBIN'S RULES RESULTS (v_w=0, t-distribution, df=99) ===\n")
cat(sprintf("  Pooled Aggregate National Value:  $%10.3f B ($%s)\n",
            q_bar / 1e9, formatC(q_bar, format = "f", digits = 2, big.mark = ",")))
cat(sprintf("  Between-Imputation Variance (v_b): %.4e\n", v_b))
cat(sprintf("  Total Variance (v_t):              %.4e\n", v_t))
cat(sprintf("  Standard Error:                    $%10.3f B\n", se / 1e9))
cat(sprintf("  95%% CI:                            $%10.3f B - $%10.3f B\n", ci95_lo / 1e9, ci95_hi / 1e9))
cat(sprintf("  99%% CI:                            $%10.3f B - $%10.3f B\n", ci99_lo / 1e9, ci99_hi / 1e9))

pooled_df <- data.frame(
  Metric = c(
    "Pooled Aggregate National Value ($)",
    "Pooled Aggregate National Value ($B)",
    "Within-Imputation Variance (v_w)",
    "Between-Imputation Variance (v_b)",
    "Total Variance (v_t)",
    "Standard Error ($)",
    "Degrees of Freedom",
    "99% CI Lower ($B)",
    "99% CI Upper ($B)",
    "95% CI Lower ($B)",
    "95% CI Upper ($B)",
    paste0("Dataset ", seq_len(M), " Aggregate ($B)")
  ),
  Value = c(
    format(q_bar, big.mark = ",", scientific = FALSE),
    sprintf("%.3f", q_bar / 1e9),
    sprintf("%.4e", v_w),
    sprintf("%.4e", v_b),
    sprintf("%.4e", v_t),
    format(se, big.mark = ",", scientific = FALSE),
    sprintf("%d", df_dof),
    sprintf("%.3f", ci99_lo / 1e9),
    sprintf("%.3f", ci99_hi / 1e9),
    sprintf("%.3f", ci95_lo / 1e9),
    sprintf("%.3f", ci95_hi / 1e9),
    sprintf("%.3f", aggregates / 1e9)
  )
)
write_csv(pooled_df, OUT_CSV)

nat_pool_ac  <- pool_acreage(acreage_totals)
all_by_type  <- bind_rows(acreage_by_type)
type_pool_ac <- all_by_type |>
  group_by(county_type) |>
  summarise(
    pooled_acres = mean(acreage),
    sd_b         = sd(acreage),
    ci95_lo      = pool_acreage(acreage)$ci95_lo,
    ci95_hi      = pool_acreage(acreage)$ci95_hi,
    ci99_lo      = pool_acreage(acreage)$ci99_lo,
    ci99_hi      = pool_acreage(acreage)$ci99_hi,
    .groups      = "drop"
  ) |>
  arrange(desc(pooled_acres))

acreage_summary_df <- bind_rows(
  tibble(
    Category          = "National Total",
    County_Type       = "All",
    Pooled_Acres      = round(nat_pool_ac$mean, 2),
    SD_Between        = round(nat_pool_ac$sd_b, 4),
    CI_95_Lower_Acres = round(nat_pool_ac$ci95_lo, 2),
    CI_95_Upper_Acres = round(nat_pool_ac$ci95_hi, 2),
    CI_99_Lower_Acres = round(nat_pool_ac$ci99_lo, 2),
    CI_99_Upper_Acres = round(nat_pool_ac$ci99_hi, 2)
  ),
  type_pool_ac |>
    transmute(
      Category          = "By County Type",
      County_Type       = as.character(county_type),
      Pooled_Acres      = round(pooled_acres, 2),
      SD_Between        = round(sd_b, 4),
      CI_95_Lower_Acres = round(ci95_lo, 2),
      CI_95_Upper_Acres = round(ci95_hi, 2),
      CI_99_Lower_Acres = round(ci99_lo, 2),
      CI_99_Upper_Acres = round(ci99_hi, 2)
    )
)
write_csv(acreage_summary_df, OUT_ACREAGE_CSV)

cat(sprintf("\n[OK] Saved -> %s\n", OUT_CSV))
cat(sprintf("[OK] Saved -> %s\n", OUT_ACREAGE_CSV))
cat(sprintf("Total U.S. Golf Acreage: %.2f acres (95%% CI: %.2f - %.2f)\n",
            nat_pool_ac$mean, nat_pool_ac$ci95_lo, nat_pool_ac$ci95_hi))

record_provenance("Phase 3", "Phase_3.R", SCRIPT_DIR, PROV_START,
                  M = M, maxit = MAXIT, n_workers = 1L, seed = SEED)
