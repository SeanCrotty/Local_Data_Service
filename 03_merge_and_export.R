# =============================================================================
# 03_merge_and_export.R
# Joins ACS + LODES data, computes final metrics, exports GeoJSON for tiling
# Output: output/texas_tracts_full.geojson
#         output/texas_tracts_full.rds  (for future R analysis)
# =============================================================================

library(sf)
library(dplyr)
library(stringr)
library(jsonlite)

dir.create("data",   showWarnings = FALSE)
dir.create("output", showWarnings = FALSE)

# =============================================================================
# LOAD
# =============================================================================

message("Loading ACS data...")
acs   <- readRDS("data/acs_texas_tracts.rds")
message("  ", nrow(acs), " tracts with geometry")

# Ensure tract name column exists as NAME for downstream logic
if (!"NAME" %in% names(acs)) {
  fallback_name_col <- intersect(c("NAMELSAD", "NAM", "name", "namelsad"), names(acs))
  if (length(fallback_name_col) == 0) {
    stop("ACS data missing tract name field (expected NAME/NAMELSAD/NAM). Re-run 01_download_acs.R.")
  }
  acs <- acs %>% mutate(NAME = .data[[fallback_name_col[1]]])
}

message("Loading LODES data...")
lodes <- readRDS("data/lodes_texas_tracts.rds")
message("  ", nrow(lodes), " employment records")

# =============================================================================
# JOIN
# ACS has geometry; LODES does not — left join preserves all ACS tracts
# =============================================================================

message("Merging datasets...")

combined <- acs %>%
  left_join(
    st_drop_geometry(lodes),
    by = "GEOID"
  )

message("Combined dataset: ", nrow(combined), " tracts, ", ncol(combined), " columns")

# =============================================================================
# ADDITIONAL DERIVED METRICS REQUIRING BOTH DATASETS
# =============================================================================

combined <- combined %>%
  mutate(
    # Employment density: jobs per sq km (requires area from ACS + jobs from LODES)
    employment_density  = if_else(area_sqkm > 0, jobs_total / area_sqkm, NA_real_),
    pop_density         = if_else(area_sqkm > 0, total_pop / area_sqkm, NA_real_),

    # Classification helpers for map symbology
    employment_center_type = case_when(
      is.na(jobs_to_workers_ratio)     ~ "No data",
      jobs_to_workers_ratio >= 3       ~ "Major employment center",
      jobs_to_workers_ratio >= 1.5     ~ "Employment center",
      jobs_to_workers_ratio >= 0.75    ~ "Mixed use",
      jobs_to_workers_ratio >= 0.25    ~ "Residential",
      TRUE                             ~ "Low activity"
    ),

    # EDO-relevant composite: economic distress index
    # (simple average of standardized unemployment + poverty + low education)
    # We'll standardize these below
    economic_distress_raw = case_when(
      is.na(unemployment_rate) | is.na(pct_poverty) | is.na(pct_bachelors_plus) ~ NA_real_,
      TRUE ~ (unemployment_rate / 10) + (pct_poverty / 30) + ((100 - pct_bachelors_plus) / 70)
    ),

    # County name (extracted from NAME field for filtering)
    county_name = str_extract(NAME, "(?<=, ).*(?=, Texas)"),

    # Short tract label for popups
    tract_label = str_extract(GEOID, "[0-9]+$")
  )

# Normalize economic distress to 0-100 scale
distress_range <- range(combined$economic_distress_raw, na.rm = TRUE)
combined <- combined %>%
  mutate(
    economic_distress = if_else(
      !is.na(economic_distress_raw),
      (economic_distress_raw - distress_range[1]) /
        (distress_range[2] - distress_range[1]) * 100,
      NA_real_
    )
  ) %>%
  select(-economic_distress_raw)

# =============================================================================
# COLUMN ORDERING
# Put identifiers first, then key metrics, then all raw data
# This affects tooltip order in the web map
# =============================================================================

priority_cols <- c(
  # Identifiers
  "GEOID", "NAME", "county_name", "tract_label",

  # Key summary metrics (shown first in popups)
  "total_pop", "median_hh_income", "unemployment_rate",
  "pct_poverty", "pct_bachelors_plus", "economic_distress",

  # Employment
  "jobs_total", "employment_density", "jobs_to_workers_ratio",
  "dominant_job_sector", "employment_center_type",
  "pct_low_wage_jobs", "pct_high_wage_jobs",

  # Demographics
  "pct_hispanic", "pct_nh_white", "pct_nh_black", "pct_nh_asian",
  "pct_foreign_born",

  # Housing
  "pct_owner_occupied", "median_gross_rent", "median_home_value",
  "pct_rent_burdened",

  # Labor force
  "labor_force_part_rate", "pop_density", "area_sqkm"
)

# Get remaining columns not in priority list
other_cols <- setdiff(names(combined), c(priority_cols, "geometry"))

combined_ordered <- combined %>%
  select(all_of(priority_cols), all_of(other_cols), geometry)

# =============================================================================
# ROUND NUMERIC COLUMNS
# Reduces GeoJSON file size and keeps decimals clean
# =============================================================================

combined_final <- combined_ordered %>%
  mutate(across(where(is.numeric), ~ round(.x, 2)))

# =============================================================================
# EXPORT GEOJSON
# This is the input to tippecanoe
# =============================================================================

message("Writing GeoJSON...")
geojson_path <- "output/texas_tracts_full.geojson"

st_write(combined_final, geojson_path, delete_dsn = TRUE, quiet = TRUE)

file_size_mb <- file.size(geojson_path) / 1024^2
message("Saved: ", geojson_path)
message("File size: ", round(file_size_mb, 1), " MB")

# Also save as RDS for future R work
saveRDS(combined_final, "output/texas_tracts_full.rds")
message("Saved: output/texas_tracts_full.rds")

# =============================================================================
# SUMMARY STATS (useful for EDO briefing)
# =============================================================================

message("\n--- STATEWIDE SUMMARY ---")
summary_stats <- combined_final %>%
  st_drop_geometry() %>%
  summarise(
    tracts              = n(),
    total_population    = sum(total_pop, na.rm = TRUE),
    median_income_avg   = round(median(median_hh_income, na.rm = TRUE)),
    unemployment_avg    = round(mean(unemployment_rate, na.rm = TRUE), 1),
    total_jobs          = sum(jobs_total, na.rm = TRUE),
    poverty_avg_pct     = round(mean(pct_poverty, na.rm = TRUE), 1)
  )
print(as.data.frame(summary_stats))

# Tarrant County summary for EDO preview
message("\n--- TARRANT COUNTY SUMMARY ---")
tarrant_summary <- combined_final %>%
  st_drop_geometry() %>%
  filter(str_detect(county_name, "Tarrant")) %>%
  summarise(
    tracts           = n(),
    total_population = sum(total_pop, na.rm = TRUE),
    median_income    = round(median(median_hh_income, na.rm = TRUE)),
    unemployment     = round(mean(unemployment_rate, na.rm = TRUE), 1),
    total_jobs       = sum(jobs_total, na.rm = TRUE)
  )
print(as.data.frame(tarrant_summary))

message("\nScript 03 complete. Ready for PMTiles conversion.")
