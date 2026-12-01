// Run: node --test web/js/*.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { sizeClass, summary, lorenz, toCsv, toRows, formatArea } from "./stats.js";
import { validate } from "./api.js";

test("size classes use hectare thresholds", () => {
  assert.equal(sizeClass(9_999), "Small (<1 ha)");
  assert.equal(sizeClass(10_000), "Medium (1–10 ha)");
  assert.equal(sizeClass(999_999), "Large (10–100 ha)");
  assert.equal(sizeClass(1e6), "Very large (>100 ha)");
});

test("summary + lorenz", () => {
  const rows = [{ area_m2: 1 }, { area_m2: 3 }];
  assert.deepEqual(summary(rows), { count: 2, total_m2: 4, mean_m2: 2, largest_m2: 3 });
  assert.deepEqual(lorenz(rows), { x: [0, 0.5, 1], y: [0, 0.25, 1] });
  assert.equal(summary([]).mean_m2, 0);
});

test("csv escapes commas and quotes", () => {
  const csv = toCsv([{ osm_id: "1", name: 'Lake "A", north', feature_type: "Reservoir", area_m2: 5, size_class: "x" }]);
  assert.equal(csv.split("\n")[1], '1,"Lake ""A"", north",Reservoir,5,x');
});

test("formatArea", () => {
  assert.equal(formatArea(2.5e6), "2.50 km²");
  assert.equal(formatArea(25_000), "2.50 ha");
});

test("mock response satisfies the API contract", () => {
  const data = validate(JSON.parse(readFileSync(new URL("../mock/water.json", import.meta.url))));
  assert.equal(toRows(data.features.features)[0].name, "Unnamed");
});

test("validate rejects bad payloads", () => {
  assert.throws(() => validate({ bbox: [0, 0, 0], features: { type: "FeatureCollection", features: [] } }), /bbox/);
  const bad = { bbox: [0, 0, 1, 1], features: { type: "FeatureCollection",
    features: [{ properties: { feature_type: "Lake", area_m2: 1 }, geometry: { type: "Polygon" } }] } };
  assert.throws(() => validate(bad), /feature_type/);
});
