# The Ostrich Effect: U.S. Golf Course Land Valuation

**Econ 732 Capstone Archive (Spring 2026) & *Land Economics* Replication Repository**

**Author:** Michael Manolakis (University of Hawaiʻi at Mānoa)  
**Advisor:** Prof. Justin Tyndall

This repository contains the spatial, econometric, and visualization code for *The Ostrich Effect*, serving as both the computational archive for the Spring 2026 Econ 732 capstone thesis (*The Ostrich Effect: Ignoring the Opportunity Cost of U.S. Golf Courses — A Highest and Best Use Valuation with a Honolulu County Validation Study*) and the replication package for the accompanying *Land Economics* manuscript.

---

## 1. Overview & Headline Findings

### National Inventory & Acreage
- **Sample:** **16,297** U.S. golf courses across all 50 states:
  - **11,604** (~71.2%) directly matched to OpenStreetMap (OSM) course boundary polygons.
  - **4,688** (~28.8%) with missing polygon acreage, imputed via Multiple Imputation by Chained Equations (MICE, `M = 100`).
  - **5** (~0.03%) matched via U.S. Census `tigris` Area Landmarks fallback.
- **Pooled Acreage (R MICE, `M = 100`):** **2,304,276 acres** (~2.30 million acres; 99% CI: `2,293,232–2,315,319`, $t_{99} = 2.6264$):
  - **Metropolitan Counties (RUCC 1–3):** **1,705,653 acres** (~74.0%; 99% CI: `1,697,031–1,714,274`).
  - **Non-Metropolitan Counties (RUCC 4–9):** **598,623 acres** (~26.0%; 99% CI: `591,190–606,056`).

### National Benchmark Valuation (2022 USD)
- **Gross National Benchmark (`M = 100` R MICE pooled):** **\$935.036 billion** (~**\$935B**).
- **Doubly-Observed Subset (no imputation, `N = 10,925`):** ~**\$790 billion** (~**84.5%** of the pooled aggregate). Courses requiring at least one imputed input (`32.9%` of courses) account for `15.5%` of total value.
- **Sensitivity to Proportional Reductions (Bulk-Discount Band):**
  - `25%` reduction: **\$701B** | `35%` reduction: **\$608B** | `60%` reduction: **\$374B**  
  - *(In the capstone thesis, this `25%–60%` band is presented as a standard land-residual bulk-discount range of `\$374B–\$702B` with a `\$608B` central anchor; the journal manuscript treats these as illustrative proportional reductions rather than estimated conversion costs.)*
- **Geographic Concentration:** Five states account for over half of the national total: California (**\$294.4B**), Florida (**\$112.3B**), New York (**\$52.9B**), Texas (**\$38.0B**), and Hawaii (**\$35.4B**). The top five counties are Los Angeles (**\$50.1B**), Orange (**\$38.5B**), Santa Clara (**\$33.8B**), Honolulu (**\$31.3B**), and San Diego (**\$30.6B**).

### Descriptive Log-Benchmark Regression (R MICE-Pooled, `M = 100`)
- **Full-Sample OLS (`N = 16,292`, mean `R² = 0.6987`):**  
  $$\ln(B_i) = 12.223\text{ (SE }0.042\text{)} + 0.053\text{ (SE }0.003\text{)} \cdot \text{Holes}_i + 4.005\text{ (SE }0.022\text{)} \cdot \text{Metropolitan}_i \quad (\text{all } p < 0.001)$$
- **Observed-Acreage Subset (`N = 10,925`):** The `Holes` coefficient is **0.038** (`p < 0.001`) when excluding imputed acreage.
- **Interpretation:** The `Metropolitan` indicator (`4.005`, $\exp(4.005) \approx 55\times$) reflects the county-level FHFA residential versus USDA agricultural per-acre valuation split rather than a causal urban land premium.

