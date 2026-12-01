# API contract (frontend ⇄ R plumber backend)

The frontend in `web/` reads only these endpoints. `web/mock/water.json` is a valid example response,
so the backend is "done" when it returns the same shape.

Base URL: `apiBase` in `web/js/config.js` (default `/api`, i.e. same origin behind nginx).

## `GET /water`

| Query param | Required | Example | Notes |
|---|---|---|---|
| `location` | yes | `Harare, Zimbabwe` | Free text, passed to `osmdata::getbb()`. Max 120 chars. |
| `types` | yes | `natural,waterway,reservoir` | Comma list, any subset of those three keys. |

### 200 response

```json
{
  "location": "Harare, Zimbabwe",
  "bbox": [30.87, -18.00, 31.21, -17.67],
  "generated_at": "2026-12-01T10:00:00Z",
  "features": {
    "type": "FeatureCollection",
    "features": [
      {
        "type": "Feature",
        "properties": {
          "osm_id": "123456",
          "name": "Lake Chivero",
          "feature_type": "Natural Water",
          "area_m2": 26300000
        },
        "geometry": { "type": "MultiPolygon", "coordinates": [] }
      }
    ]
  },
  "spatial_stats": { "morans_i": 0.12, "morans_p": 0.03, "mean_nn_m": 850.4 }
}
```

- `bbox`: `[minLon, minLat, maxLon, maxLat]`, WGS84.
- Geometry: WGS84 (EPSG:4326), `Polygon` or `MultiPolygon`. Waterways should already be buffered to polygons (like the Shiny app does) and simplified (`ms_simplify`) to keep the payload small.
- `name`: string or `null` (the frontend shows "Unnamed").
- `feature_type`: exactly one of `"Natural Water"`, `"Waterway"`, `"Reservoir"`.
- `area_m2`: computed in UTM 36S (EPSG:32736), as in `app.R`.
- `spatial_stats`: optional / `null`. Moran's I on log-area + mean nearest-neighbour distance (metres).
- Size classes, totals, top-10, Lorenz curve and CSV/GeoJSON export are computed **in the browser**, so you don't need to return them.

### Errors

Any non-2xx with body `{ "error": "human readable message" }`. Suggested codes:

- `400` bad/missing params
- `404` location could not be geocoded
- `429` rate limited (public demo)
- `502/504` Overpass failed / timed out

## `GET /health`

`200 {"status":"ok"}`. Used for LXC monitoring, not by the UI.

## Plumber sketch

```r
#* @get /water
#* @serializer unboxedJSON
function(location = "", types = "natural", res) {
  if (!nzchar(location) || nchar(location) > 120) { res$status <- 400; return(list(error = "Invalid location")) }
  # ... reuse the query/area code from app.R, then:
  list(
    location = location,
    bbox = as.numeric(sf::st_bbox(combined)),
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    features = jsonlite::fromJSON(geojsonsf::sf_geojson(combined[, c("osm_id","name","feature_type","area_m2")]), simplifyVector = FALSE),
    spatial_stats = NULL
  )
}
```

Same origin behind nginx means no CORS. If you serve the API on another origin during dev, add a CORS filter for that origin.
