#!/usr/bin/env Rscript

suppressPackageStartupMessages(library(sf))

repo <- normalizePath(".", winslash = "/")
script <- file.path(repo, "scripts", "assess_hydrography.R")
stopifnot(file.exists(script))

work <- tempfile("hydro-assessment-smoke-")
dir.create(work)

# Synthetic Harare-area catchment in UTM 36S; the two networks are parallel
# and 10 m apart, so the 5 m and 25 m thresholds have known outcomes.
crs <- 32736
ring <- rbind(
  c(800000, 8029000), c(801000, 8029000), c(801000, 8030000),
  c(800000, 8030000), c(800000, 8029000)
)
aoi <- st_sf(
  name = "synthetic test AOI",
  geometry = st_sfc(st_polygon(list(ring)), crs = crs)
)
line <- function(y) st_linestring(rbind(c(800100, y), c(800900, y)))
osm <- st_sf(
  feature = "test river",
  geometry = st_sfc(line(8029500), crs = crs)
)
reference <- st_sf(
  feature = "reference river",
  geometry = st_sfc(line(8029510), crs = crs)
)

osm_path <- file.path(work, "osm.gpkg")
reference_path <- file.path(work, "reference.gpkg")
aoi_path <- file.path(work, "aoi.geojson")
output_path <- file.path(work, "result")
st_write(osm, osm_path, layer = "waterways", quiet = TRUE)
st_write(reference, reference_path, layer = "hydrography", quiet = TRUE)
st_write(st_transform(aoi, 4326), aoi_path, driver = "GeoJSON", quiet = TRUE)

arguments <- c(
  "--vanilla", script,
  "--osm", osm_path, "--osm-layer", "waterways",
  "--reference", reference_path, "--reference-layer", "hydrography",
  "--aoi", aoi_path, "--output", output_path,
  "--tolerances-m", "5,25",
  "--osm-snapshot", "2026-01-01",
  "--osm-filter", "waterway=river",
  "--reference-label", "Synthetic independent reference",
  "--reference-date", "2026-01-01",
  "--reference-scale", "synthetic 1:1",
  "--sample-interval-m", "100"
)
status <- system2(Sys.which("Rscript"), args = shQuote(arguments))
if (!identical(status, 0L)) stop("Assessment CLI exited with status ", status)

metrics <- read.csv(file.path(output_path, "assessment_metrics.csv"))
stopifnot(nrow(metrics) == 2L)
stopifnot(isTRUE(all.equal(as.numeric(metrics$tolerance_m), c(5, 25))))
stopifnot(metrics$length_f1_pct[[1]] == 0)
stopifnot(metrics$length_f1_pct[[2]] > 99)
stopifnot(abs(metrics$osm_median_offset_m[[1]] - 10) < 1)
stopifnot(abs(metrics$reference_median_offset_m[[1]] - 10) < 1)
stopifnot(file.exists(file.path(output_path, "assessment_report.html")))
stopifnot(file.exists(file.path(output_path, "run_manifest.csv")))

wide_tolerance <- st_layers(file.path(output_path, "matched-unmatched-25m.gpkg"))$name
stopifnot(all(c("osm_matched", "reference_matched") %in% wide_tolerance))

cat("Hydrography assessment smoke check passed.\n")
unlink(work, recursive = TRUE)
