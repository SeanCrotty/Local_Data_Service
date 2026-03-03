#!/bin/bash
# =============================================================================
# 00_mac_setup.sh
# One-time setup for Mac: installs all tools needed for the EDO mapping project
# Run this in Terminal BEFORE running any R scripts
# =============================================================================

echo "============================================="
echo "  EDO Demographic Mapping — Mac Setup"
echo "============================================="

# -----------------------------------------------------------------------------
# 1. Homebrew (Mac's package manager — skip if already installed)
# -----------------------------------------------------------------------------
if ! command -v brew &> /dev/null; then
  echo "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # After install, follow any instructions Homebrew prints about adding it to PATH
else
  echo "✓ Homebrew already installed"
fi

# -----------------------------------------------------------------------------
# 2. tippecanoe — converts GeoJSON to MBTiles
#    (Mapbox open-source tool, actively maintained by felt.com)
# -----------------------------------------------------------------------------
if ! command -v tippecanoe &> /dev/null; then
  echo "Installing tippecanoe..."
  brew install tippecanoe
else
  echo "✓ tippecanoe already installed: $(tippecanoe --version 2>&1 | head -1)"
fi

# -----------------------------------------------------------------------------
# 3. go-pmtiles — converts MBTiles to PMTiles format
# -----------------------------------------------------------------------------
if ! command -v pmtiles &> /dev/null; then
  echo "Installing go-pmtiles..."
  brew install pmtiles
else
  echo "✓ pmtiles already installed: $(pmtiles version 2>&1 | head -1)"
fi

# -----------------------------------------------------------------------------
# 4. R packages (run from inside R or RStudio)
# -----------------------------------------------------------------------------
echo ""
echo "============================================="
echo "  Now open R or RStudio and run this block:"
echo "============================================="
cat << 'RBLOCK'

install.packages(c(
  "tidycensus",   # ACS data
  "lehdr",        # LODES/LEHD employment data
  "sf",           # spatial data handling
  "dplyr",        # data wrangling
  "tidyr",        # reshaping
  "tigris",       # Census TIGER geometries
  "jsonlite",     # GeoJSON writing
  "htmltools",    # HTML map generation
  "stringr",      # string helpers
  "janitor",      # clean column names
  "readr"         # fast CSV writing
))

# Register your Census API key (one-time, saves to .Renviron)
# Replace the string below with your actual key from api.census.gov
tidycensus::census_api_key("YOUR_CENSUS_API_KEY_HERE", install = TRUE)

# Verify tidycensus is working
tidycensus::get_acs(geography = "state", variables = "B01001_001", year = 2023)

RBLOCK

echo ""
echo "Setup script complete. Check for any errors above before proceeding."
