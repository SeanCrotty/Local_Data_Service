# =============================================================================
# 01_download_acs.R
# Downloads ACS 5-year demographic + employment data for ALL Texas census tracts
# Uses 2023 ACS 5-year estimates (most recent available as of early 2025)
# Output: data/acs_texas_tracts.rds
# =============================================================================

library(tidycensus)
library(sf)
library(dplyr)
library(tidyr)
library(stringr)

# --- Set your Census API key here if not already installed via setup script ---
# census_api_key("YOUR_KEY_HERE")

dir.create("data", showWarnings = FALSE)
dir.create("output", showWarnings = FALSE)

ACS_YEAR <- 2023

# =============================================================================
# VARIABLE DICTIONARY
# Organized by thematic group for readability
# =============================================================================

acs_vars <- c(

  # --- Population ---
  "total_pop"              = "B01001_001",
  "pop_under_18"           = "B09001_001",
  "pop_65_plus"            = "B01001_020",  # male 65-66 (anchor — we sum below)

  # --- Race / Ethnicity (Hispanic by any race + non-Hispanic by race) ---
  "race_total"             = "B03002_001",
  "hispanic"               = "B03002_012",
  "nh_white"               = "B03002_003",
  "nh_black"               = "B03002_004",
  "nh_asian"               = "B03002_006",
  "nh_other"               = "B03002_009",

  # --- Educational Attainment (pop 25+) ---
  "edu_total_25plus"       = "B15003_001",
  "edu_less_than_hs"       = "B15003_002",   # no schooling — will sum through 016
  "edu_hs_diploma"         = "B15003_017",
  "edu_some_college"       = "B15003_019",
  "edu_associates"         = "B15003_021",
  "edu_bachelors"          = "B15003_022",
  "edu_graduate"           = "B15003_023",

  # --- Income ---
  "median_hh_income"       = "B19013_001",
  "per_capita_income"      = "B19301_001",

  # --- Poverty ---
  "poverty_total_denom"    = "B17001_001",
  "poverty_below"          = "B17001_002",

  # --- Housing ---
  "housing_units_total"    = "B25001_001",
  "owner_occupied"         = "B25003_002",
  "renter_occupied"        = "B25003_003",
  "median_gross_rent"      = "B25064_001",
  "median_home_value"      = "B25077_001",

  # --- Rent burden ---
  "rent_burden_total"      = "B25070_001",
  "rent_burden_30_34"      = "B25070_007",
  "rent_burden_35_39"      = "B25070_008",
  "rent_burden_40_49"      = "B25070_009",
  "rent_burden_50plus"     = "B25070_010",

  # --- Labor Force & Employment ---
  "lf_total"               = "B23025_001",
  "lf_in_labor_force"      = "B23025_002",
  "lf_employed"            = "B23025_004",
  "lf_unemployed"          = "B23025_005",
  "lf_not_in_lf"           = "B23025_007",

  # --- Commute / Transportation ---
  "commute_total"          = "B08301_001",
  "commute_drove_alone"    = "B08301_003",
  "commute_carpool"        = "B08301_004",
  "commute_transit"        = "B08301_010",
  "commute_walked"         = "B08301_019",
  "commute_wfh"            = "B08301_021",
  "median_commute_min"     = "B08303_001",  # Note: this is a special table

  # --- Industry of Employment (civilian employed 16+) ---
  "ind_total"              = "C24070_001",
  "ind_agriculture"        = "C24070_002",
  "ind_construction"       = "C24070_004",
  "ind_manufacturing"      = "C24070_005",
  "ind_wholesale"          = "C24070_006",
  "ind_retail"             = "C24070_007",
  "ind_transport_util"     = "C24070_008",
  "ind_information"        = "C24070_009",
  "ind_finance"            = "C24070_010",
  "ind_professional"       = "C24070_011",
  "ind_education_health"   = "C24070_013",
  "ind_arts_food"          = "C24070_014",
  "ind_other_services"     = "C24070_015",
  "ind_public_admin"       = "C24070_016",

  # --- Occupation ---
  "occ_total"              = "C24010_001",
  "occ_management"         = "C24010_003",
  "occ_service"            = "C24010_019",
  "occ_sales_office"       = "C24010_027",
  "occ_natural_resources"  = "C24010_033",
  "occ_production_transp"  = "C24010_037",

  # --- Foreign Born / Language ---
  "foreign_born"           = "B05002_013",
  "lang_not_english"       = "B16004_003",

  # --- Veteran Status ---
  "veterans"               = "B21001_002",

  # --- Disability ---
  "disability_total"       = "B18101_001",
  "disability_with"        = "B18101_004"
)

