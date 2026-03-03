# =============================================================================
# 02_download_lodes.R
# Downloads LEHD/LODES employment data for Texas at census tract level
# WAC = where people WORK (jobs located in tract) — primary for EDO use
# RAC = where people LIVE (resident workers) — for commute analysis
# Output: data/lodes_texas_tracts.rds
# =============================================================================

library(lehdr)
library(dplyr)
library(sf)
library(tigris)
library(stringr)

dir.create("data", showWarnings = FALSE)

# lehdr uses the most recent available LODES year automatically,
# but we specify explicitly. LODES 2021 is the latest as of 2025.
LODES_YEAR <- 2021

# =============================================================================
# WAC — Workplace Area Characteristics
# These are jobs LOCATED in each Census block, aggregated to tract
# job_type = "JT00" = all jobs (private + public)
# segment  = "S000" = all workers (no demographic filter at download)
# =============================================================================

message("Downloading WAC (workplace jobs) for Texas — ~5-10 minutes...")

wac_all <- grab_lodes(
  state     = "tx",
  year      = LODES_YEAR,
  lodes_type = "wac",
  job_type  = "JT00",
  segment   = "S000",
  agg_geo   = "tract",
  state_part = "main"
)

message("WAC downloaded: ", nrow(wac_all), " tracts")

# Also grab by earnings segment for wage-tier analysis
message("Downloading WAC by earnings segment...")

wac_ce01 <- grab_lodes(state = "tx", year = LODES_YEAR, lodes_type = "wac",
                       job_type = "JT00", segment = "SE01", agg_geo = "tract",
                       state_part = "main") %>%
  select(w_tract, CE01_low = C000)

wac_ce02 <- grab_lodes(state = "tx", year = LODES_YEAR, lodes_type = "wac",
                       job_type = "JT00", segment = "SE02", agg_geo = "tract",
                       state_part = "main") %>%
  select(w_tract, CE02_mid = C000)

wac_ce03 <- grab_lodes(state = "tx", year = LODES_YEAR, lodes_type = "wac",
                       job_type = "JT00", segment = "SE03", agg_geo = "tract",
                       state_part = "main") %>%
  select(w_tract, CE03_high = C000)

# =============================================================================
# RAC — Residence Area Characteristics
# Workers who LIVE in each tract
# =============================================================================

message("Downloading RAC (resident workers) for Texas...")

rac_all <- grab_lodes(
  state      = "tx",
  year       = LODES_YEAR,
  lodes_type = "rac",
  job_type   = "JT00",
  segment    = "S000",
  agg_geo    = "tract",
  state_part = "main"
)

message("RAC downloaded: ", nrow(rac_all), " tracts")

# =============================================================================
# MERGE WAC TABLES
# =============================================================================