### Honolulu County Micro-Study (36 Courses, 1,072 TMK Parcels)
- **Measured Footprint & Aggregate Comparison:** **5,810.08 acres** (OSM polygons intersected with the Honolulu cadastre; `5,845.05` acres in the zoning-district intersection). Evaluated at the 2022 Honolulu County FHFA residential rate (**\$4,952,600/acre**), the parcel-intersected Oahu aggregate is **\$28.78B** (compared with **\$31.30B** in the unclipped national county table).
- **The Preservation Paradox (Oahu Zoning Composition):**
  - **Preservation & Federal/Military (`81.0%`, ~\$23.30B):** `P-2` General Preservation (`3,209 ac`, `54.9%`), `F-1` Federal/Military (`1,002 ac`, `17.1%`), `P-1` Restricted Preservation (`523 ac`, `9.0%`).
  - **Agricultural (`14.3%`, ~\$4.11B):** `AG-1` and `AG-2` (`836 ac`).
  - **Resort, Residential & Other (`4.75%`, ~\$1.37B):** (`275 ac`) — the share legally compatible with residential redevelopment under existing zoning.
- **Tax Assessment Gap (2022 Matched Vintage):**
  - Preservation-classified golf parcels are assessed at **\$142,487/acre** at Waialae Country Club (`2.9%` of the county FHFA rate; `34.8x` model-to-assessed ratio) and **\$66,899/acre** at Turtle Bay (`1.35%` of the FHFA rate; `74.0x` ratio).
  - Within Turtle Bay alone, Resort-zoned golf parcels are assessed at **\$380,520/acre** versus **\$66,899/acre** for Preservation parcels (**5.7x** difference, excluding hotel parcel TMK `57001046`). Dual-class single-record parcels (TMK `56003059` and TMK `57001048`) exhibit **45x** and **206x** assessment ratios across Preservation versus Hotel-and-Resort portions on the same tax record.

---

## 2. Capstone Archive vs. *Land Economics* Scope

| Dimension | Capstone Thesis (Spring 2026) | *Land Economics* Manuscript |
| :--- | :--- | :--- |
| **Valuation Terminology** | "Gross HBU opportunity cost" (`$935B`) with `$374B–$702B` bulk-discount range (`$608B` central) | "Gross benchmark value" (`$935B`); proportional reductions treated as illustrative arithmetic sensitivity |
| **Canonical Implementation** | Cross-language parity across R, Python, and Julia | **R (`mice`, `M = 100`)** canonical pipeline; Python and Julia preserved as capstone archive |
| **Specification Focus** | County-level FHFA/USDA baseline, Oahu parcel/zoning validation, and pooled urban-indicator OLS | Moves mechanical urban-indicator OLS to Appendix; pairs national baseline with Oahu validation and supply-constraint analysis |

---

## 3. Repository Structure

The canonical publication pipeline is implemented in **R** (`Phase_1.R` through `Phase_6.R`). Independent **Python** and **Julia** implementations from the capstone cross-language verification are preserved alongside the R scripts.

- [`packages/`](./packages) — Language-specific dependency bundles for isolated installation:
  - [`packages/r/`](./packages/r) (`ostrichR`: `DESCRIPTION`) — Canonical R dependencies.
  - [`packages/python/`](./packages/python) (`ostrich-py`: `pyproject.toml`, `requirements.txt`) — Python parity dependencies.
  - [`packages/julia/`](./packages/julia) (`OstrichJl`: `Project.toml`) — Julia parity dependencies.
