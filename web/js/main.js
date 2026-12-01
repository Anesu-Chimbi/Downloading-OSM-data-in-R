/* global L, Plotly */
import { fetchWater } from "./api.js";
import { FEATURE_TYPES, SIZE_CLASSES, toRows, summary, countBy, lorenz, formatArea, toCsv } from "./stats.js";

const $ = (s) => document.querySelector(s);
const COLOR_BY_LABEL = Object.fromEntries(Object.values(FEATURE_TYPES).map((t) => [t.label, t.color]));

const state = { data: null, rows: [], sort: { key: "area_m2", dir: -1 }, controller: null };

// ── Map ───────────────────────────────────────────────────────
const map = L.map("map").setView([-17.83, 31.05], 11);
const basemaps = {
  dark: L.tileLayer("https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png", {
    attribution: "&copy; OpenStreetMap contributors &copy; CARTO", maxZoom: 19 }),
  satellite: L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}", {
    attribution: "Tiles &copy; Esri", maxZoom: 19 }),
  street: L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution: "&copy; OpenStreetMap contributors", maxZoom: 19 }),
};
let basemap = basemaps.dark.addTo(map);
L.control.scale().addTo(map);
let dataLayer = null;

$("#basemap").addEventListener("change", (e) => {
  map.removeLayer(basemap);
  basemap = basemaps[e.target.value].addTo(map);
});

function popup(p) {
  // OSM names are untrusted, so build with textContent, never innerHTML.
  const el = document.createElement("div");
  const b = document.createElement("b");
  b.textContent = p.name || "Unnamed";
  el.append(b, document.createElement("br"), `${p.feature_type} · ${formatArea(p.area_m2)}`);
  return el;
}

function renderMap(data) {
  if (dataLayer) map.removeLayer(dataLayer);
  dataLayer = L.geoJSON(data.features, {
    style: (f) => {
      const c = COLOR_BY_LABEL[f.properties.feature_type];
      return { color: c, fillColor: c, weight: 1, fillOpacity: 0.5 };
    },
    onEachFeature: (f, layer) => {
      layer.bindPopup(() => popup(f.properties));
      layer.on({
        mouseover: () => layer.setStyle({ weight: 3, color: "#ffffff", fillOpacity: 0.8 }),
        mouseout: () => dataLayer.resetStyle(layer),
      });
    },
  }).addTo(map);
  const [w, s, e, n] = data.bbox;
  map.fitBounds([[s, w], [n, e]]);
}

// ── Stats cards ───────────────────────────────────────────────
function renderStats(rows, spatial) {
  const s = summary(rows);
  const cards = [
    ["Features", s.count.toLocaleString()],
    ["Total area", formatArea(s.total_m2)],
    ["Largest", formatArea(s.largest_m2)],
    ["Mean size", formatArea(s.mean_m2)],
    ["Moran's I", spatial?.morans_i != null ? spatial.morans_i.toFixed(3) : "—"],
    ["Mean NN dist", spatial?.mean_nn_m != null ? `${Math.round(spatial.mean_nn_m)} m` : "—"],
  ];
  $("#stats").replaceChildren(...cards.map(([label, value]) => {
    const card = document.createElement("div");
    card.className = "stat-card";
    card.innerHTML = '<div class="stat-value"></div><div class="stat-label"></div>';
    card.children[0].textContent = value;
    card.children[1].textContent = label;
    return card;
  }));
}

// ── Charts ────────────────────────────────────────────────────
const LAYOUT = {
  paper_bgcolor: "rgba(0,0,0,0)", plot_bgcolor: "rgba(0,0,0,0)",
  font: { family: "Space Grotesk, sans-serif", color: "#94a3b8", size: 11 },
  margin: { l: 50, r: 10, t: 10, b: 50 },
  xaxis: { gridcolor: "#334155", zerolinecolor: "#334155" },
  yaxis: { gridcolor: "#334155", zerolinecolor: "#334155" },
  showlegend: false,
};
const PLOT_CFG = { displayModeBar: false, responsive: true };
const plot = (id, traces, layout = {}) =>
  Plotly.react(id, traces, { ...LAYOUT, ...layout, xaxis: { ...LAYOUT.xaxis, ...layout.xaxis }, yaxis: { ...LAYOUT.yaxis, ...layout.yaxis } }, PLOT_CFG);