# =============================================================================
# DOWNLOAD
# geometry = TRUE pulls TIGER tract boundaries in the same call (very convenient)
# output = "wide" gives one row per tract with estimate + moe columns
# =============================================================================

message("Downloading ACS data for all Texas tracts — this may take 2-4 minutes...")

acs_raw <- get_acs(
  geography  = "tract",
  variables  = acs_vars,
  state      = "TX",
  year       = ACS_YEAR,
  survey     = "acs5",
  geometry   = TRUE,
  output     = "wide",
  cb         = TRUE  # use cartographic boundary (slightly simplified, faster)
)

message("Download complete. ", nrow(acs_raw), " tracts retrieved.")

# =============================================================================
# CLEAN & RENAME
# tidycensus wide output appends E (estimate) and M (margin of error) to names
# =============================================================================

# Standardize tract name column across tidycensus/tigris variants
# Some versions expose NAME, others NAMELSAD.
name_col <- intersect(c("NAME", "NAMELSAD"), names(acs_raw))
if (length(name_col) == 0) {
  stop("Could not find a tract name column (expected NAME or NAMELSAD).")
}
name_col <- name_col[1]

# Keep only estimate columns for now (drop MOE for cleaner mapping dataset)
# You can keep MOE columns if you want uncertainty visualization later
acs_clean <- acs_raw %>%
  select(GEOID, all_of(name_col), geometry, ends_with("E")) %>%
  rename(NAME = all_of(name_col)) %>%
  rename_with(~ str_remove(.x, "E$"), ends_with("E")) %>%
  rename_with(~ str_remove(.x, "^B[0-9]+_[0-9]+|^C[0-9]+_[0-9]+"), everything())

# Protect against NAME being transformed to NAM by the trailing-E cleanup
if (!"NAME" %in% names(acs_clean) && "NAM" %in% names(acs_clean)) {
  acs_clean <- acs_clean %>% rename(NAME = NAM)
}

# Use the named vector to get clean column names
# (tidycensus already uses our named vector keys as column names in wide output)

# =============================================================================
# DERIVED METRICS
# =============================================================================

