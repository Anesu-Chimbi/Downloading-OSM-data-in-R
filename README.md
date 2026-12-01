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

## Features

| Feature | Description |
|---|---|
| Global place search | Search cities and smaller regions anywhere in the world, subject to public OSM service limits |
| Multi-type queries | Natural water, waterways, reservoirs |
| Analytics dashboard | Area and size distributions, cumulative area share, feature types, and nearest-feature distances |
| Data table | Searchable, sortable DT table with Excel/CSV export |
| Interactive map | Leaflet with dark/satellite/street basemaps + fullscreen |
| Spatial exports | Download CSV, GeoJSON, GeoPackage, or a standalone HTML map |
| Query report | Standalone HTML report for completed searches, including searches with no matching features |
| Exploration filters | Filter small features and set the display buffer used for waterways |
| Query cache | Reuse recent searches in the running app process |

## Run it on your homelab

The active v2 app is the root-level app.R. OSM_shiny_app/app.R is the older v1 app and is kept for reference. GitHub Actions builds and publishes the container image to ghcr.io/anesu-chimbi/downloading-osm-data-in-r whenever changes reach main.

Use a Debian or Ubuntu VM in Proxmox with Docker Engine and the Compose plugin. Clone this repository on the VM:

```sh
git clone https://github.com/Anesu-Chimbi/Downloading-OSM-data-in-R.git
cd Downloading-OSM-data-in-R
```

If the GHCR package is private, authenticate once on the VM with a GitHub token that has read:packages access. Keep the token out of shell history and source control. Then pull and start the private-by-default service:

```sh
docker login ghcr.io -u YOUR_GITHUB_USERNAME
docker compose pull
docker compose up -d
```

The app listens on 127.0.0.1:3838 on the VM. Put a reverse proxy in front for LAN or public access. To enable the included Caddy profile, point DNS for your domain to the VM, configure router/firewall forwarding for ports 80 and 443, then set APP_DOMAIN in a .env file and run:

```sh
docker compose pull
docker compose --profile public up -d
```

The first image build can take several minutes. Subsequent builds use GitHub Actions cache
