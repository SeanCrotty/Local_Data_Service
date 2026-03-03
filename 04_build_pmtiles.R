# =============================================================================
# 04_build_pmtiles.R
# Converts output/texas_tracts_full.geojson → texas_tracts.pmtiles
# Requires: tippecanoe and pmtiles CLI (installed via 00_mac_setup.sh)
# Output: output/texas_tracts.pmtiles
# =============================================================================

library(dplyr)

dir.create("output", showWarnings = FALSE)

# =============================================================================
# CHECK THAT CLI TOOLS ARE AVAILABLE
# =============================================================================

check_tool <- function(tool) {
  result <- system(paste("which", tool), intern = TRUE, ignore.stderr = TRUE)
  if (length(result) == 0) {
    stop(paste0(
      "Tool '", tool, "' not found.\n",
      "Run 00_mac_setup.sh first, or check that Homebrew's bin is in your PATH.\n",
      "Try: echo $PATH — you should see /opt/homebrew/bin or /usr/local/bin"
    ))
  }
  message("✓ Found ", tool, " at: ", result)
}

check_tool("tippecanoe")
check_tool("pmtiles")

# =============================================================================
# PATHS
# =============================================================================

input_geojson <- "output/texas_tracts_full.geojson"
mbtiles_path  <- "output/texas_tracts.mbtiles"
pmtiles_path  <- "output/texas_tracts.pmtiles"

if (!file.exists(input_geojson)) {
  stop("GeoJSON not found at: ", input_geojson, "\nRun 03_merge_and_export.R first.")
}

input_size_mb <- round(file.size(input_geojson) / 1024^2, 1)
message("Input GeoJSON: ", input_size_mb, " MB")

# =============================================================================
# STEP 1: tippecanoe — GeoJSON → MBTiles
#
# Key flags explained:
#   -z 14        : max zoom level (street-level detail, adequate for tract analysis)
#   -Z 4         : min zoom level (whole state visible)
#   -r 1.5       : feature dropping rate (reduce features at low zoom — adjust if tracts
#                  drop too aggressively; use -r 1 to drop nothing at any zoom)
#   --no-tile-stats : skip per-tile stats (faster build)
#   --no-tile-size-limit : don't drop features just because a tile is large
#   --retain-points-multiplier 4 : keep more detail
#   --simplification 4 : simplify geometry at low zooms (reduce file size)
#   --attribute-type flags: ensure numeric columns are stored as numbers, not strings
#   --force      : overwrite existing output
#
# Processing time: ~5-15 minutes on a modern Mac for all Texas tracts (~5400 tracts)
# =============================================================================

message("\nStep 1: Running tippecanoe (GeoJSON → MBTiles)...")
message("This will take approximately 5-15 minutes...")

tippecanoe_cmd <- paste(
  "tippecanoe",
  "-o", mbtiles_path,
  "-z 14",                         # max zoom
  "-Z 4",                          # min zoom
  "--no-tile-size-limit",          # keep all tracts at all zooms
  "--simplification 4",            # simplify geometry at lower zooms
  "--no-tile-stats",               # skip stats to speed up build
  "--layer texas_tracts",          # layer name used in MapLibre style
  "--force",                       # overwrite if exists
  input_geojson
)

message("Command: ", tippecanoe_cmd)
tippecanoe_result <- system(tippecanoe_cmd)

if (tippecanoe_result != 0) {
  stop("tippecanoe failed with exit code: ", tippecanoe_result,
       "\nCheck the output above for error details.")
}

mbtiles_size_mb <- round(file.size(mbtiles_path) / 1024^2, 1)
message("✓ MBTiles created: ", mbtiles_path, " (", mbtiles_size_mb, " MB)")

# =============================================================================
# STEP 2: pmtiles convert — MBTiles → PMTiles
#
# PMTiles is a single-file archive format that supports HTTP range requests,
# meaning you can host one .pmtiles file on a static web server (academic site,
# GitHub Pages, S3) and MapLibre fetches only the tiles it needs.
# No tile server required.
# =============================================================================

message("\nStep 2: Converting MBTiles → PMTiles...")

pmtiles_cmd <- paste(
  "pmtiles convert",
  mbtiles_path,
  pmtiles_path
)

message("Command: ", pmtiles_cmd)
pmtiles_result <- system(pmtiles_cmd)

if (pmtiles_result != 0) {
  stop("pmtiles convert failed with exit code: ", pmtiles_result)
}

pmtiles_size_mb <- round(file.size(pmtiles_path) / 1024^2, 1)
message("✓ PMTiles created: ", pmtiles_path, " (", pmtiles_size_mb, " MB)")

# =============================================================================
# STEP 3: VERIFY with pmtiles show
# =============================================================================

message("\nStep 3: Verifying PMTiles file...")
system(paste("pmtiles show", pmtiles_path))

# =============================================================================
# OPTIONAL: Clean up intermediate MBTiles to save disk space
# Comment out if you want to keep it
# =============================================================================
# file.remove(mbtiles_path)
# message("Cleaned up intermediate MBTiles file.")

message("\n============================================")
message("PMTiles build complete!")
message("  Output: ", pmtiles_path)
message("  Size:   ", pmtiles_size_mb, " MB")
message("")
message("NEXT STEP: Copy texas_tracts.pmtiles to your web server")
message("Then run 05_build_map.R to generate index.html")
message("============================================")
