# Phase 2 - Two-Tier Ellipsoidal Acreage Pipeline (Anti-Double-Counting)
# Master Script: Phase_2.R
#
# Fully self-contained - no bulk scripts required.
#
# Canonical Gate 1 Rules (2026-12-10):
#   Step 0  (OSM Parse):  Read canonical 2026-04-13 golf-course polygons from
#                         00 - Data Sources/Golf Course Data/Py_Phase2_OSM_Golf_Polygons.gpkg,
#                         transform to WGS84 (EPSG:4326), and compute exact
#                         ellipsoidal polygon areas via lwgeom::st_geod_area()
#                         (do NOT use s2 spherical area). Filter [5, 1500] acres.
#   Tier 1  (OSM Match):
#     - Pass 1 (st_intersects): Courses whose point falls inside a polygon claim it.
#       If a course falls inside multiple polygons, retain the largest polygon.
#       If k >= 2 courses fall inside the same polygon, split its physical acreage
#       proportionally by Holes (Holes_i / sum(Holes), falling back to 1/k if
#       any sharing course has missing/non-positive Holes).
#     - Pass 2 (<= 500 m ellipsoidal geodesic distance): Match remaining unmatched
#       courses ONLY against OSM polygons NOT claimed in Pass 1 (using an s2
#       600 m candidate screen followed by exact WGS84 ellipsoidal distance via
#       sf_use_s2(FALSE) + st_distance(), which dispatches to lwgeom::st_geod_distance).
#       If k >= 2 Pass-2 courses match the same unclaimed polygon within 500 m,
#       split its physical acreage proportionally by Holes (1/k fallback). Courses
#       whose only nearby polygon was already claimed in Pass 1 go to MICE_Target.
#   Tier 2  (MICE):       Label remaining unmatched rows "MICE_Target" (0 TIGER fallbacks).
#
# Reads:
#   00 - Data Sources/Golf Course Data/Py_Phase2_OSM_Golf_Polygons.gpkg
#   Phase 1 Parsing/Data/R/R_Phase1_Baseline_Golf_Valuation.csv
#
# Writes:
#   Phase 2 Spatial Polygons and True Acreage/Data/R/R_Phase2_OSM_Golf_Polygons.gpkg
#   Phase 2 Spatial Polygons and True Acreage/Data/R/R_Phase2_Acreage_Matched_v2.csv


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
  library(sf)
  library(lwgeom)
  library(this.path)
})


# === 2. GLOBALS & PATHS ===

MAX_NEAREST_M <- 500
CAND_SCREEN_M <- 600
MIN_ACRES     <- 5
MAX_ACRES     <- 1500
SQ_M_PER_ACRE <- 4046.8564224

SCRIPT_DIR <- this.path::this.dir()
ROOT_DIR   <- normalizePath(file.path(SCRIPT_DIR, ".."), mustWork = FALSE)

PROV_START <- Sys.time()
source(file.path(SCRIPT_DIR, "..", "provenance.R"))

OSM_GPKG_IN  <- file.path(ROOT_DIR, "00 - Data Sources", "Golf Course Data", "Py_Phase2_OSM_Golf_Polygons.gpkg")
OSM_GPKG_OUT <- file.path(SCRIPT_DIR, "Data", "R", "R_Phase2_OSM_Golf_Polygons.gpkg")
PHASE1_CSV   <- file.path(ROOT_DIR, "Phase 1 Parsing", "Data", "R",
                           "R_Phase1_Baseline_Golf_Valuation.csv")
OUT_CSV      <- file.path(SCRIPT_DIR, "Data", "R", "R_Phase2_Acreage_Matched_v2.csv")


# === 3. FUNCTIONS ===

print_separator <- function(char = "=") {
  cat(paste(rep(char, 80), collapse = ""), "\n")
}

#' Allocate polygon physical acreage across k sharing courses.
#' Uses Holes_i / sum(Holes) when all sharing courses have valid positive Holes,
#' otherwise falls back to equal 1/k shares so total assigned acreage equals 1.0x.
allocate_shared_acreage <- function(poly_acres, holes_vec) {
  k <- length(holes_vec)
  if (k <= 1L) return(poly_acres)
  if (all(!is.na(holes_vec) & holes_vec > 0)) {
    return(poly_acres * (holes_vec / sum(holes_vec)))
  }
  rep(poly_acres / k, k)
}


# === 4. EXECUTION ===

cat("\n")
print_separator()
cat("Phase 2 - Two-Tier Ellipsoidal Acreage Pipeline\n")
cat("Script: Phase_2.R (WGS84 lwgeom::st_geod_area + anti-double-counting)\n")
print_separator()
cat(sprintf("  Script dir      : %s\n", SCRIPT_DIR))
cat(sprintf("  Work dir        : %s\n", ROOT_DIR))
cat(sprintf("  Canonical GPKG  : %s\n", OSM_GPKG_IN))
cat(sprintf("  OSM GPKG out    : %s\n", OSM_GPKG_OUT))
cat(sprintf("  Phase 1 CSV     : %s\n", PHASE1_CSV))
cat(sprintf("  Output CSV      : %s\n", OUT_CSV))
cat("\n")

