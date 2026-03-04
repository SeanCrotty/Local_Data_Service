# =============================================================================
# 05_build_map.R
# Generates a self-contained index.html with:
#   - MapLibre GL JS map displaying PMTiles census tract data
#   - Variable switcher (choropleth by any demographic/employment metric)
#   - Draw polygon tool (users draw their own EDO boundary)
#   - Automatic demographic report from drawn area
#   - Upload custom boundary (shapefile/GeoJSON)
#   - CSV export of filtered data
# Output: output/index.html
# =============================================================================

library(htmltools)
library(jsonlite)
library(dplyr)
library(sf)
library(stringr)

dir.create("output", showWarnings = FALSE)

# =============================================================================
# CONFIGURATION
# UPDATE THIS before deploying
# =============================================================================

# Path to your PMTiles file on your web server
# During local testing, use: "texas_tracts.pmtiles"  (same folder as index.html)
# After uploading to your academic site:
#   "https://your.tcu.edu/path/to/texas_tracts.pmtiles"
PMTILES_URL <- "https://personal.tcu.edu/seancrotty/edo-map/texas_tracts.pmtiles"

# Map initial view (Fort Worth)
MAP_CENTER_LNG <- -97.3308
MAP_CENTER_LAT <- 32.7555
MAP_INITIAL_ZOOM <- 9

# =============================================================================
# VARIABLE MENU
# Defines which variables appear in the dropdown and their display properties
# =============================================================================

variables_config <- list(
  list(id = "unemployment_rate",    label = "Unemployment Rate (%)",
       palette = "oranges",   min = 0,   max = 25,  suffix = "%"),
  list(id = "pct_poverty",          label = "Poverty Rate (%)",
       palette = "reds",      min = 0,   max = 50,  suffix = "%"),
  list(id = "median_hh_income",     label = "Median Household Income ($)",
       palette = "greens",    min = 20000, max = 150000, prefix = "$"),
  list(id = "pct_bachelors_plus",   label = "Bachelor's Degree or Higher (%)",
       palette = "purples",   min = 0,   max = 80,  suffix = "%"),
  list(id = "economic_distress",    label = "Economic Distress Index (0-100)",
       palette = "heat",      min = 0,   max = 100, suffix = ""),
  list(id = "jobs_total",           label = "Total Jobs (LODES 2021)",
       palette = "blues",     min = 0,   max = 10000, suffix = " jobs"),
  list(id = "employment_density",   label = "Employment Density (jobs/km²)",
       palette = "blues",     min = 0,   max = 500,   suffix = ""),
  list(id = "jobs_to_workers_ratio",label = "Jobs-to-Workers Ratio",
       palette = "spectral",  min = 0,   max = 5,   suffix = ""),
  list(id = "pct_low_wage_jobs",    label = "Low-Wage Jobs Share (%)",
       palette = "oranges",   min = 0,   max = 80,  suffix = "%"),
  list(id = "pct_high_wage_jobs",   label = "High-Wage Jobs Share (%)",
       palette = "greens",    min = 0,   max = 80,  suffix = "%"),
  list(id = "pct_hispanic",         label = "Hispanic Population (%)",
       palette = "ylorrd",    min = 0,   max = 100, suffix = "%"),
  list(id = "pct_nh_black",         label = "Non-Hispanic Black Population (%)",
       palette = "ylorrd",    min = 0,   max = 100, suffix = "%"),
  list(id = "pct_foreign_born",     label = "Foreign-Born Population (%)",
       palette = "ylgnbu",    min = 0,   max = 60,  suffix = "%"),
  list(id = "pct_owner_occupied",   label = "Owner-Occupied Housing (%)",
       palette = "greens",    min = 0,   max = 100, suffix = "%"),
  list(id = "pct_rent_burdened",    label = "Rent-Burdened Households (%)",
       palette = "reds",      min = 0,   max = 70,  suffix = "%"),
  list(id = "median_gross_rent",    label = "Median Gross Rent ($)",
       palette = "purples",   min = 500, max = 3000, prefix = "$"),
  list(id = "total_pop",            label = "Total Population",
       palette = "blues",     min = 0,   max = 10000, suffix = " people"),
  list(id = "pop_density",          label = "Population Density (per km²)",
       palette = "blues",     min = 0,   max = 5000, suffix = ""),
  list(id = "labor_force_part_rate",label = "Labor Force Participation Rate (%)",
       palette = "greens",    min = 40,  max = 90,  suffix = "%"),
  list(id = "pct_wfh",              label = "Work From Home (%)",
       palette = "purples",   min = 0,   max = 50,  suffix = "%")
)

vars_json <- toJSON(variables_config, auto_unbox = TRUE)

# =============================================================================
# HTML TEMPLATE
# =============================================================================

