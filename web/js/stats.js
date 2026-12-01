// Pure helpers, no DOM. Tested by stats.test.js.

export const FEATURE_TYPES = {
  // Colours live in css/style.css (--c1..--c3) so they follow the site theme.
  natural: { label: "Natural Water", cssVar: "--c1" },
  waterway: { label: "Waterway", cssVar: "--c2" },
  reservoir: { label: "Reservoir", cssVar: "--c3" },
};

// Thresholds in m². 1 ha = 10 000 m². (app.R uses 1e3/1e4/1e5, which is off by 10x vs its labels.)
export const SIZE_CLASSES = [
  { label: "Small (<1 ha)", max: 1e4 },
  { label: "Medium (1–10 ha)", max: 1e5 },
  { label: "Large (10–100 ha)", max: 1e6 },
  { label: "Very large (>100 ha)", max: Infinity },
];

export const sizeClass = (m2) => SIZE_CLASSES.find((c) => m2 < c.max).label;

export function formatArea(m2) {
  if (m2 >= 1e6) return `${(m2 / 1e6).toFixed(2)} km²`;
  if (m2 >= 1e4) return `${(m2 / 1e4).toFixed(2)} ha`;
  return `${Math.round(m2).toLocaleString()} m²`;
}

/** Flatten GeoJSON features into table rows. */
export const toRows = (features) =>
  features.map((f) => {
    const p = f.properties;
    return {
      osm_id: String(p.osm_id),
      name: p.name || "Unnamed",
      feature_type: p.feature_type,
      area_m2: p.area_m2,
      size_class: sizeClass(p.area_m2),
    };
  });

export function summary(rows) {
  const areas = rows.map((r) => r.area_m2);
  const total = areas.reduce((a, b) => a + b, 0);
  return {
    count: rows.length,
    total_m2: total,
    mean_m2: rows.length ? total / rows.length : 0,
    largest_m2: rows.length ? Math.max(...areas) : 0,
  };
}

export const countBy = (rows, key, order = []) => {
  const out = Object.fromEntries(order.map((k) => [k, 0]));
  for (const r of rows) out[r[key]] = (out[r[key]] || 0) + 1;
  return out;
};

/** Lorenz curve: x = cumulative share of features (smallest first), y = cumulative share of area. */
export function lorenz(rows) {
  const a = rows.map((r) => r.area_m2).sort((x, y) => x - y);
  const total = a.reduce((s, v) => s + v, 0) || 1;
  const x = [0], y = [0];
  let cum = 0;
  a.forEach((v, i) => { cum += v; x.push((i + 1) / a.length); y.push(cum / total); });
  return { x, y };
}

const csvCell = (v) => (/[",\n]/.test(String(v)) ? `"${String(v).replace(/"/g, '""')}"` : String(v));

export function toCsv(rows) {
  const cols = ["osm_id", "name", "feature_type", "area_m2", "size_class"];
  return [cols.join(","), ...rows.map((r) => cols.map((c) => csvCell(r[c])).join(","))].join("\n");
}