if (!file.exists(PHASE1_CSV)) stop("Required input not found:\n  ", PHASE1_CSV)
if (!file.exists(OSM_GPKG_IN)) stop("Required input not found:\n  ", OSM_GPKG_IN)


# STEP 0 - Load OSM Polygons & Compute WGS84 Ellipsoidal Areas

print_separator()
cat("STEP 0: Load OSM Golf Polygons & Compute WGS84 Ellipsoidal Areas\n")
print_separator()

sf_use_s2(FALSE)
osm_golf_sf <- st_read(OSM_GPKG_IN, quiet = TRUE) |>
  st_transform(4326) |>
  st_make_valid()

# [METHODOLOGY] WGS84 ellipsoidal polygon area (avoids s2 spherical bias in HI/AK)
osm_golf_sf$area_m2     <- as.numeric(lwgeom::st_geod_area(osm_golf_sf))
osm_golf_sf$osm_acreage <- osm_golf_sf$area_m2 / SQ_M_PER_ACRE

raw_count   <- nrow(osm_golf_sf)
osm_golf_sf <- osm_golf_sf |> filter(osm_acreage >= MIN_ACRES, osm_acreage <= MAX_ACRES)
osm_golf_sf$poly_idx <- seq_len(nrow(osm_golf_sf))
kept_count  <- nrow(osm_golf_sf)

cat(sprintf("  Raw GPKG polygons: %s\n", formatC(raw_count, big.mark = ",")))
cat(sprintf("  Dropped (< %d or > %d geod acres): %s\n",
            MIN_ACRES, MAX_ACRES, formatC(raw_count - kept_count, big.mark = ",")))
cat(sprintf("  Final polygon count: %s\n", formatC(kept_count, big.mark = ",")))

ac <- osm_golf_sf$osm_acreage
cat(sprintf("  osm_acreage (WGS84 ellipsoid): min=%.2f, median=%.2f, mean=%.2f, max=%.2f\n",
            min(ac), median(ac), mean(ac), max(ac)))

gpkg_dir <- dirname(OSM_GPKG_OUT)
if (!dir.exists(gpkg_dir)) dir.create(gpkg_dir, recursive = TRUE)
st_write(osm_golf_sf, OSM_GPKG_OUT, delete_dsn = TRUE, quiet = TRUE)
cat(sprintf("  [OK] Saved WGS84 GPKG -> %s\n", OSM_GPKG_OUT))


# TIER 1 - OSM Matching (Pass 1 + Unclaimed Pass 2 + Anti-Double-Counting)

print_separator()
cat("TIER 1: OSM Polygon Matching (Ellipsoidal & Anti-Double-Counting)\n")
print_separator()

baseline_df <- read_csv(PHASE1_CSV, show_col_types = FALSE) |>
  mutate(row_idx = row_number())
cat(sprintf("  Loaded %s courses from Phase 1\n", formatC(nrow(baseline_df), big.mark = ",")))

courses_sf <- st_as_sf(
  baseline_df,
  coords = c("Longitude", "Latitude"),
  crs    = 4326,
  remove = FALSE
)

# Pass 1: Point-in-polygon (st_intersects under s2 spherical exact topology)
cat("\n[Pass 1] Point-in-polygon st_intersects...\n")
sf_use_s2(TRUE)
intersects_result <- st_join(
  courses_sf,
  osm_golf_sf |> select(poly_idx, matched_osm_id = osm_id, poly_acres = osm_acreage),
  join = st_intersects,
  left = TRUE
)

# If a single course point intersects multiple polygons, keep the largest polygon
pass1_df <- st_drop_geometry(intersects_result) |>
  arrange(row_idx, desc(poly_acres)) |>
  filter(!duplicated(row_idx))

baseline_df$matched_poly_idx <- pass1_df$poly_idx
baseline_df$matched_osm_id   <- pass1_df$matched_osm_id
baseline_df$raw_poly_acres   <- pass1_df$poly_acres
baseline_df$match_pass       <- ifelse(!is.na(baseline_df$matched_poly_idx), "Pass1_Direct", NA_character_)

pass1_hits    <- sum(!is.na(baseline_df$matched_poly_idx))
claimed_polys <- unique(baseline_df$matched_poly_idx[!is.na(baseline_df$matched_poly_idx)])
cat(sprintf("  Pass 1 matched courses : %s (claiming %s unique polygons)\n",
            formatC(pass1_hits, big.mark = ","),
            formatC(length(claimed_polys), big.mark = ",")))

# Pass 2: Ellipsoidal geodesic distance <= 500 m against ONLY Pass-1-unclaimed polygons
cat(sprintf("\n[Pass 2] Ellipsoidal geodesic <= %d m (Pass-1-unclaimed polygons only)...\n",
            MAX_NEAREST_M))

