/* global L, Plotly */
import { fetchWater } from "./api.js";
import { FEATURE_TYPES, SIZE_CLASSES, toRows, summary, countBy, lorenz, formatArea, toCsv } from "./stats.js";

const $ = (s) => document.querySelector(s);
const root = document.documentElement;
const css = (name) => getComputedStyle(root).getPropertyValue(name).trim();
const VAR_BY_LABEL = Object.fromEntries(Object.values(FEATURE_TYPES).map((t) => [t.label, t.cssVar]));
const typeColor = (label) => css(VAR_BY_LABEL[label]);

const state = { data: null, rows: [], sort: { key: "area_m2", dir: -1 }, controller: null, chartsDirty: false };

// ── Map ───────────────────────────────────────────────────────
const map = L.map("map").setView([-17.83, 31.05], 11);
const carto = (style) => L.tileLayer(`https://{s}.basemaps.cartocdn.com/${style}/{z}/{x}/{y}{r}.png`, {
  attribution: "&copy; OpenStreetMap contributors &copy; CARTO", maxZoom: 19 });
const basemaps = {
  dark: carto("dark_all"),
  light: carto("light_all"),
  satellite: L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}", {
    attribution: "Tiles &copy; Esri", maxZoom: 19 }),
  street: L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution: "&copy; OpenStreetMap contributors", maxZoom: 19 }),
};
let basemap = null;
L.control.scale().addTo(map);
let dataLayer = null;

function setBasemap() {
  const choice = $("#basemap").value;
  const next = basemaps[choice === "theme" ? root.dataset.theme : choice];
  if (next === basemap) return;
  if (basemap) map.removeLayer(basemap);
  basemap = next.addTo(map);
}
$("#basemap").addEventListener("change", setBasemap);

const featureStyle = (f) => {
  const c = typeColor(f.properties.feature_type);
  return { color: c, fillColor: c, weight: 1, fillOpacity: 0.45 };
};

function popup(p) {
  // OSM names are untrusted, so build with textContent, never innerHTML.
  const name = Object.assign(document.createElement("div"), { className: "pop-name", textContent: p.name || "Unnamed" });
  const meta = Object.assign(document.createElement("div"), { className: "pop-meta", textContent: `${p.feature_type} · ${formatArea(p.area_m2)}` });
  const el = document.createElement("div");
  el.append(name, meta);
  return el;
}

function renderMap(data) {
  if (dataLayer) map.removeLayer(dataLayer);
  dataLayer = L.geoJSON(data.features, {
    style: featureStyle,
    onEachFeature: (f, layer) => {
      layer.bindPopup(() => popup(f.properties));
      layer.on({
        mouseover: () => layer.setStyle({ weight: 2.5, fillOpacity: 0.75 }),
        mouseout: () => dataLayer.resetStyle(layer),
      });
    },
  }).addTo(map);
  const [w, s, e, n] = data.bbox;
  map.fitBounds([[s, w], [n, e]]);
}

// ── Summary ───────────────────────────────────────────────────
function renderStats(rows, spatial) {
  const s = summary(rows);
  const items = [
    ["Features", rows.length ? s.count.toLocaleString() : "0"],
    ["Total area", formatArea(s.total_m2)],
    ["Largest", formatArea(s.largest_m2)],
    ["Mean size", formatArea(s.mean_m2)],
  ];
  // Spatial stats come from the backend; omit the cells rather than show placeholders.
  if (spatial?.morans_i != null) items.push(["Moran's I", spatial.morans_i.toFixed(3)]);
  if (spatial?.mean_nn_m != null) items.push(["Mean NN dist", `${Math.round(spatial.mean_nn_m)} m`]);
  $("#stats").replaceChildren(...items.map(([label, value]) => {
    const div = document.createElement("div");
    div.append(Object.assign(document.createElement("dt"), { textContent: label }),
      Object.assign(document.createElement("dd"), { textContent: value }));
    return div;
  }));
}

// ── Charts ────────────────────────────────────────────────────
const PLOT_CFG = { displayModeBar: false, responsive: true };
function plot(id, traces, layout = {}) {
  const axis = { gridcolor: css("--border2"), zerolinecolor: css("--border2"), linecolor: css("--border2"),
    tickfont: { family: "JetBrains Mono, monospace", size: 10, color: css("--t3") } };
  Plotly.react(id, traces, {
    paper_bgcolor: "rgba(0,0,0,0)", plot_bgcolor: "rgba(0,0,0,0)",
    font: { family: "Space Grotesk, sans-serif", color: css("--t2"), size: 11 },
    margin: { l: 48, r: 8, t: 8, b: 48 }, showlegend: false,
    hoverlabel: { bgcolor: css("--bg3"), bordercolor: css("--border2"), font: { color: css("--t1"), family: "JetBrains Mono, monospace", size: 11 } },
    ...layout,
    xaxis: { ...axis, ...layout.xaxis }, yaxis: { ...axis, ...layout.yaxis },
  }, PLOT_CFG);
}

