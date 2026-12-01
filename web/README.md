# OSM Water Explorer: web frontend

A static frontend (HTML + ES modules, no build step) for the EndFrame Labs projects page.
It's a port of the Shiny v2.0 UI: map, 5 charts, a searchable table, and CSV/GeoJSON export.

## Run locally (mock data)

Any static server works. ES modules don't load from `file://`.

```bash
cd web && python3 -m http.server 8080
```

Then open http://localhost:8080. `js/config.js` has `useMock: true`, so it loads `mock/water.json`
(46 Harare polygons pulled from `docs/water_map_interactive.html`).

## Hook up the backend

1. Build the plumber API to match [API.md](API.md).
2. Set `useMock: false` in `js/config.js` (`apiBase` defaults to `/api`).

## Tests

```bash
node --test web/js/*.test.js
```

## Deployment (Proxmox LXC)

The plan is one LXC that runs nginx and the plumber API:

```
internet ── reverse proxy / tunnel ── LXC: nginx
                                         ├─ /        → web/ (static)
                                         ├─ /api/    → plumber on 127.0.0.1:8000 (public, rate-limited)
                                         └─ /admin/  → private only (LAN/VPN/Access policy), not built yet
```

```nginx
limit_req_zone $binary_remote_addr zone=osm:10m rate=6r/m;
server {
  listen 80;
  root /srv/osm-explorer/web;
  location /api/ { limit_req zone=osm burst=3 nodelay; proxy_pass http://127.0.0.1:8000/; proxy_read_timeout 120s; }
  location /admin/ { allow 192.168.0.0/16; allow 100.64.0.0/10; deny all; proxy_pass http://127.0.0.1:8000/admin/; }
}
```

Overpass queries are slow and the public Overpass servers have usage limits, so keep the public `/api/` rate-limited.

## Embedding in endframelabs.co.zw/projects.html

Either link a project card to the deployed URL, or embed it:

```html
<iframe src="https://<your-demo-host>/" title="OSM Water Explorer" style="width:100%;height:80vh;border:0" loading="lazy"></iframe>
```

The CSS variables at the top of `css/style.css` are copied from the site's `site.css`; update both together.