miss_idx      <- which(is.na(baseline_df$matched_poly_idx))
osm_unclaimed <- osm_golf_sf |> filter(!poly_idx %in% claimed_polys)
cat(sprintf("  Courses unmatched after Pass 1 : %s\n", formatC(length(miss_idx), big.mark = ",")))
cat(sprintf("  Pass-1-unclaimed OSM polygons  : %s\n", formatC(nrow(osm_unclaimed), big.mark = ",")))

if (length(miss_idx) > 0 && nrow(osm_unclaimed) > 0) {
  miss_sf <- courses_sf[miss_idx, ]
  # Fast s2 spherical candidate screen at 600 m safely captures all <= 500 m ellipsoidal hits
  sf_use_s2(TRUE)
  cand_list <- st_is_within_distance(miss_sf, osm_unclaimed, dist = CAND_SCREEN_M)

  # Exact WGS84 ellipsoidal geodesic distances via sf_use_s2(FALSE) -> lwgeom::st_geod_distance
  sf_use_s2(FALSE)
  has_cands <- which(lengths(cand_list) > 0)
  cat(sprintf("  Candidates within %d m screen  : %s\n",
              CAND_SCREEN_M, formatC(length(has_cands), big.mark = ",")))

  for (pos in has_cands) {
    cands <- cand_list[[pos]]
    dists <- as.numeric(st_distance(miss_sf[pos, ], osm_unclaimed[cands, ]))
    min_i <- which.min(dists)
    if (dists[min_i] <= MAX_NEAREST_M) {
      orig_row <- miss_idx[pos]
      chosen   <- osm_unclaimed[cands[min_i], ]
      baseline_df$matched_poly_idx[orig_row] <- chosen$poly_idx
      baseline_df$matched_osm_id[orig_row]   <- chosen$osm_id
      baseline_df$raw_poly_acres[orig_row]   <- chosen$osm_acreage
      baseline_df$match_pass[orig_row]       <- "Pass2_NN_500m"
    }
  }
}

pass2_hits <- sum(baseline_df$match_pass == "Pass2_NN_500m", na.rm = TRUE)
cat(sprintf("  Pass 2 recoveries (<= %d m unclaimed): %s\n",
            MAX_NEAREST_M, formatC(pass2_hits, big.mark = ",")))

# Anti-double-counting split: split shared polygons proportionally by Holes (1/k fallback)
baseline_df$final_acreage <- NA_real_
matched_rows <- which(!is.na(baseline_df$matched_poly_idx))

split_df <- baseline_df[matched_rows, ] |>
  group_by(matched_poly_idx) |>
  mutate(
    poly_share_k  = n(),
    split_acreage = allocate_shared_acreage(first(raw_poly_acres), Holes)
  ) |>
  ungroup()

baseline_df$final_acreage[matched_rows] <- split_df$split_acreage
baseline_df$poly_share_k <- 0L
baseline_df$poly_share_k[matched_rows] <- split_df$poly_share_k

baseline_df$acreage_source <- ifelse(!is.na(baseline_df$final_acreage), "OSM", "MICE_Target")
baseline_df$match_pass[is.na(baseline_df$match_pass)] <- "MICE_Target"

n_shared_polys   <- sum(split_df$poly_share_k > 1 & !duplicated(split_df$matched_poly_idx))
n_shared_records <- sum(split_df$poly_share_k > 1)
unique_poly_sum  <- sum(split_df$raw_poly_acres[!duplicated(split_df$matched_poly_idx)])
assigned_ac_sum  <- sum(baseline_df$final_acreage, na.rm = TRUE)

cat("\n--- Anti-Double-Counting Verification ---\n")
cat(sprintf("  Total OSM matched courses   : %s (Pass 1: %s | Pass 2: %s)\n",
            formatC(length(matched_rows), big.mark = ","),
            formatC(pass1_hits, big.mark = ","),
            formatC(pass2_hits, big.mark = ",")))
cat(sprintf("  Unique OSM polygons matched : %s\n",
            formatC(length(unique(split_df$matched_poly_idx)), big.mark = ",")))
cat(sprintf("  Shared polygons (split <=1x): %d polygons (%d course records)\n",
            n_shared_polys, n_shared_records))
cat(sprintf("  Sum of unique matched polys : %.4f acres\n", unique_poly_sum))
cat(sprintf("  Sum of assigned final_ac    : %.4f acres (diff = %.2e)\n",
            assigned_ac_sum, abs(assigned_ac_sum - unique_poly_sum)))
cat(sprintf("  MICE_Target courses         : %s\n",
            formatC(sum(baseline_df$acreage_source == "MICE_Target"), big.mark = ",")))

acreage_df <- baseline_df |>
  select(-row_idx)

out_dir <- dirname(OUT_CSV)
if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
write_csv(acreage_df, OUT_CSV)

cat(sprintf("\n  [OK] Saved -> %s (%s rows, %d cols)\n",
            OUT_CSV, formatC(nrow(acreage_df), big.mark = ","), ncol(acreage_df)))
print_separator()
cat("PHASE 2 COMPLETE\n")
print_separator()

record_provenance("Phase 2", "Phase_2.R", SCRIPT_DIR, PROV_START, n_workers = 1L)