function renderCharts(rows) {
  const ids = ["chart-hist", "chart-top", "chart-size", "chart-lorenz", "chart-type"];
  if (!rows.length) {
    ids.forEach((id) => { Plotly.purge(id); $(`#${id}`).innerHTML = '<p class="empty">No features to chart.</p>'; });
    return;
  }
  ids.forEach((id) => $(`#${id}`).querySelector(".empty")?.remove());
  const accent = css("--a");

  // Histogram of log10(area): binned by hand because plotly-basic has no histogram trace.
  const logs = rows.map((r) => Math.log10(Math.max(r.area_m2, 1)));
  const lo = Math.floor(Math.min(...logs)), hi = Math.ceil(Math.max(...logs)) || lo + 1;
  const step = 0.25, bins = Array.from({ length: Math.max(1, Math.round((hi - lo) / step)) }, (_, i) => lo + i * step);
  const counts = bins.map((b) => logs.filter((v) => v >= b && v < b + step).length);
  counts[counts.length - 1] += logs.filter((v) => v === hi).length;
  plot("chart-hist", [{ type: "bar", x: bins.map((b) => 10 ** (b + step / 2)), y: counts, marker: { color: accent },
    hovertemplate: "%{x:.3s} m² · %{y}<extra></extra>" }],
    { xaxis: { type: "log", title: { text: "Area (m²)" } }, yaxis: { title: { text: "Count" } }, bargap: 0.08 });

  const top = [...rows].sort((a, b) => b.area_m2 - a.area_m2).slice(0, 10).reverse();
  plot("chart-top", [{ type: "bar", orientation: "h", y: top.map((r, i) => `${r.name} · ${top.length - i}`),
    x: top.map((r) => r.area_m2 / 1e4), marker: { color: top.map((r) => typeColor(r.feature_type)) },
    hovertemplate: "%{y}<br>%{x:.2f} ha<extra></extra>" }],
    { margin: { l: 120, r: 8, t: 8, b: 48 }, xaxis: { title: { text: "Area (ha)" } } });

  const sizes = countBy(rows, "size_class", SIZE_CLASSES.map((c) => c.label));
  plot("chart-size", [{ type: "bar", x: Object.keys(sizes).map((k) => k.replace(" (", "<br>(")), y: Object.values(sizes),
    marker: { color: accent }, hovertemplate: "%{y}<extra></extra>" }], { yaxis: { title: { text: "Count" } } });

  const lz = lorenz(rows);
  plot("chart-lorenz", [
    { type: "scatter", mode: "lines", x: [0, 1], y: [0, 1], line: { color: css("--t3"), dash: "dot", width: 1 }, hoverinfo: "skip" },
    { type: "scatter", mode: "lines", x: lz.x, y: lz.y, fill: "tozeroy", fillcolor: css("--adim"), line: { color: accent, width: 2 },
      hovertemplate: "%{x:.0%} of features hold %{y:.0%} of area<extra></extra>" },
  ], { xaxis: { title: { text: "Share of features, smallest first" }, tickformat: ".0%" }, yaxis: { title: { text: "Share of area" }, tickformat: ".0%" } });

  const types = countBy(rows, "feature_type");
  plot("chart-type", [{ type: "pie", hole: 0.62, labels: Object.keys(types), values: Object.values(types), sort: false,
    textinfo: "none", marker: { colors: Object.keys(types).map(typeColor), line: { color: css("--bg2"), width: 2 } },
    hovertemplate: "%{label} · %{value}<extra></extra>" }],
    { showlegend: true, legend: { orientation: "h", font: { family: "JetBrains Mono, monospace", size: 11 } }, margin: { l: 8, r: 8, t: 8, b: 8 } });
}

// ── Table ─────────────────────────────────────────────────────
function renderTable() {
  const q = $("#filter").value.trim().toLowerCase();
  const { key, dir } = state.sort;
  const rows = state.rows
    .filter((r) => !q || `${r.name} ${r.feature_type} ${r.osm_id}`.toLowerCase().includes(q))
    .sort((a, b) => (a[key] > b[key] ? 1 : a[key] < b[key] ? -1 : 0) * dir);
  $("#table tbody").replaceChildren(...rows.map((r) => {
    const tr = document.createElement("tr");
    for (const [v, cls] of [[r.name], [r.feature_type], [formatArea(r.area_m2), "num"], [r.size_class], [r.osm_id, "mono"]]) {
      tr.append(Object.assign(document.createElement("td"), { textContent: v, className: cls || "" }));
    }
    return tr;
  }));
  document.querySelectorAll("#table th").forEach((th) => {
    if (th.querySelector("button").dataset.sort === key) th.setAttribute("aria-sort", dir > 0 ? "ascending" : "descending");
    else th.removeAttribute("aria-sort");
  });
}
$("#filter").addEventListener("input", renderTable);
document.querySelectorAll("#table th button").forEach((btn) => btn.addEventListener("click", () => {
  const k = btn.dataset.sort;
  state.sort = { key: k, dir: state.sort.key === k ? -state.sort.dir : (k === "area_m2" ? -1 : 1) };
  renderTable();
}));