- [`00 - Data Sources/`](./00%20-%20Data%20Sources) — Raw, read-only source datasets (`00 - Original Data/` and county-level reference files).
- [`Phase 0 Packages and Details/`](./Phase%200%20Packages%20and%20Details) — Package installation and environment documentation (`install_packages.R`, `packages.qmd`, `purpose.qmd`, plus `install_packages.py` and `install_packages.jl`).
- [`Phase 1 Parsing/`](./Phase%201%20Parsing) — Course inventory ingestion, 2022 TIGER/Line county FIPS spatial join (`cb = FALSE`), and 5-digit zero-padding (`Phase_1.R`, `Phase_1.py`, `Phase_1.jl`).
- [`Phase 2 Spatial Polygons and True Acreage/`](./Phase%202%20Spatial%20Polygons%20and%20True%20Acreage) — OSM PBF polygon extraction, `5–1,500` acre filtering, `EPSG:5070` planar area calculation, and two-pass spatial join with `tigris` fallback (`Phase_2.R`, `Phase_2_Pass2_Name_Diagnostic.R`, `Phase_2.py`, `Phase_2.jl`).
- [`Phase 3 Economic Merge and MICE Imputation/`](./Phase%203%20Economic%20Merge%20and%20MICE%20Imputation) — FHFA residential and USDA agricultural land-value merge by 2023 RUCC, Random Forest MICE (`M = 100`), and Rubin's rules pooling (`Phase_3.R`, `Phase_3.py`, `Phase_3.jl`, `repool.py`).
- [`Phase 4 Econometric Modeling/`](./Phase%204%20Econometric%20Modeling) — Pooled log-benchmark OLS (`Phase_4.R`) and observed-acreage subset regression (`Phase_4_Observed_Subset_Regression.R`), plus `Phase_4.py` and `Phase_4.jl`.
- [`Phase 5 The Hawaii Micro-Case Study/`](./Phase%205%20The%20Hawaii%20Micro-Case%20Study) — Honolulu County TMK cadastre and zoning intersections, Preservation Paradox shares, and 2022 RPAD tax-assessment comparisons (`Phase_5.R`, `Phase_5_Assessment_By_Class.R`, `Phase_5_Assessment_Target_List.R`, `Phase_5_Assessment_Worksheet_Prep.R`, `Oahu_Course_Polygon_Crosswalk.csv`).
- [`Phase 6 Visualization/`](./Phase%206%20Visualization) — County choropleths, Lorenz curve, Oahu maps, and MICE convergence diagnostics (`Phase_6.R`, `Phase_6.jl`, `Final_Thesis_Figures/`, `QA_Verification/`).
- [`Phase 7 Documentation, Discussion and Write Up/`](./Phase%207%20Documentation,%20Discussion%20and%20Write%20Up) — Meta documentation, summaries, and LaTeX tables (`Meta_Documentation.qmd`, `Meta_Summary.qmd`, `8.141_Table1_Acreage.tex`, `8.241_Table2_Regression.tex`, `8.301_Table3_Hawaii_Geo.tex`).

---

## 4. Data Sources & Vintage (2022 Baseline)

All land-value benchmarks are aligned to **2022**, the most recent year with nationwide county-level coverage in both the residential and agricultural land-value series:

- **Golf Course Inventory:** 16,297 U.S. golf course point records.
- **Course Boundaries:** OpenStreetMap (OSM) PBF extract (`SHA-256: b9b431554b63c4d30ee2daf17d537dc983202212ab0e0592364c7da7a502bb4`).
- **Residential Land Prices:** Federal Housing Finance Agency (FHFA) county-level residential land-price panel (Davis, Larson, et al. 2021), 2022 vintage.
- **Agricultural Land Values:** USDA National Agricultural Statistics Service (NASS) county-level agricultural land values, 2022 vintage.
- **Urban/Rural Classification:** 2023 USDA Rural-Urban Continuum Codes (`RUCC 1–3` metropolitan; `RUCC 4–9` non-metropolitan).
- **County Geometries:** 2022 U.S. Census TIGER/Line county shapefiles (`cb = FALSE` for full coastal resolution).
- **Honolulu Micro-Study:** City & County of Honolulu Cadastral GeoPackage, Tax Roll CSV, Zoning GeoPackage (`EPSG:3760` reprojected to `EPSG:5070`), and 2022 Real Property Assessment Division (RPAD) parcel-level records.

---

## 5. Replication Instructions

1. **Install Dependencies (Choose Your Language):**
   - **R (Canonical):** `remotes::install_local("packages/r")` (or `Rscript "Phase 0 Packages and Details/install_packages.R"`).
   - **Python (Capstone Parity):** `pip install ./packages/python` (or `pip install -r packages/python/requirements.txt`).
   - **Julia (Capstone Parity):** `julia --project=packages/julia -e 'using Pkg; Pkg.instantiate()'` (or `julia "Phase 0 Packages and Details/install_packages.jl"`).
2. **Execute Pipeline Sequentially:** Run `Phase_1.R` through `Phase_6.R` in order from the repository root. Note that `Phase_3.R` executes `M = 100` Random Forest MICE imputations with a fixed random seed and requires substantial compute time and memory.
3. **Read-Only Raw Data:** Do not modify files inside `00 - Data Sources/`; all intermediate and final outputs are written within each `Phase` directory.
