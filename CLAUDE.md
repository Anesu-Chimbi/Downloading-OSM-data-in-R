# Project notes

## Decisions (keep these)
- **Hosting:** Proxmox LXC in the owner's homelab (nginx + R plumber API in one container).
- **Access:** public demo (explorer UI + rate-limited `/api/`) **and** a private admin (`/admin/`, LAN/VPN only).
- **Website:** frontend gets added to https://endframelabs.co.zw/projects.html.
- **Split of work:** owner builds the R plumber backend; frontend lives in `web/` (plain HTML/JS, no build step, styled with the endframelabs.co.zw tokens (site.css) incl. dark/light theme).
- **Contract:** `web/API.md` is the source of truth between frontend and backend. `web/mock/water.json` must stay valid against it.

## Commands
- Frontend tests: `node --test web/js/*.test.js`
- Local preview: `cd web && python3 -m http.server 8080`
- Shiny app (legacy): `shiny::runApp("app.R")`