// ── Tabs (arrow-key navigation per WAI-ARIA tabs pattern) ─────
const tabs = [...document.querySelectorAll('[role="tab"]')];
function selectTab(tab) {
  tabs.forEach((t) => {
    const on = t === tab;
    t.setAttribute("aria-selected", on);
    t.tabIndex = on ? 0 : -1;
    $(`#${t.getAttribute("aria-controls")}`).hidden = !on;
  });
  if (tab.id === "tab-map") map.invalidateSize();
  // Plotly mis-sizes charts drawn inside a hidden panel, so draw only once the panel is visible.
  if (tab.id === "tab-analytics" && state.chartsDirty) { renderCharts(state.rows); state.chartsDirty = false; }
}
tabs.forEach((t, i) => {
  t.addEventListener("click", () => selectTab(t));
  t.addEventListener("keydown", (e) => {
    const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!d) return;
    const next = tabs[(i + d + tabs.length) % tabs.length];
    next.focus();
    selectTab(next);
  });
});

// ── Theme (same sessionStorage key as the site) ───────────────
function setTheme(t) {
  root.dataset.theme = t;
  try { sessionStorage.setItem("theme", t); } catch { /* storage blocked: theme still applies for this view */ }
  $('meta[name="theme-color"]').content = t === "light" ? "#ECF0F1" : "#141c25";
  document.querySelectorAll("[data-theme-btn]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.themeBtn === t));
  setBasemap();
  dataLayer?.setStyle(featureStyle);
  if (state.rows.length) {
    state.chartsDirty = $("#panel-analytics").hidden;
    if (!state.chartsDirty) renderCharts(state.rows);
  }
}
document.querySelectorAll("[data-theme-btn]").forEach((b) => b.addEventListener("click", () => setTheme(b.dataset.themeBtn)));

// ── Downloads ─────────────────────────────────────────────────
function download(name, text, type) {
  const url = URL.createObjectURL(new Blob([text], { type }));
  Object.assign(document.createElement("a"), { href: url, download: name }).click();
  setTimeout(() => URL.revokeObjectURL(url), 0);
}
const slug = () => (state.data?.location || "osm").toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "");
$("#dl-csv").addEventListener("click", () => download(`${slug()}_water.csv`, toCsv(state.rows), "text/csv"));
$("#dl-geojson").addEventListener("click", () =>
  download(`${slug()}_water.geojson`, JSON.stringify(state.data.features), "application/geo+json"));

// ── Query ─────────────────────────────────────────────────────
function setStatus(msg, isError = false) {
  const el = $("#status");
  el.textContent = msg;
  el.classList.toggle("error", isError);
}

$("#query").addEventListener("submit", async (e) => {
  e.preventDefault();
  const location = $("#location").value.trim();
  const types = [...document.querySelectorAll('input[name="types"]:checked')].map((i) => i.value);
  if (!location) return setStatus("Enter a place name.", true);
  if (!types.length) return setStatus("Pick at least one feature type.", true);

  state.controller?.abort();
  const controller = (state.controller = new AbortController());
  const btn = $("#load");
  btn.setAttribute("aria-busy", "true");
  btn.textContent = "Loading…";
  setStatus(`Querying OpenStreetMap for ${location}`);
  try {
    const data = await fetchWater(location, types, { signal: controller.signal });
    state.data = data;
    state.rows = toRows(data.features.features);
    renderMap(data);
    renderStats(state.rows, data.spatial_stats);
    state.chartsDirty = $("#panel-analytics").hidden;
    if (!state.chartsDirty) renderCharts(state.rows);
    renderTable();
    $("#dl-csv").disabled = $("#dl-geojson").disabled = !state.rows.length;
    setStatus(state.rows.length ? `${state.rows.length} features · ${data.location}` : "No water features found there.");
  } catch (err) {
    if (err.name === "AbortError") return;
    setStatus(err.message || "Something went wrong.", true);
  } finally {
    if (state.controller === controller) { btn.removeAttribute("aria-busy"); btn.textContent = "Load data"; }
  }
});

setTheme(root.dataset.theme === "light" ? "light" : "dark");
renderStats([], null);
$("#query").requestSubmit();
