# OSM Water Features Explorer

> A global, place-based explorer and research prototype for assessing when community-mapped waterways are fit for preliminary catchment analysis, where coverage gaps occur, and where mapped data should be verified. Built with R, Shiny, and OpenStreetMap.

[![R](https://img.shields.io/badge/R-%3E%3D4.1-276DC3?logo=r)](https://www.r-project.org/)
[![Self-hosted](https://img.shields.io/badge/deploy-Docker%20Compose-2496ED?logo=docker&logoColor=white)](compose.yaml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## What it does

- **Map-led dashboard** — responsive layout, prominent summary metrics, and readable analytical charts
- **Multi-layer support** — query natural water, waterways (auto-buffered), and reservoirs in one click
- **Analytics tab** — six interactive Plotly charts, including nearest-feature distance
- **Spatial context** — centroid proximity plus feature-size and cumulative-area summaries
- **Spatial exports** — GeoJSON and GeoPackage downloads alongside HTML map and CSV
- **Automatic query reports** — a downloadable HTML summary after each place search, including layers, retrieval time, area metrics, largest features, and interpretation notes
- **Location-aware area calculation** — chooses a local UTM zone for the searched area
- **Leaflet upgrades** — fullscreen control, layer switcher, highlighted polygons on hover

---

## Features

| Feature | Description |
|---|---|
| 🔍 **Global place search** | Search cities and smaller regions anywhere in the world, subject to public OSM service limits |
| 💧 **Multi-type queries** | Natural water, waterways, reservoirs |
| 📊 **Analytics dashboard** | Area and size distributions, cumulative area share, feature types, and nearest-feature distances |
| 📋 **Data table** | Searchable, sortable DT table with Excel/CSV export |
| 🗺 **Interactive map** | Leaflet with dark/satellite/street basemaps + fullscreen |
| 📦 **Spatial exports** | Download CSV, GeoJSON, GeoPackage, or a standalone HTML map |
| 📝 **Query report** | Automatically prepare a standalone HTML report for every completed search, including searches with no matching features |
| 🎚 **Exploration filters** | Filter small features and set the display buffer used for waterways |
| ⚡ **Query cache** | Reuse recent searches in the running app process |

---

## Run it on your homelab

The active v2 app is the root-level `app.R`. `OSM_shiny_app/app.R` is the older v1 app and is kept for reference. The Compose setup builds the v2 app in a Rocker Shiny container and binds it to localhost on port 3838. A Caddy profile is available for public HTTPS access after DNS and router configuration.

Use a small Debian or Ubuntu VM in Proxmox with Docker Engine and the Compose plugin. A VM keeps the Docker setup simple to maintain and isolates the app from the Proxmox host.

```sh
git clone https://github.com/Anesu-Chimbi/Downloading-OSM-data-in-R.git
cd Downloading-OSM-data-in-R
docker compose up --build -d
```

Open <http://localhost:3838>. To stop the app, run `docker compose down`.

The default binding is local to the homelab host. For a public demo, configure DNS for `water.endframelabs.co.zw`, copy `.env.example` to `.env`, and forward ports 80 and 443 to the VM. Then start the HTTPS proxy with:

```sh
docker compose --profile public up --build -d
```

Caddy obtains and renews the HTTPS certificate for `APP_DOMAIN`. Do not expose port 3838 directly to the internet. Keep Proxmox and container administration on SSH or your private VPN; the Shiny app itself has no admin panel. If your ISP uses CGNAT or inbound ports are unavailable, use a public ingress tunnel that can serve the portfolio hostname, or keep the app private.

The app queries public OpenStreetMap services and loads map tiles from its selected providers, so the homelab needs outbound internet access. Recent searches are cached in memory for up to 30 minutes; restarts clear the cache. New live queries have a 10-second cooldown, and search areas wider than two degrees are rejected to avoid broad Overpass requests. Public geocoding and Overpass services have usage limits, so keep this a low-traffic portfolio demo.

## Purpose and query reports

The portfolio direction is a reproducible OSM hydrography fitness-for-use assessment. It asks when mapped rivers and surface-water features are dependable enough for preliminary catchment analysis, where gaps occur, and where a user should verify the map before relying on it. The dashboard currently provides exploratory summaries; completeness and positional-accuracy claims require an independent, compatible reference dataset and a documented matching protocol. See [the research design](docs/research-design.md) for the proposed MSc-level study question and validation plan.

The current explorer summarizes selected OSM layers, calculated geometry areas, approximate centroid proximity, and the largest returned features. It does not establish ground truth about water availability, quality, flow, or flood risk.

### Independent hydrography assessment

The repository also includes a first offline research workflow component at [`scripts/assess_hydrography.R`](scripts/assess_hydrography.R). It compares OSM waterways with an independent line reference inside a user-defined polygon AOI. It creates a tolerance-sensitivity table for length-based precision, recall, and F1; descriptive sampled nearest-line proximity summaries in both directions; a standalone HTML report; a provenance manifest; and GeoPackages containing matched and unmatched lines. The proximity summaries include unmatched parts and are not matched-only positional-accuracy estimates.

Prepare three spatial inputs: an OSM waterway line extract, a dated and documented reference hydrography line layer, and a polygon AOI. Reprojecting is handled by the script, but every input must have a valid declared CRS. Use a compact AOI suitable for the local azimuthal-equidistant analysis projection. Harmonize waterway classes before comparison and record the filter used. The OSM snapshot date, OSM filter, reference label, and reference date are required metadata; reference scale or resolution should also be supplied.

Install the command-line dependencies and run the analysis:

```r
install.packages(c("sf", "units", "htmltools"))
```

```sh
Rscript --vanilla scripts/assess_hydrography.R \
  --osm data/osm_waterways.gpkg --osm-layer waterways \
  --reference data/reference_hydrography.gpkg --reference-layer hydrography \
  --aoi data/catchment.geojson \
  --output results/catchment-001 \
  --tolerances-m 25,50,100 \
  --osm-snapshot 2026-12-01 \
  --osm-filter 'waterway=river,stream' \
  --reference-label 'Documented regional hydrography' \
  --reference-date 2025-06-30 \
  --reference-scale '1:25,000' \
  --sample-interval-m 100
```

The output directory must be new or empty. The run manifest records input hashes, layer names, AOI bounds, software versions, spatial-library versions, and analysis settings. Keep the source data and its license/attribution details with the research archive; an MD5 hash identifies a file but does not establish its authority or quality.

Length precision, recall, and F1 here are geometric overlap measures under a stated buffer tolerance. They are not measures of hydrological correctness. Scores depend on reference completeness, scale, date, class harmonization, and generalization. The two-way sampled offsets summarize overall proximity between mapped lines; they do not measure flow, network connectivity, or matched-only positional accuracy. This is a reproducible baseline, not the complete MSc analysis: the proposed work still requires a reference-data audit, multiple selected catchments, stratified and spatially aware analysis, uncertainty treatment, and a separate protocol for polygon features. Do not treat HydroRIVERS omissions below its documented network-selection thresholds as evidence that a local stream is absent, and do not use satellite water-occurrence rasters as a like-for-like line reference. The proposed multi-region study design and reference-data caveats are in [`docs/research-design.md`](docs/research-design.md).

The search is global: enter a city, district, or other compact place in any country. Results are queried from public OpenStreetMap services, so this is not an unrestricted whole-country or whole-continent downloader. Search extents wider than two degrees in either direction are declined to protect shared service capacity; split large geographies into smaller queries.

After each completed search, the app prepares a standalone HTML report. It records the search place and bounds, retrieval time, selected layers, projection, whether the result came from the app cache, counts by layer, summary metrics, and up to ten of the largest returned geometries. An empty result still produces a report documenting the search and result. The report includes OSM attribution and interpretation limits. Use the CSV, GeoJSON, or GeoPackage exports when you need the complete returned dataset.

## Repository Structure

```
.
├── app.R                              # Active Shiny dashboard (v2)
├── Dockerfile                         # Self-hosted container image
├── compose.yaml                       # Local-only homelab deployment
├── Caddyfile                          # Optional HTTPS reverse proxy
├── .env.example                       # Public demo hostname
├── OSM_shiny_app/
│   └── app.R                          # Legacy v1 app
├── harare_water_analysis.qmd          # Harare case-study report
├── data/
│   ├── zw_water_sf_simple.shp         # Processed Harare shapefile
│   ├── zw_water_sf_simple.shx
│   ├── zw_water_sf_simple.dbf
│   └── zw_water_sf_simple.prj
├── docs/
│   ├── water_map.png                  # Static export
│   └── water_map_interactive.html     # Interactive Leaflet export
└── README.md
```

---

## Run locally in R

```r
install.packages(c(
  "shiny", "bslib", "osmdata", "rmapshaper", "sf", "leaflet",
  "leaflet.extras", "htmlwidgets", "dplyr", "ggplot2", "plotly", "DT", "units"
))
shiny::runApp(".")
```

---

## Spatial Analysis

The app computes the following measures for the selected features:

1. **Location-aware area** — calculate from source geometries in a local UTM CRS, or a global equal-area CRS outside UTM latitude bands, then simplify for display.
2. **Feature size classes** — Small, Medium, Large, and Very Large.
3. **Nearest-feature distance** — straight-line distance between projected centroids in the full query result; it is a proximity measure, not a hydrological connection.
4. **Cumulative area share** — compare how much mapped area is represented by the largest features.

Waterway lines are buffered by the selected distance before area is calculated. Buffers and centroid distances use a local azimuthal-equidistant projection; reported waterway area represents the display corridor. The app does not establish water volume, flow, water quality, or complete inventory coverage.

---

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

---

## License

MIT © Anesu Chimbi
