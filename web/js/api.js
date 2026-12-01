import { config } from "./config.js";
import { FEATURE_TYPES } from "./stats.js";

const TYPE_LABELS = new Set(Object.values(FEATURE_TYPES).map((t) => t.label));

/** Throw unless the payload matches API.md; the UI only renders validated data. */
export function validate(data) {
  const fail = (msg) => { throw new Error(`Unexpected API response: ${msg}`); };
  if (!data || typeof data !== "object") fail("not an object");
  if (!Array.isArray(data.bbox) || data.bbox.length !== 4 || !data.bbox.every(Number.isFinite)) fail("bbox");
  const fc = data.features;
  if (fc?.type !== "FeatureCollection" || !Array.isArray(fc.features)) fail("features");
  for (const f of fc.features) {
    const p = f?.properties;
    if (!p || !TYPE_LABELS.has(p.feature_type)) fail(`feature_type ${p?.feature_type}`);
    if (!Number.isFinite(p.area_m2) || p.area_m2 < 0) fail("area_m2");
    if (!["Polygon", "MultiPolygon"].includes(f.geometry?.type)) fail("geometry");
  }
  return data;
}

export async function fetchWater(location, types, { signal } = {}) {
  let res;
  if (config.useMock) {
    res = await fetch(config.mockUrl, { signal });
  } else {
    const q = new URLSearchParams({ location, types: types.join(",") });
    res = await fetch(`${config.apiBase}/water?${q}`, { signal });
  }
  let body = null;
  try { body = await res.json(); } catch { /* non-JSON error page */ }
  if (!res.ok) throw new Error(body?.error || `Server error (${res.status})`);
  const data = validate(body);
  if (config.useMock) {
    // Mock ignores the query; keep only the selected types so the checkboxes still do something.
    const wanted = new Set(types.map((t) => FEATURE_TYPES[t].label));
    data.features.features = data.features.features.filter((f) => wanted.has(f.properties.feature_type));
  }
  return data;
}