function renderCharts(rows) {
  const ids = ["chart-hist", "chart-top", "chart-size", "chart-lorenz", "chart-type"];
  if (!rows.length) {
    ids.forEach((id) => { Plotly.purge(id); $(`#${id}`).innerHTML = '<p class="empty">No features found.</p>'; });
    return;
  }
  ids.forEach((id) => { $(`#${id}`).querySelector(".empty")?.remove(); });

  // Histogram of log10(area): bin by hand because plotly-basic has no histogram trace.
  const logs = rows.map((r) => Math.log10(Math.max(r.area_m2, 1)));
  const lo = Math.floor(Math.min(...logs)), hi = Math.ceil(Math.max(...logs)) || lo + 1;
  const step = 0.25, bins = Array.from({ length: Math.max(1, Math.round((hi - lo) / step)) }, (_, i) => lo + i * step);
  const counts = bins.map((b) => logs.filter((v) => v >= b && v < b + step).length);
  counts[counts.length - 1] += logs.filter((v) => v === hi).length;
  plot("chart-hist", [{ type: "bar", x: bins.map((b) => 10 ** (b + step / 2)), y: counts, marker: { color: "#38bdf8" },
    hovertemplate: "%{x:.3s} m²: %{y}<extra></extra>" }],
    { xaxis: { type: "log", title: "Area (m²)" }, yaxis: { title: "Count" }, bargap: 0.05 });

  const top = [...rows].sort((a, b) => b.area_m2 - a.area_m2).slice(0, 10).reverse();
  plot("chart-top", [{ type: "bar", orientation: "h", y: top.map((r, i) => `${r.name} (${top.length - i})`),
    x: top.map((r) => r.area_m2 / 1e4), marker: { color: top.map((r) => COLOR_BY_LABEL[r.feature_type]) },
    hovertemplate: "%{y}: %{x:.2f} ha<extra></extra>" }],
    { margin: { ...LAYOUT.margin, l: 140 }, xaxis: { title: "Area (ha)" } });

  const sizes = countBy(rows, "size_class", SIZE_CLASSES.map((c) => c.label));
  plot("chart-size", [{ type: "bar", x: Object.keys(sizes), y: Object.values(sizes),
    marker: { color: ["#bae6fd", "#38bdf8", "#0284c7", "#075985"] } }], { yaxis: { title: "Count" } });

  const lz = lorenz(rows);
  plot("chart-lorenz", [
    { type: "scatter", mode: "lines", x: [0, 1], y: [0, 1], line: { color: "#64748b", dash: "dash" }, hoverinfo: "skip" },
    { type: "scatter", mode: "lines", x: lz.x, y: lz.y, fill: "tozeroy", line: { color: "#818cf8" },
      hovertemplate: "%{x:.0%} of features → %{y:.0%} of area<extra></extra>" },
  ], { xaxis: { title: "Share of features (smallest first)", tickformat: ".0%" }, yaxis: { title: "Share of area", tickformat: ".0%" } });

  const types = countBy(rows, "feature_type");
  plot("chart-type", [{ type: "pie", hole: 0.5, labels: Object.keys(types), values: Object.values(types),
    marker: { colors: Object.keys(types).map((t) => COLOR_BY_LABEL[t]) } }],
    { showlegend: true, legend: { orientation: "h" }, margin: { l: 10, r: 10, t: 10, b: 10 } });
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
    for (const v of [r.name, r.feature_type, formatArea(r.area_m2), r.size_class, r.osm_id]) {
      const td = document.createElement("td");
      td.textContent = v;
      tr.append(td);
    }
    return tr;
  }));
  document.querySelectorAll("#table th").forEach((th) => {
    const k = th.querySelector("button").dataset.sort;
    if (k === key) th.setAttribute("aria-sort", dir > 0 ? "ascending" : "descending");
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

// ── Downloads ─────────────────────────────────────────────────
function download(name, text, type) {
  const url = URL.createObjectURL(new Blob([text], { type }));
  const a = Object.assign(document.createElement("a"), { href: url, download: name });
  a.click();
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
  if (!location) return setStatus("Enter a location.", true);
  if (!types.length) return setStatus("Pick at least one feature type.", true);

  state.controller?.abort();
  state.controller = new AbortController();
  $("#load").disabled = true;
  setStatus(`Querying OpenStreetMap for ${location}…`);
  try {
    const data = await fetchWater(location, types, { signal: state.controller.signal });
    state.data = data;
    state.rows = toRows(data.features.features);
    renderMap(data);
    renderStats(state.rows, data.spatial_stats);
    state.chartsDirty = $("#panel-analytics").hidden;
    if (!state.chartsDirty) renderCharts(state.rows);
    renderTable();
    $("#dl-csv").disabled = $("#dl-geojson").disabled = !state.rows.length;
    setStatus(state.rows.length ? `Loaded ${state.rows.length} features.` : "No water features found for that area.");
  } catch (err) {
    if (err.name === "AbortError") return;
    setStatus(err.message || "Something went wrong.", true);
  } finally {
    $("#load").disabled = false;
  }
});

renderStats([], null);
$("#query").requestSubmit();
