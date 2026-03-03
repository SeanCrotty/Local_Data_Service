# 06_hosting.md
# Hosting the EDO Map on Your Academic Website

## What You'll Upload

After running all five R scripts, your `output/` folder will contain:

```
output/
  texas_tracts.pmtiles   ← big file (150–400 MB), the tile data
  index.html             ← the map (references the .pmtiles file)
```

These two files go together. The map will not work if one is missing or if
the `PMTILES_URL` in `index.html` is wrong.

---

## Step 1: Configure the URL Before Building

**Before running `05_build_map.R`**, decide where the files will live on your
server and edit the `PMTILES_URL` line at the top of `05_build_map.R`:

```r
# Example — replace with your actual URL:
PMTILES_URL <- "https://faculty.tcu.edu/yourusername/edo-map/texas_tracts.pmtiles"
```

Then re-run `05_build_map.R` so the URL is baked into `index.html`.

---

## Step 2: Configure Your Web Server for PMTiles

PMTiles works via **HTTP Range Requests** — the browser fetches only the
tile chunks it needs, not the entire file. Your server must:

1. **Allow HTTP Range Requests** — most modern servers do by default
2. **Allow large files** — some servers block files > 50MB by upload or `.htaccess` rules
3. **Set CORS headers** — required if `index.html` and `texas_tracts.pmtiles` are on
   different domains (not needed if they're in the same folder)

### For Apache (common in academic hosting)

Create a `.htaccess` file in the same folder as your map files:

```apache
# .htaccess — place in the same folder as index.html and texas_tracts.pmtiles

# Allow range requests (needed for PMTiles)
Header set Accept-Ranges bytes

# CORS headers (only needed if files are on different domains)
Header set Access-Control-Allow-Origin "*"
Header set Access-Control-Allow-Headers "Range"
Header set Access-Control-Expose-Headers "Content-Range, Content-Length, Accept-Ranges"

# Allow large files (if your server has limits)
php_value upload_max_filesize 500M
php_value post_max_size 500M

# MIME type for PMTiles
AddType application/vnd.pmtiles .pmtiles
```

### For Nginx (less common in academic hosting)

Add to your server block:

```nginx
location ~ \.pmtiles$ {
    add_header Access-Control-Allow-Origin "*";
    add_header Access-Control-Allow-Headers "Range";
    add_header Access-Control-Expose-Headers "Content-Range, Content-Length, Accept-Ranges";
    types { application/vnd.pmtiles pmtiles; }
}
```

---

## Step 3: Upload Files

Use FTP, SFTP, or your university's web file manager to upload:

```
your-web-space/
  edo-map/
    index.html
    texas_tracts.pmtiles
    .htaccess               ← (if using Apache)
```

**Note on file size:** If your FTP client times out uploading the large PMTiles
file, try `scp` via Terminal instead:

```bash
scp output/texas_tracts.pmtiles username@faculty.tcu.edu:~/public_html/edo-map/
```

---

## Step 4: Test

1. Open your browser and navigate to your URL, e.g.:
   `https://faculty.tcu.edu/yourusername/edo-map/`

2. Open browser DevTools (F12) → Network tab

3. Look for the `texas_tracts.pmtiles` request — it should show status `206 Partial Content`
   (not `200 OK` — 206 confirms range requests are working)

4. If you see `CORS error` in the console: the `.htaccess` CORS headers aren't
   taking effect — contact your IT department and share the `.htaccess` contents

5. If tiles don't appear but no error: check that `PMTILES_URL` in `index.html`
   exactly matches the actual file URL (including https://)

---

## Step 5: Local Testing Before Upload

To test locally (you **cannot** just open index.html as a file — browsers block
local file requests for security):

```bash
# In Terminal, navigate to your output folder:
cd /path/to/your/project/output

# Install a local server that supports HTTP Range requests:
python3 -m pip install --user rangehttpserver

# Start the range-capable server:
python3 -m RangeHTTPServer 8080

# Then open in browser:
# http://localhost:8080
```

PMTiles requires byte-range responses. If your local server returns `200 OK` for
`.pmtiles` requests instead of `206 Partial Content`, map data will often fail to
render.

Optional quick check:

```bash
curl -I -H "Range: bytes=0-99" http://localhost:8080/texas_tracts.pmtiles
```

You should see `206 Partial Content`.

---

## Alternative: Host on GitHub Pages (free, no IT needed)

If your TCU hosting is problematic for large files, GitHub Pages is free and
handles PMTiles well:

1. Create a GitHub account (or use existing)
2. Create a new repository named `edo-map`
3. Upload `index.html`, `texas_tracts.pmtiles`, (no .htaccess needed)
4. Go to Settings → Pages → Source: main branch → root
5. Your map will be live at: `https://yourusername.github.io/edo-map/`

**GitHub file size limit:** Files up to 100MB work fine. For files 100–400MB,
use Git Large File Storage (LFS):

```bash
# In Terminal:
brew install git-lfs
git lfs install
git lfs track "*.pmtiles"
git add .gitattributes
git add texas_tracts.pmtiles
git commit -m "Add PMTiles data"
git push
```

---

## Sharing with EDO Groups

Once live, share the URL with each group. They can:
- Use the **Draw Area** tool to trace their service zone
- Get an instant demographic + employment report
- Click **Export CSV** to download tract-level data for their area
- Click **Export Infographic** to download the summary report as a PNG image
- Upload a GeoJSON boundary file if they already have their zone digitized

### Providing GeoJSON boundaries to groups

If you want to pre-load an EDO boundary so groups don't have to draw:

1. Get their boundary as a shapefile
2. Convert in R:
   ```r
   library(sf)
   edo_boundary <- st_read("edo_zone.shp")
   st_write(edo_boundary, "edo_zone.geojson")
   ```
3. Email them the `.geojson` file — they drag it into the Upload tab

---

## Updating the Data

When new ACS or LODES data is released:
1. Re-run scripts 01 through 04 (update the year constants at the top)
2. Replace `texas_tracts.pmtiles` on your server
3. No changes needed to `index.html` unless you add new variables