acs_derived <- acs_clean %>%
  mutate(

    # Rates (handle division by zero with if_else)
    pct_hispanic        = if_else(race_total > 0, hispanic / race_total * 100, NA_real_),
    pct_nh_white        = if_else(race_total > 0, nh_white / race_total * 100, NA_real_),
    pct_nh_black        = if_else(race_total > 0, nh_black / race_total * 100, NA_real_),
    pct_nh_asian        = if_else(race_total > 0, nh_asian / race_total * 100, NA_real_),

    pct_bachelors_plus  = if_else(edu_total_25plus > 0,
                                  (edu_bachelors + edu_graduate) / edu_total_25plus * 100,
                                  NA_real_),

    pct_poverty         = if_else(poverty_total_denom > 0,
                                  poverty_below / poverty_total_denom * 100,
                                  NA_real_),

    unemployment_rate   = if_else(lf_in_labor_force > 0,
                                  lf_unemployed / lf_in_labor_force * 100,
                                  NA_real_),

    labor_force_part_rate = if_else(lf_total > 0,
                                    lf_in_labor_force / lf_total * 100,
                                    NA_real_),

    pct_owner_occupied  = if_else((owner_occupied + renter_occupied) > 0,
                                  owner_occupied / (owner_occupied + renter_occupied) * 100,
                                  NA_real_),

    pct_rent_burdened   = if_else(rent_burden_total > 0,
                                  (rent_burden_30_34 + rent_burden_35_39 +
                                   rent_burden_40_49 + rent_burden_50plus) /
                                    rent_burden_total * 100,
                                  NA_real_),

    pct_drove_alone     = if_else(commute_total > 0,
                                  commute_drove_alone / commute_total * 100,
                                  NA_real_),

    pct_wfh             = if_else(commute_total > 0,
                                  commute_wfh / commute_total * 100,
                                  NA_real_),

    pct_foreign_born    = if_else(total_pop > 0,
                                  foreign_born / total_pop * 100,
                                  NA_real_),

    # Dominant industry (simple)
    dominant_industry = case_when(
      ind_total == 0 ~ "No data",
      ind_education_health == pmax(ind_agriculture, ind_construction, ind_manufacturing,
                                    ind_retail, ind_finance, ind_professional,
                                    ind_education_health, ind_arts_food, ind_public_admin,
                                    na.rm = TRUE) ~ "Education & Health",
      ind_retail == pmax(ind_agriculture, ind_construction, ind_manufacturing,
                          ind_retail, ind_finance, ind_professional,
                          ind_education_health, ind_arts_food, ind_public_admin,
                          na.rm = TRUE) ~ "Retail Trade",
      ind_professional == pmax(ind_agriculture, ind_construction, ind_manufacturing,
                                ind_retail, ind_finance, ind_professional,
                                ind_education_health, ind_arts_food, ind_public_admin,
                                na.rm = TRUE) ~ "Professional Services",
      ind_manufacturing == pmax(ind_agriculture, ind_construction, ind_manufacturing,
                                 ind_retail, ind_finance, ind_professional,
                                 ind_education_health, ind_arts_food, ind_public_admin,
                                 na.rm = TRUE) ~ "Manufacturing",
      ind_public_admin == pmax(ind_agriculture, ind_construction, ind_manufacturing,
                                ind_retail, ind_finance, ind_professional,
                                ind_education_health, ind_arts_food, ind_public_admin,
                                na.rm = TRUE) ~ "Public Administration",
      ind_arts_food == pmax(ind_agriculture, ind_construction, ind_manufacturing,
                             ind_retail, ind_finance, ind_professional,
                             ind_education_health, ind_arts_food, ind_public_admin,
                             na.rm = TRUE) ~ "Arts, Food & Hospitality",
      TRUE ~ "Other"
    ),

    # Area in sq km for density calculations (will be joined with LODES)
    area_sqkm = as.numeric(st_area(geometry)) / 1e6

  )

# Ensure CRS is WGS84 for web mapping
acs_final <- st_transform(acs_derived, 4326)

# =============================================================================
# SAVE
# =============================================================================

saveRDS(acs_final, "data/acs_texas_tracts.rds")
message("Saved: data/acs_texas_tracts.rds")
message("Columns: ", ncol(acs_final))
message("Rows (tracts): ", nrow(acs_final))

# Quick sanity check — Tarrant County tracts
name_col_final <- intersect(c("NAME", "NAMELSAD"), names(acs_final))
if (length(name_col_final) == 0) {
  message("\nTarrant County sample skipped: no tract name column found.")
} else {
  name_col_final <- name_col_final[1]
  tarrant_check <- acs_final %>%
    filter(str_detect(.data[[name_col_final]], "Tarrant")) %>%
    mutate(NAME = .data[[name_col_final]]) %>%
    select(GEOID, NAME, total_pop, unemployment_rate, median_hh_income)
  message("\nTarrant County sample (", nrow(tarrant_check), " tracts):")
  print(head(tarrant_check, 5))
}