html_content <- paste0('<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Fort Worth EDO Demographic Explorer</title>

  <!-- MapLibre GL JS -->
  <link rel="stylesheet" href="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css">
  <script src="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js"></script>

  <!-- PMTiles protocol plugin -->
  <script src="https://unpkg.com/pmtiles@3.2.1/dist/pmtiles.js"></script>

  <!-- MapLibre Draw (polygon drawing tool) -->
  <link rel="stylesheet" href="https://unpkg.com/@mapbox/mapbox-gl-draw@1.4.3/dist/mapbox-gl-draw.css">
  <script src="https://unpkg.com/@mapbox/mapbox-gl-draw@1.4.3/dist/mapbox-gl-draw.js"></script>

  <!-- Turf.js (client-side spatial analysis — polygon intersection) -->
  <script src="https://unpkg.com/@turf/turf@6.5.0/turf.min.js"></script>
  <!-- html2canvas (capture report panel as PNG infographic) -->
  <script src="https://unpkg.com/html2canvas@1.4.1/dist/html2canvas.min.js"></script>

  <style>
    *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }

    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: #1a1a2e;
      color: #e8e8e8;
      height: 100vh;
      display: flex;
      flex-direction: column;
    }

    /* ---- Header ---- */
    #header {
      background: linear-gradient(135deg, #16213e 0%, #0f3460 100%);
      padding: 10px 20px;
      display: flex;
      align-items: center;
      gap: 20px;
      border-bottom: 2px solid #4a90d9;
      flex-shrink: 0;
      flex-wrap: wrap;
    }
    #header h1 {
      font-size: 16px;
      font-weight: 700;
      color: #7eb8f7;
      white-space: nowrap;
    }
    #header .subtitle { font-size: 11px; color: #aaa; }

    /* ---- Controls bar ---- */
    #controls {
      display: flex;
      align-items: center;
      gap: 10px;
      flex-wrap: wrap;
      flex: 1;
    }
    .control-group { display: flex; align-items: center; gap: 6px; }
    .control-group label { font-size: 11px; color: #aaa; white-space: nowrap; }

    select, button {
      background: #0f3460;
      color: #e8e8e8;
      border: 1px solid #4a90d9;
      border-radius: 4px;
      padding: 5px 10px;
      font-size: 12px;
      cursor: pointer;
    }
    select:hover, button:hover { background: #1a4a7a; }
    button.active { background: #e94560; border-color: #e94560; }
    button.success { background: #2a7a4a; border-color: #2a7a4a; }

    /* ---- Main layout ---- */
    #main {
      display: flex;
      flex: 1;
      overflow: hidden;
    }

    /* ---- Map ---- */
    #map {
      flex: 1;
      position: relative;
    }

    /* ---- Side panel ---- */
    #panel {
      width: 340px;
      background: #16213e;
      border-left: 2px solid #4a90d9;
      display: flex;
      flex-direction: column;
      overflow: hidden;
      flex-shrink: 0;
    }

    #panel-tabs {
      display: flex;
      border-bottom: 1px solid #2a4a6a;
    }
    .tab-btn {
      flex: 1;
      padding: 8px 4px;
      font-size: 11px;
      text-align: center;
      border: none;
      border-radius: 0;
      background: #0f2a46;
      color: #888;
      border-right: 1px solid #2a4a6a;
    }
    .tab-btn:last-child { border-right: none; }
    .tab-btn.active { background: #16213e; color: #7eb8f7; border-bottom: 2px solid #4a90d9; }

    .tab-content { display: none; flex: 1; overflow-y: auto; padding: 12px; }
    .tab-content.active { display: block; }

    /* ---- Tract info panel ---- */
    .info-header {
      font-size: 13px;
      font-weight: 600;
      color: #7eb8f7;
      margin-bottom: 8px;
      padding-bottom: 6px;
      border-bottom: 1px solid #2a4a6a;
    }
    .stat-grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 6px;
      margin-bottom: 12px;
    }
    .stat-card {
      background: #0f2a46;
      border-radius: 6px;
      padding: 8px;
      border: 1px solid #2a4a6a;
    }
    .stat-label { font-size: 10px; color: #888; margin-bottom: 3px; }
    .stat-value { font-size: 15px; font-weight: 700; color: #e8e8e8; }
    .stat-value.highlight { color: #7eb8f7; }
    .stat-value.warning  { color: #f7a847; }
    .stat-value.danger   { color: #e94560; }

    .section-header {
      font-size: 11px;
      font-weight: 600;
      color: #4a90d9;
      text-transform: uppercase;
      letter-spacing: 0.5px;
      margin: 10px 0 5px;
    }
    .stat-row {
      display: flex;
      justify-content: space-between;
      padding: 3px 0;
      border-bottom: 1px solid #1a3050;
      font-size: 12px;
    }
    .stat-row:last-child { border-bottom: none; }
    .stat-row .label { color: #aaa; }
    .stat-row .value { color: #e8e8e8; font-weight: 500; }

    /* ---- Draw / report panel ---- */
    .draw-instructions {
      background: #0f2a46;
      border: 1px solid #4a90d9;
      border-radius: 6px;
      padding: 10px;
      font-size: 12px;
      line-height: 1.5;
      margin-bottom: 12px;
    }
    .draw-instructions ol { padding-left: 18px; }
    .draw-instructions li { margin-bottom: 4px; }

    #report-output {
      background: #0a1e35;
      border-radius: 6px;
      padding: 10px;
      font-size: 12px;
    }
    #report-output .placeholder { color: #556; font-style: italic; text-align: center; padding: 20px; }

    .report-title {
      font-size: 14px;
      font-weight: 700;
      color: #7eb8f7;
      margin-bottom: 8px;
      padding-bottom: 6px;
      border-bottom: 1px solid #2a4a6a;
    }
    .report-meta { font-size: 11px; color: #888; margin-bottom: 10px; }
    .report-section { margin-bottom: 12px; }
    .report-section-title {
      font-size: 11px;
      font-weight: 600;
      color: #4a90d9;
      text-transform: uppercase;
      letter-spacing: 0.5px;
      margin-bottom: 5px;
    }

    /* Legend */
    #legend {
      position: absolute;
      bottom: 30px;
      left: 10px;
      background: rgba(15,42,70,0.92);
      border: 1px solid #4a90d9;
      border-radius: 6px;
      padding: 10px;
      min-width: 160px;
      backdrop-filter: blur(4px);
      z-index: 10;
    }
    #legend h4 { font-size: 11px; color: #7eb8f7; margin-bottom: 6px; }
    .legend-bar {
      height: 10px;
      border-radius: 2px;
      margin-bottom: 4px;
    }
    .legend-labels {
      display: flex;
      justify-content: space-between;
      font-size: 10px;
      color: #aaa;
    }

    /* Upload zone */
    #upload-zone {
      border: 2px dashed #4a90d9;
      border-radius: 6px;
      padding: 16px;
      text-align: center;
      cursor: pointer;
      font-size: 12px;
      color: #888;
      margin-bottom: 12px;
      transition: all 0.2s;
    }
    #upload-zone:hover { border-color: #7eb8f7; color: #7eb8f7; background: #0f2a46; }
    #upload-zone.drag-over { border-color: #e94560; background: #1a0f2e; }

    #export-btn { width: 100%; margin-top: 8px; }

    .maplibregl-ctrl-attrib { font-size: 9px !important; }

    /* Status bar */
    #status-bar {
      position: absolute;
      top: 10px;
      left: 50%;
      transform: translateX(-50%);
      background: rgba(15,42,70,0.9);
      border: 1px solid #4a90d9;
      border-radius: 4px;
      padding: 6px 12px;
      font-size: 12px;
      color: #7eb8f7;
      display: none;
      z-index: 20;
    }

    .no-data { color: #556; font-size: 11px; font-style: italic; }
  </style>
</head>
<body>

<!-- Header -->
<div id="header">
  <div>
    <h1>🗺 Fort Worth EDO Demographic Explorer</h1>
    <div class="subtitle">ACS 2023 5-Year · LODES 2021 · Census Tracts · Texas Statewide</div>
  </div>
  <div id="controls">
    <div class="control-group">
      <label>Show:</label>
      <select id="variable-select"></select>
    </div>
    <div class="control-group">
      <label>County filter:</label>
      <select id="county-select">
        <option value="">All Texas</option>
        <option value="Tarrant">Tarrant</option>
        <option value="Dallas">Dallas</option>
        <option value="Johnson">Johnson</option>
        <option value="Denton">Denton</option>
        <option value="Parker">Parker</option>
        <option value="Wise">Wise</option>
      </select>
    </div>
    <button id="draw-btn" title="Draw a custom area to generate a demographic report">✏ Draw Area</button>
    <button id="clear-btn" title="Clear drawn areas">✕ Clear</button>
  </div>
</div>

<!-- Main -->
<div id="main">
  <div id="map">
    <div id="status-bar"></div>
    <div id="legend">
      <h4 id="legend-title">Unemployment Rate</h4>
      <div class="legend-bar" id="legend-bar"></div>
      <div class="legend-labels">
        <span id="legend-min">0%</span>
        <span id="legend-max">25%</span>
      </div>
    </div>
  </div>

  <!-- Side Panel -->
  <div id="panel">
    <div id="panel-tabs">
      <button class="tab-btn active" data-tab="tract-tab">Tract Info</button>
      <button class="tab-btn" data-tab="draw-tab">Draw Report</button>
      <button class="tab-btn" data-tab="upload-tab">Upload Boundary</button>
    </div>

    <!-- Tab 1: Tract Info -->
    <div id="tract-tab" class="tab-content active">
      <div id="tract-info">
        <div class="no-data" style="text-align:center; padding: 30px 10px;">
          Click any census tract on the map to see its demographic profile.
        </div>
      </div>
    </div>

    <!-- Tab 2: Draw & Report -->
    <div id="draw-tab" class="tab-content">
      <div class="draw-instructions">
        <strong style="color:#7eb8f7">Draw-Your-Own Area Report</strong>
        <ol style="margin-top:6px">
          <li>Click <strong style="color:#e94560">✏ Draw Area</strong> in the toolbar</li>
          <li>Click on the map to place polygon points</li>
          <li>Double-click to close the polygon</li>
          <li>A demographic report generates automatically</li>
          <li>Use <strong>✕ Clear</strong> to start over</li>
        </ol>
      </div>
      <div id="report-output">
        <div class="placeholder">Draw a polygon on the map to generate a report for that area.</div>
      </div>
      <div style="display:flex; gap:8px; margin-top:8px;">
        <button id="export-btn" onclick="exportReport()" style="display:none; flex:1;">⬇ Export CSV</button>
        <button id="export-infographic-btn" onclick="exportInfographicFromDraw()" style="display:none; flex:1;">🖼 Export Infographic</button>
      </div>
    </div>

    <!-- Tab 3: Upload Boundary -->
    <div id="upload-tab" class="tab-content">
      <div id="upload-zone" onclick="document.getElementById(\'file-input\').click()">
        <div style="font-size:24px; margin-bottom:8px">📂</div>
        <div>Click to upload or drag a <strong>GeoJSON</strong> boundary file</div>
        <div style="font-size:11px; margin-top:4px; color:#556">KML and shapefile: convert to GeoJSON first using QGIS or mapshaper.org</div>
      </div>
      <input type="file" id="file-input" accept=".geojson,.json" style="display:none">
      <div id="upload-report-output">
        <div class="placeholder" style="color:#556; font-style:italic; text-align:center; padding:20px;">
          Upload a boundary file to generate a report for that area.
        </div>
      </div>
      <div style="display:flex; gap:8px; margin-top:8px;">
        <button id="upload-export-btn" onclick="exportUploadReport()" style="display:none; flex:1;">⬇ Export CSV</button>
        <button id="upload-export-infographic-btn" onclick="exportInfographicFromUpload()" style="display:none; flex:1;">🖼 Export Infographic</button>
      </div>
    </div>
  </div>
</div>

<script>
// ============================================================================
// CONFIGURATION
// ============================================================================

const PMTILES_URL = "', PMTILES_URL, '";
const LAYER_NAME  = "texas_tracts";
const INIT_CENTER = [', MAP_CENTER_LNG, ', ', MAP_CENTER_LAT, '];
const INIT_ZOOM   = ', MAP_INITIAL_ZOOM, ';

// Variable definitions injected from R
const VARIABLES = ', vars_json, ';

// ============================================================================
// COLOR PALETTES
// ============================================================================

const PALETTES = {
  oranges:  ["#fff7ec","#fee8c8","#fdd49e","#fdbb84","#fc8d59","#ef6548","#d7301f","#990000"],
  reds:     ["#fff5f0","#fee0d2","#fcbba1","#fc9272","#fb6a4a","#ef3b2c","#cb181d","#67000d"],
  greens:   ["#f7fcf5","#e5f5e0","#c7e9c0","#a1d99b","#74c476","#41ab5d","#238b45","#005a32"],
  blues:    ["#f7fbff","#deebf7","#c6dbef","#9ecae1","#6baed6","#4292c6","#2171b5","#084594"],
  purples:  ["#fcfbfd","#efedf5","#dadaeb","#bcbddc","#9e9ac8","#807dba","#6a51a3","#3f007d"],
  ylgnbu:   ["#ffffd9","#edf8b1","#c7e9b4","#7fcdbb","#41b6c4","#1d91c0","#225ea8","#0c2c84"],
  ylorrd:   ["#ffffcc","#ffeda0","#fed976","#feb24c","#fd8d3c","#fc4e2a","#e31a1c","#800026"],
  heat:     ["#313695","#4575b4","#74add1","#abd9e9","#fee090","#fdae61","#f46d43","#d73027"],
  spectral: ["#2166ac","#4393c3","#92c5de","#d1e5f0","#fddbc7","#f4a582","#d6604d","#b2182b"]
};

function getColorStops(paletteKey, min, max) {
  const palette = PALETTES[paletteKey] || PALETTES.blues;
  const step = (max - min) / (palette.length - 1);
  const stops = [];
  palette.forEach((color, i) => {
    stops.push(min + step * i, color);
  });
  return stops;
}

// ============================================================================
// MAP INITIALIZATION
// ============================================================================

// Register PMTiles protocol so MapLibre can fetch .pmtiles files
const protocol = new pmtiles.Protocol();
maplibregl.addProtocol("pmtiles", protocol.tile.bind(protocol));

const map = new maplibregl.Map({
  container: "map",
  style: {
    version: 8,
    glyphs: "https://demotiles.maplibre.org/font/{fontstack}/{range}.pbf",
    sources: {
      "carto-dark": {
        type: "raster",
        tiles: ["https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png"],
        tileSize: 256,
        attribution: "© OpenStreetMap contributors © CARTO"
      }
    },
    layers: [{
      id: "background",
      type: "raster",
      source: "carto-dark",
      paint: { "raster-opacity": 0.9 }
    }]
  },
  center: INIT_CENTER,
  zoom: INIT_ZOOM
});

map.addControl(new maplibregl.NavigationControl(), "top-right");
map.addControl(new maplibregl.ScaleControl(), "bottom-right");

// ============================================================================
// POPULATE VARIABLE DROPDOWN
// ============================================================================

const varSelect = document.getElementById("variable-select");
VARIABLES.forEach(v => {
  const opt = document.createElement("option");
  opt.value = v.id;
  opt.textContent = v.label;
  varSelect.appendChild(opt);
});

// ============================================================================
// ADD TRACT LAYER ON MAP LOAD
// ============================================================================

let currentVar = VARIABLES[0];

map.on("load", () => {
  // Add PMTiles source
  map.addSource("tracts", {
    type: "vector",
    url: `pmtiles://${PMTILES_URL}`
  });

  // Fill layer (choropleth)
  map.addLayer({
    id: "tracts-fill",
    type: "fill",
    source: "tracts",
    "source-layer": LAYER_NAME,
    paint: {
      "fill-color": buildColorExpression(currentVar),
      "fill-opacity": 0.75
    }
  });

  // Outline layer
  map.addLayer({
    id: "tracts-outline",
    type: "line",
    source: "tracts",
    "source-layer": LAYER_NAME,
    paint: {
      "line-color": "#ffffff",
      "line-width": ["interpolate", ["linear"], ["zoom"], 6, 0.2, 12, 0.7],
      "line-opacity": 0.4
    }
  });

  // Hover highlight layer
  map.addLayer({
    id: "tracts-highlight",
    type: "fill",
    source: "tracts",
    "source-layer": LAYER_NAME,
    paint: {
      "fill-color": "#ffffff",
      "fill-opacity": 0.15
    },
    filter: ["==", "GEOID", ""]
  });

  updateLegend(currentVar);
  showStatus("Map loaded — " + currentVar.label);
});

function buildColorExpression(varConfig) {
  const stops = getColorStops(varConfig.palette, varConfig.min, varConfig.max);
  return [
    "interpolate", ["linear"],
    ["coalesce", ["get", varConfig.id], varConfig.min],
    ...stops
  ];
}

// ============================================================================
// VARIABLE SWITCHER
// ============================================================================

varSelect.addEventListener("change", e => {
  const newVar = VARIABLES.find(v => v.id === e.target.value);
  if (!newVar) return;
  currentVar = newVar;
  map.setPaintProperty("tracts-fill", "fill-color", buildColorExpression(currentVar));
  updateLegend(currentVar);
});

function updateLegend(varConfig) {
  document.getElementById("legend-title").textContent = varConfig.label;
  const palette = PALETTES[varConfig.palette] || PALETTES.blues;
  document.getElementById("legend-bar").style.background =
    `linear-gradient(to right, ${palette.join(",")})`;
  const fmt = v => varConfig.prefix
    ? varConfig.prefix + v.toLocaleString()
    : v.toLocaleString() + (varConfig.suffix || "");
  document.getElementById("legend-min").textContent = fmt(varConfig.min);
  document.getElementById("legend-max").textContent = fmt(varConfig.max);
}

// ============================================================================
// COUNTY FILTER
// ============================================================================

document.getElementById("county-select").addEventListener("change", e => {
  const county = e.target.value;
  const filter = county
    ? ["in", ["get", "county_name"], ["literal", [county + " County"]]]
    : null;  // null removes filter
  // Note: county_name in data is "Tarrant County" — adjust if needed
  // A loose approach: filter by partial match isn\'t native to MapLibre expressions,
  // so we zoom to county instead
  if (county) {
    zoomToCounty(county);
  } else {
    map.flyTo({ center: INIT_CENTER, zoom: INIT_ZOOM });
  }
});

const COUNTY_BOUNDS = {
  "Tarrant": [-97.60, 32.52, -96.93, 32.99],
  "Dallas":  [-97.04, 32.54, -96.46, 33.08],
  "Denton":  [-97.39, 33.00, -96.59, 33.63],
  "Johnson": [-97.67, 32.10, -97.09, 32.65],
  "Parker":  [-98.21, 32.54, -97.45, 33.02],
  "Wise":    [-97.95, 33.00, -97.38, 33.62]
};

function zoomToCounty(county) {
  const bounds = COUNTY_BOUNDS[county];
  if (bounds) {
    map.fitBounds([[bounds[0], bounds[1]], [bounds[2], bounds[3]]], { padding: 40 });
  }
}

// ============================================================================
// CLICK → TRACT INFO PANEL
// ============================================================================

map.on("mousemove", "tracts-fill", e => {
  if (e.features.length > 0) {
    map.setFilter("tracts-highlight", ["==", "GEOID", e.features[0].properties.GEOID]);
    map.getCanvas().style.cursor = "pointer";
  }
});

map.on("mouseleave", "tracts-fill", () => {
  map.setFilter("tracts-highlight", ["==", "GEOID", ""]);
  map.getCanvas().style.cursor = "";
});

map.on("click", "tracts-fill", e => {
  if (!e.features || e.features.length === 0) return;
  const p = e.features[0].properties;
  switchTab("tract-tab");
  renderTractPanel(p);
});

function fmt(val, prefix="", suffix="", decimals=1) {
  if (val === null || val === undefined || isNaN(val)) return "—";
  if (prefix === "$") return "$" + parseFloat(val).toLocaleString("en-US", {maximumFractionDigits: 0});
  return parseFloat(val).toFixed(decimals) + suffix;
}

function renderTractPanel(p) {
  const uRate = parseFloat(p.unemployment_rate);
  const povRate = parseFloat(p.pct_poverty);
  const uClass = uRate > 15 ? "danger" : uRate > 8 ? "warning" : "highlight";
  const pClass = povRate > 30 ? "danger" : povRate > 20 ? "warning" : "";

  document.getElementById("tract-info").innerHTML = `
    <div class="info-header">${p.NAME || p.GEOID}</div>
    <div class="stat-grid">
      <div class="stat-card">
        <div class="stat-label">Population</div>
        <div class="stat-value">${parseInt(p.total_pop || 0).toLocaleString()}</div>
      </div>
      <div class="stat-card">
        <div class="stat-label">Median Income</div>
        <div class="stat-value">${fmt(p.median_hh_income, "$")}</div>
      </div>
      <div class="stat-card">
        <div class="stat-label">Unemployment</div>
        <div class="stat-value ${uClass}">${fmt(p.unemployment_rate, "", "%")}</div>
      </div>
      <div class="stat-card">
        <div class="stat-label">Poverty Rate</div>
        <div class="stat-value ${pClass}">${fmt(p.pct_poverty, "", "%")}</div>
      </div>
    </div>

    <div class="section-header">Education & Workforce</div>
    <div class="stat-row"><span class="label">Bachelor\'s or Higher</span><span class="value">${fmt(p.pct_bachelors_plus, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Labor Force Participation</span><span class="value">${fmt(p.labor_force_part_rate, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Work From Home</span><span class="value">${fmt(p.pct_wfh, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Dominant Industry</span><span class="value">${p.dominant_industry || "—"}</span></div>

    <div class="section-header">Employment (LODES 2021)</div>
    <div class="stat-row"><span class="label">Total Jobs</span><span class="value">${parseInt(p.jobs_total || 0).toLocaleString()}</span></div>
    <div class="stat-row"><span class="label">Employment Density</span><span class="value">${fmt(p.employment_density, "", "/km²")}</span></div>
    <div class="stat-row"><span class="label">Jobs-to-Workers Ratio</span><span class="value">${fmt(p.jobs_to_workers_ratio, "", "x")}</span></div>
    <div class="stat-row"><span class="label">Area Type</span><span class="value">${p.employment_center_type || "—"}</span></div>
    <div class="stat-row"><span class="label">Low-Wage Jobs Share</span><span class="value">${fmt(p.pct_low_wage_jobs, "", "%")}</span></div>
    <div class="stat-row"><span class="label">High-Wage Jobs Share</span><span class="value">${fmt(p.pct_high_wage_jobs, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Dominant Job Sector</span><span class="value">${p.dominant_job_sector || "—"}</span></div>

    <div class="section-header">Demographics</div>
    <div class="stat-row"><span class="label">Hispanic</span><span class="value">${fmt(p.pct_hispanic, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Non-Hispanic White</span><span class="value">${fmt(p.pct_nh_white, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Non-Hispanic Black</span><span class="value">${fmt(p.pct_nh_black, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Non-Hispanic Asian</span><span class="value">${fmt(p.pct_nh_asian, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Foreign-Born</span><span class="value">${fmt(p.pct_foreign_born, "", "%")}</span></div>

    <div class="section-header">Housing</div>
    <div class="stat-row"><span class="label">Owner-Occupied</span><span class="value">${fmt(p.pct_owner_occupied, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Rent-Burdened</span><span class="value">${fmt(p.pct_rent_burdened, "", "%")}</span></div>
    <div class="stat-row"><span class="label">Median Gross Rent</span><span class="value">${fmt(p.median_gross_rent, "$")}</span></div>
    <div class="stat-row"><span class="label">Median Home Value</span><span class="value">${fmt(p.median_home_value, "$")}</span></div>

    <div class="section-header">Data Sources</div>
    <div class="stat-row"><span class="label">ACS</span><span class="value">2023 5-Year</span></div>
    <div class="stat-row"><span class="label">LODES</span><span class="value">2021</span></div>
    <div class="stat-row"><span class="label">GEOID</span><span class="value" style="font-size:10px">${p.GEOID}</span></div>
  `;
}

// ============================================================================
// DRAW TOOL
// ============================================================================

const draw = new MapboxDraw({
  displayControlsDefault: false,
  controls: {},
  styles: [
    { id: "gl-draw-polygon-fill", type: "fill", filter: ["all",["==","$type","Polygon"]],
      paint: { "fill-color": "#4a90d9", "fill-opacity": 0.25 } },
    { id: "gl-draw-polygon-stroke", type: "line", filter: ["all",["==","$type","Polygon"]],
      paint: { "line-color": "#4a90d9", "line-width": 2 } },
    { id: "gl-draw-vertex", type: "circle", filter: ["all",["==","meta","vertex"]],
      paint: { "circle-radius": 5, "circle-color": "#7eb8f7" } },
    { id: "gl-draw-midpoint", type: "circle", filter: ["all",["==","meta","midpoint"]],
      paint: { "circle-radius": 4, "circle-color": "#fff" } }
  ]
});

map.addControl(draw, "top-left");

let drawMode = false;

document.getElementById("draw-btn").addEventListener("click", () => {
  drawMode = !drawMode;
  if (drawMode) {
    draw.changeMode("draw_polygon");
    document.getElementById("draw-btn").classList.add("active");
    document.getElementById("draw-btn").textContent = "⏸ Drawing...";
    switchTab("draw-tab");
    showStatus("Click to place points · Double-click to close polygon");
  } else {
    draw.changeMode("simple_select");
    document.getElementById("draw-btn").classList.remove("active");
    document.getElementById("draw-btn").textContent = "✏ Draw Area";
    hideStatus();
  }
});

document.getElementById("clear-btn").addEventListener("click", () => {
  draw.deleteAll();
  drawMode = false;
  document.getElementById("draw-btn").classList.remove("active");
  document.getElementById("draw-btn").textContent = "✏ Draw Area";
  document.getElementById("report-output").innerHTML = \'<div class="placeholder">Draw a polygon on the map to generate a report for that area.</div>\';
  document.getElementById("upload-report-output").innerHTML = \'<div class="placeholder" style="color:#556; font-style:italic; text-align:center; padding:20px;">Upload a boundary file to generate a report for that area.</div>\';
  document.getElementById("export-btn").style.display = "none";
  document.getElementById("export-infographic-btn").style.display = "none";
  document.getElementById("upload-export-btn").style.display = "none";
  document.getElementById("upload-export-infographic-btn").style.display = "none";
  map.getSource("upload-boundary") && map.removeLayer("upload-boundary-fill") && map.removeLayer("upload-boundary-outline") && map.removeSource("upload-boundary");
  hideStatus();
  window._reportData = null;
  window._uploadReportData = null;
});

map.on("draw.create", generateDrawReport);
map.on("draw.update", generateDrawReport);

// ============================================================================
// REPORT GENERATION (draw or upload)
// Uses Turf.js to intersect drawn polygon with ALL tract features
// Note: We query rendered features — this works for visible tracts
// For a complete analysis, all tracts are queried from the source
// ============================================================================

function generateDrawReport(e) {
  drawMode = false;
  document.getElementById("draw-btn").classList.remove("active");
  document.getElementById("draw-btn").textContent = "✏ Draw Area";

  const drawnFeature = draw.getAll().features[0];
  if (!drawnFeature) return;

  showStatus("Analyzing tracts within drawn area...");

  // Query ALL features from the tile source (not just visible)
  // MapLibre querySourceFeatures returns features from loaded tiles
  const allFeatures = map.querySourceFeatures("tracts", { sourceLayer: LAYER_NAME });

  // Deduplicate by GEOID (tiles may return duplicates)
  const seen = new Set();
  const uniqueFeatures = allFeatures.filter(f => {
    if (!f.properties.GEOID || seen.has(f.properties.GEOID)) return false;
    seen.add(f.properties.GEOID);
    return true;
  });

  // Spatial filter: keep tracts that intersect the drawn polygon
  const intersecting = uniqueFeatures.filter(f => {
    try {
      return turf.booleanIntersects(drawnFeature, f);
    } catch { return false; }
  });

  hideStatus();

  if (intersecting.length === 0) {
    document.getElementById("report-output").innerHTML =
      \'<div class="placeholder">No tracts found in drawn area. Try zooming in and drawing a larger polygon, or pan to a populated area first.</div>\';
    return;
  }

  const reportHTML = buildReport(intersecting.map(f => f.properties), "Drawn Area");
  document.getElementById("report-output").innerHTML = reportHTML;
  document.getElementById("export-btn").style.display = "block";
  document.getElementById("export-infographic-btn").style.display = "block";
  window._reportData = intersecting.map(f => f.properties);
  switchTab("draw-tab");
}

// ============================================================================
// REPORT BUILDER
// Aggregates tract-level data to area-level summary
// ============================================================================

function buildReport(tracts, areaName) {
  const n = tracts.length;
  if (n === 0) return \'<div class="placeholder">No data</div>\';

  // Weighted averages (weight by total_pop where applicable)
  function wavg(field, weightField = "total_pop") {
    let sumW = 0, sumWV = 0;
    tracts.forEach(t => {
      const w = parseFloat(t[weightField]) || 0;
      const v = parseFloat(t[field]);
      if (!isNaN(v) && w > 0) { sumW += w; sumWV += w * v; }
    });
    return sumW > 0 ? sumWV / sumW : null;
  }

  function sum(field) {
    return tracts.reduce((acc, t) => acc + (parseFloat(t[field]) || 0), 0);
  }

  function pct(field, total) {
    const t = sum(total), v = sum(field);
    return t > 0 ? v / t * 100 : null;
  }

  const totalPop    = sum("total_pop");
  const totalJobs   = sum("jobs_total");
  const totalLF     = sum("lf_in_labor_force");
  const totalUnemp  = sum("lf_unemployed");
  const areaKm2     = sum("area_sqkm");

  const urate   = totalLF > 0 ? totalUnemp / totalLF * 100 : null;
  const medInc  = wavg("median_hh_income");
  const povRate = wavg("pct_poverty");
  const bacPlus = wavg("pct_bachelors_plus");
  const distress = wavg("economic_distress");

  window._reportData = tracts;

  return `
    <div class="report-title">📊 ${areaName} Report</div>
    <div class="report-meta">${n} census tracts · ${areaKm2.toFixed(1)} km² · ACS 2023 + LODES 2021</div>

    <div class="report-section">
      <div class="report-section-title">Population & Economy</div>
      <div class="stat-row"><span class="label">Total Population</span><span class="value">${totalPop.toLocaleString()}</span></div>
      <div class="stat-row"><span class="label">Median Household Income</span><span class="value">${medInc ? "$" + Math.round(medInc).toLocaleString() : "—"}</span></div>
      <div class="stat-row"><span class="label">Unemployment Rate</span><span class="value">${urate !== null ? urate.toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Poverty Rate</span><span class="value">${povRate !== null ? povRate.toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Economic Distress Index</span><span class="value">${distress !== null ? distress.toFixed(1) + "/100" : "—"}</span></div>
    </div>

    <div class="report-section">
      <div class="report-section-title">Employment (LODES 2021)</div>
      <div class="stat-row"><span class="label">Total Jobs Located Here</span><span class="value">${totalJobs.toLocaleString()}</span></div>
      <div class="stat-row"><span class="label">Jobs Density</span><span class="value">${areaKm2 > 0 ? (totalJobs/areaKm2).toFixed(0) + "/km²" : "—"}</span></div>
      <div class="stat-row"><span class="label">Resident Workers</span><span class="value">${sum("resident_workers").toLocaleString()}</span></div>
      <div class="stat-row"><span class="label">Jobs-to-Workers Ratio</span><span class="value">${sum("resident_workers") > 0 ? (totalJobs / sum("resident_workers")).toFixed(2) + "x" : "—"}</span></div>
      <div class="stat-row"><span class="label">Low-Wage Jobs</span><span class="value">${sum("jobs_low_wage").toLocaleString()}</span></div>
      <div class="stat-row"><span class="label">High-Wage Jobs</span><span class="value">${sum("jobs_high_wage").toLocaleString()}</span></div>
    </div>

    <div class="report-section">
      <div class="report-section-title">Education & Workforce</div>
      <div class="stat-row"><span class="label">Bachelor\'s Degree or Higher</span><span class="value">${bacPlus !== null ? bacPlus.toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Labor Force Participation</span><span class="value">${wavg("labor_force_part_rate") !== null ? wavg("labor_force_part_rate").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Work From Home</span><span class="value">${wavg("pct_wfh") !== null ? wavg("pct_wfh").toFixed(1) + "%" : "—"}</span></div>
    </div>

    <div class="report-section">
      <div class="report-section-title">Demographics</div>
      <div class="stat-row"><span class="label">Hispanic</span><span class="value">${wavg("pct_hispanic") !== null ? wavg("pct_hispanic").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Non-Hispanic White</span><span class="value">${wavg("pct_nh_white") !== null ? wavg("pct_nh_white").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Non-Hispanic Black</span><span class="value">${wavg("pct_nh_black") !== null ? wavg("pct_nh_black").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Non-Hispanic Asian</span><span class="value">${wavg("pct_nh_asian") !== null ? wavg("pct_nh_asian").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Foreign-Born</span><span class="value">${wavg("pct_foreign_born") !== null ? wavg("pct_foreign_born").toFixed(1) + "%" : "—"}</span></div>
    </div>

    <div class="report-section">
      <div class="report-section-title">Housing</div>
      <div class="stat-row"><span class="label">Owner-Occupied</span><span class="value">${wavg("pct_owner_occupied") !== null ? wavg("pct_owner_occupied").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Rent-Burdened</span><span class="value">${wavg("pct_rent_burdened") !== null ? wavg("pct_rent_burdened").toFixed(1) + "%" : "—"}</span></div>
      <div class="stat-row"><span class="label">Median Gross Rent</span><span class="value">${wavg("median_gross_rent") !== null ? "$" + Math.round(wavg("median_gross_rent")).toLocaleString() : "—"}</span></div>
    </div>
  `;
}

// ============================================================================
// CSV EXPORT
// ============================================================================

function exportReport() {
  if (!window._reportData || window._reportData.length === 0) return;
  downloadCSV(window._reportData, "edo_report_drawn_area.csv");
}

function exportUploadReport() {
  if (!window._uploadReportData || window._uploadReportData.length === 0) return;
  downloadCSV(window._uploadReportData, "edo_report_uploaded_boundary.csv");
}

function exportInfographicFromDraw() {
  exportInfographic("report-output", "edo_report_drawn_area_infographic.png");
}

function exportInfographicFromUpload() {
  exportInfographic("upload-report-output", "edo_report_uploaded_boundary_infographic.png");
}

function downloadCSV(data, filename) {
  const keys = Object.keys(data[0]).filter(k => k !== "geometry");
  const header = keys.join(",");
  const rows = data.map(row =>
    keys.map(k => {
      const v = row[k];
      if (v === null || v === undefined) return "";
      if (typeof v === "string" && v.includes(",")) return `"${v}"`;
      return v;
    }).join(",")
  );
  const csv = [header, ...rows].join("\\n");
  const blob = new Blob([csv], { type: "text/csv" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = filename;
  a.click();
}

async function exportInfographic(containerId, filename) {
  const container = document.getElementById(containerId);
  if (!container || container.querySelector(".placeholder")) return;

  showStatus("Rendering infographic...");
  try {
    const canvas = await html2canvas(container, {
      backgroundColor: "#0a1e35",
      scale: 2,
      useCORS: true
    });
    const link = document.createElement("a");
    link.href = canvas.toDataURL("image/png");
    link.download = filename;
    link.click();
  } finally {
    hideStatus();
  }
}

// ============================================================================
// UPLOAD BOUNDARY
// ============================================================================

const fileInput = document.getElementById("file-input");

fileInput.addEventListener("change", e => {
  const file = e.target.files[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = ev => {
    try {
      const geojson = JSON.parse(ev.target.result);
      loadBoundary(geojson, file.name);
    } catch(err) {
      alert("Could not parse GeoJSON file: " + err.message);
    }
  };
  reader.readAsText(file);
});

const uploadZone = document.getElementById("upload-zone");
uploadZone.addEventListener("dragover", e => { e.preventDefault(); uploadZone.classList.add("drag-over"); });
uploadZone.addEventListener("dragleave", () => uploadZone.classList.remove("drag-over"));
uploadZone.addEventListener("drop", e => {
  e.preventDefault();
  uploadZone.classList.remove("drag-over");
  const file = e.dataTransfer.files[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = ev => {
    try {
      const geojson = JSON.parse(ev.target.result);
      loadBoundary(geojson, file.name);
    } catch(err) {
      alert("Could not parse GeoJSON file: " + err.message);
    }
  };
  reader.readAsText(file);
});

function loadBoundary(geojson, filename) {
  // Remove existing upload layer if any
  ["upload-boundary-fill","upload-boundary-outline"].forEach(id => {
    if (map.getLayer(id)) map.removeLayer(id);
  });
  if (map.getSource("upload-boundary")) map.removeSource("upload-boundary");

  map.addSource("upload-boundary", { type: "geojson", data: geojson });
  map.addLayer({ id: "upload-boundary-fill",    type: "fill", source: "upload-boundary",
    paint: { "fill-color": "#e94560", "fill-opacity": 0.15 } });
  map.addLayer({ id: "upload-boundary-outline", type: "line", source: "upload-boundary",
    paint: { "line-color": "#e94560", "line-width": 2 } });

  // Zoom to boundary
  const bbox = turf.bbox(geojson);
  map.fitBounds([[bbox[0],bbox[1]],[bbox[2],bbox[3]]], { padding: 40 });

  // Run the same intersection analysis
  showStatus("Analyzing tracts within uploaded boundary...");
  setTimeout(() => {
    const allFeatures = map.querySourceFeatures("tracts", { sourceLayer: LAYER_NAME });
    const seen = new Set();
    const uniqueFeatures = allFeatures.filter(f => {
      if (!f.properties.GEOID || seen.has(f.properties.GEOID)) return false;
      seen.add(f.properties.GEOID);
      return true;
    });

    const boundary = geojson.type === "FeatureCollection" ? geojson.features[0] : geojson;
    const intersecting = uniqueFeatures.filter(f => {
      try { return turf.booleanIntersects(boundary, f); } catch { return false; }
    });

    hideStatus();
    if (intersecting.length === 0) {
      document.getElementById("upload-report-output").innerHTML =
        \'<div class="placeholder">No tracts found in uploaded boundary. Zoom to the area and try again.</div>\';
      document.getElementById("upload-export-btn").style.display = "none";
      document.getElementById("upload-export-infographic-btn").style.display = "none";
      window._uploadReportData = null;
      switchTab("upload-tab");
      return;
    }

    const reportHTML = buildReport(intersecting.map(f => f.properties), filename.replace(".geojson","").replace(".json",""));
    document.getElementById("upload-report-output").innerHTML = reportHTML;
    document.getElementById("upload-export-btn").style.display = "block";
    document.getElementById("upload-export-infographic-btn").style.display = "block";
    window._uploadReportData = intersecting.map(f => f.properties);
    switchTab("upload-tab");
  }, 800); // small delay to let tiles load after fitBounds
}

// ============================================================================
// TABS
// ============================================================================

document.querySelectorAll(".tab-btn").forEach(btn => {
  btn.addEventListener("click", () => switchTab(btn.dataset.tab));
});

function switchTab(id) {
  document.querySelectorAll(".tab-btn").forEach(b => b.classList.toggle("active", b.dataset.tab === id));
  document.querySelectorAll(".tab-content").forEach(c => c.classList.toggle("active", c.id === id));
}

// ============================================================================
// STATUS BAR HELPERS
// ============================================================================

function showStatus(msg) {
  const bar = document.getElementById("status-bar");
  bar.textContent = msg;
  bar.style.display = "block";
}
function hideStatus() {
  document.getElementById("status-bar").style.display = "none";
}

</script>
</body>
</html>
')

# Write the file
writeLines(html_content, "output/index.html")
message("✓ Map written to: output/index.html")
message("")
message("=== IMPORTANT: PMTiles URL ===")
message("Current setting: PMTILES_URL = '", PMTILES_URL, "'")
message("For local testing: open index.html via a local server (see 06_hosting.md)")
message("For your academic site: update PMTILES_URL in this script and re-run")