wac_merged <- wac_all %>%
  left_join(wac_ce01, by = "w_tract") %>%
  left_join(wac_ce02, by = "w_tract") %>%
  left_join(wac_ce03, by = "w_tract") %>%
  rename(GEOID = w_tract) %>%
  rename(
    # Total jobs
    jobs_total          = C000,

    # By earnings tier (already renamed above, just document here)
    jobs_low_wage       = CE01_low,
    jobs_mid_wage       = CE02_mid,
    jobs_high_wage      = CE03_high,

    # By NAICS sector
    jobs_agriculture    = CNS01,
    jobs_mining         = CNS02,
    jobs_utilities      = CNS03,
    jobs_construction   = CNS04,
    jobs_manufacturing  = CNS05,
    jobs_wholesale      = CNS06,
    jobs_retail         = CNS07,
    jobs_transport      = CNS08,
    jobs_information    = CNS09,
    jobs_finance        = CNS10,
    jobs_real_estate    = CNS11,
    jobs_professional   = CNS12,
    jobs_management     = CNS13,
    jobs_admin_support  = CNS14,
    jobs_education      = CNS15,
    jobs_health         = CNS16,
    jobs_arts           = CNS17,
    jobs_food_service   = CNS18,
    jobs_other_services = CNS19,
    jobs_public_admin   = CNS20,

    # Worker demographics at workplace
    wkr_age_29under     = CA01,
    wkr_age_30_54       = CA02,
    wkr_age_55plus      = CA03,

    wkr_race_white      = CR01,
    wkr_race_black      = CR02,
    wkr_race_amind      = CR03,
    wkr_race_asian      = CR04,
    wkr_race_nhpi       = CR05,
    wkr_race_other2plus = CR07,

    wkr_hisp            = CT02,

    wkr_edu_less_hs     = CD01,
    wkr_edu_hs          = CD02,
    wkr_edu_some_coll   = CD03,
    wkr_edu_ba_plus     = CD04,

    wkr_female          = CS02
  ) %>%
  mutate(
    # Derived job metrics
    pct_low_wage_jobs   = if_else(jobs_total > 0, jobs_low_wage / jobs_total * 100, NA_real_),
    pct_high_wage_jobs  = if_else(jobs_total > 0, jobs_high_wage / jobs_total * 100, NA_real_),

    # Dominant employment sector
    dominant_job_sector = case_when(
      jobs_total == 0 ~ "No jobs",
      jobs_health == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                           jobs_retail, jobs_finance, jobs_professional,
                           jobs_education, jobs_health, jobs_food_service,
                           jobs_public_admin, na.rm = TRUE) ~ "Healthcare",
      jobs_retail == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                           jobs_retail, jobs_finance, jobs_professional,
                           jobs_education, jobs_health, jobs_food_service,
                           jobs_public_admin, na.rm = TRUE) ~ "Retail Trade",
      jobs_manufacturing == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                                  jobs_retail, jobs_finance, jobs_professional,
                                  jobs_education, jobs_health, jobs_food_service,
                                  jobs_public_admin, na.rm = TRUE) ~ "Manufacturing",
      jobs_professional == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                                 jobs_retail, jobs_finance, jobs_professional,
                                 jobs_education, jobs_health, jobs_food_service,
                                 jobs_public_admin, na.rm = TRUE) ~ "Professional Services",
      jobs_food_service == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                                 jobs_retail, jobs_finance, jobs_professional,
                                 jobs_education, jobs_health, jobs_food_service,
                                 jobs_public_admin, na.rm = TRUE) ~ "Food Service & Hospitality",
      jobs_education == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                              jobs_retail, jobs_finance, jobs_professional,
                              jobs_education, jobs_health, jobs_food_service,
                              jobs_public_admin, na.rm = TRUE) ~ "Education",
      jobs_public_admin == pmax(jobs_agriculture, jobs_construction, jobs_manufacturing,
                                 jobs_retail, jobs_finance, jobs_professional,
                                 jobs_education, jobs_health, jobs_food_service,
                                 jobs_public_admin, na.rm = TRUE) ~ "Public Administration",
      TRUE ~ "Other"
    )
  )

# Clean up RAC table
rac_clean <- rac_all %>%
  rename(GEOID = h_tract) %>%
  select(GEOID,
         resident_workers   = C000,
         res_wkr_low_wage   = CE01,
         res_wkr_mid_wage   = CE02,
         res_wkr_high_wage  = CE03)

# =============================================================================
# COMBINE WAC + RAC
# =============================================================================

lodes_combined <- wac_merged %>%
  full_join(rac_clean, by = "GEOID") %>%
  mutate(
    # Jobs-to-workers ratio: >1 = employment center; <1 = bedroom community
    jobs_to_workers_ratio = if_else(
      !is.na(resident_workers) & resident_workers > 0,
      jobs_total / resident_workers,
      NA_real_
    )
  )

# =============================================================================
# SAVE
# No geometry here — we join to ACS geometries in script 03
# =============================================================================

saveRDS(lodes_combined, "data/lodes_texas_tracts.rds")
message("Saved: data/lodes_texas_tracts.rds")
message("Columns: ", ncol(lodes_combined))
message("Rows: ", nrow(lodes_combined))

# Sanity check — top employment tracts in Tarrant County
tarrant_geoids <- lodes_combined %>%
  filter(str_detect(GEOID, "^48121|^48439")) %>%  # Tarrant + Dallas counties
  arrange(desc(jobs_total)) %>%
  select(GEOID, jobs_total, jobs_to_workers_ratio, dominant_job_sector) %>%
  head(10)

message("\nTop employment tracts in Tarrant/Dallas:")
print(tarrant_geoids)
