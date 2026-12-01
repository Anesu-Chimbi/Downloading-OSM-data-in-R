#!/usr/bin/env Rscript

# Compare an OSM waterway line layer with an independent reference network.
# This is a research workflow; the public Shiny app does not accept reference uploads.

suppressPackageStartupMessages({
  library(sf)
  library(units)
  library(htmltools)
})

`%||%` <- function(x, y) if (is.null(x) || !nzchar(x)) y else x

usage <- paste(
  "Usage:",
  "Rscript --vanilla scripts/assess_hydrography.R \\",
  "  --osm osm_waterways.gpkg --reference reference_hydrography.gpkg \\",
  "  --aoi catchment.geojson --output results/run-001 \\",
  "  --tolerances-m 25,50,100 \\",
  "  --osm-snapshot 2026-12-01 --osm-filter 'waterway=river,stream' \\",
  "  --reference-label 'Agency hydrography' --reference-date 2025-06-30 \\",
  "  --reference-scale '1:25,000' --sample-interval-m 100",
  sep = "\n"
)

parse_options <- function(args) {
  if (!length(args) || length(args) %% 2L != 0L) stop(usage, call. = FALSE)
  result <- list()
  valid <- c(
    "--osm", "--osm-layer", "--reference", "--reference-layer", "--aoi",
    "--aoi-layer", "--output", "--tolerances-m", "--osm-snapshot",
    "--osm-filter", "--reference-label", "--reference-date", "--reference-scale",
    "--sample-interval-m"
  )
  for (i in seq.int(1L, length(args), by = 2L)) {
    key <- args[[i]]
    value <- args[[i + 1L]]
    if (!key %in% valid) stop("Unknown option: ", key, "\n", usage, call. = FALSE)
    if (key %in% names(result)) stop("Option repeated: ", key, call. = FALSE)
    result[[key]] <- value
  }
  required <- c("--osm", "--reference", "--aoi", "--output", "--tolerances-m",
    "--osm-snapshot", "--osm-filter", "--reference-label", "--reference-date")
  missing <- setdiff(required, names(result))
  if (length(missing)) stop("Missing required options: ", paste(missing, collapse = ", "), "\n", usage, call. = FALSE)
  result
}

read_vector <- function(path, layer = NULL, label) {
  if (!file.exists(path)) stop(label, " file not found: ", path, call. = FALSE)
  read_args <- list(dsn = path, quiet = TRUE)
  if (!is.null(layer) && nzchar(layer)) read_args$layer <- layer
  x <- do.call(sf::st_read, read_args)
  if (!nrow(x)) stop(label, " layer is empty.", call. = FALSE)
  if (is.na(sf::st_crs(x))) stop(label, " layer must have a declared CRS.", call. = FALSE)
  x
}

assert_line_layer <- function(x, label) {
  types <- as.character(sf::st_geometry_type(x, by_geometry = TRUE))
  bad <- !types %in% c("LINESTRING", "MULTILINESTRING")
  if (any(bad)) {
    stop(label, " must contain only LINESTRING or MULTILINESTRING geometry; found: ",
      paste(unique(types[bad]), collapse = ", "), call. = FALSE)
  }
  x
}

assert_polygon_aoi <- function(x) {
  types <- as.character(sf::st_geometry_type(x, by_geometry = TRUE))
  bad <- !types %in% c("POLYGON", "MULTIPOLYGON")
  if (any(bad)) stop("AOI must contain POLYGON or MULTIPOLYGON geometry.", call. = FALSE)
  x
}

local_metric_crs <- function(aoi) {
  bounds <- sf::st_bbox(sf::st_transform(aoi, 4326))
  lon <- mean(c(bounds[["xmin"]], bounds[["xmax"]]))
  lat <- mean(c(bounds[["ymin"]], bounds[["ymax"]]))
  sprintf(
    "+proj=aeqd +lat_0=%.8f +lon_0=%.8f +datum=WGS84 +units=m +no_defs +type=crs",
    lat, lon
  )
}

union_lines <- function(x, aoi_metric, label) {
  x_metric <- sf::st_transform(x, sf::st_crs(aoi_metric))
  clipped <- suppressWarnings(sf::st_intersection(sf::st_geometry(x_metric), aoi_metric))
  if (!length(clipped) || all(sf::st_is_empty(clipped))) {
    return(sf::st_sfc(crs = sf::st_crs(aoi_metric)))
  }
  clipped <- sf::st_make_valid(clipped)
  clipped <- suppressWarnings(sf::st_cast(clipped, "MULTILINESTRING", warn = FALSE))
  clipped <- clipped[!sf::st_is_empty(clipped)]
  if (!length(clipped)) return(sf::st_sfc(crs = sf::st_crs(aoi_metric)))
  if (length(clipped) > 1L) {
    message(label, ": clipped ", length(clipped), " line geometries to the AOI.")
  }
  sf::st_union(clipped)
}

length_m <- function(x) {
  if (!length(x) || all(sf::st_is_empty(x))) return(0)
  sum(as.numeric(units::set_units(sf::st_length(x), "m")), na.rm = TRUE)
}

empty_sfc <- function(crs) sf::st_sfc(crs = crs)

line_match <- function(osm, reference, tolerance_m) {
  crs <- sf::st_crs(osm)
  osm_total <- length_m(osm)
  reference_total <- length_m(reference)

  osm_matched <- empty_sfc(crs)
  reference_matched <- empty_sfc(crs)
  osm_unmatched <- osm
  reference_unmatched <- reference

  if (osm_total > 0 && reference_total > 0) {
    reference_buffer <- sf::st_buffer(reference, dist = tolerance_m)
    osm_buffer <- sf::st_buffer(osm, dist = tolerance_m)
    osm_matched <- suppressWarnings(sf::st_intersection(osm, reference_buffer))
    reference_matched <- suppressWarnings(sf::st_intersection(reference, osm_buffer))
    osm_unmatched <- suppressWarnings(sf::st_difference(osm, reference_buffer))
    reference_unmatched <- suppressWarnings(sf::st_difference(reference, osm_buffer))
  }

  matched_osm_m <- length_m(osm_matched)
  matched_reference_m <- length_m(reference_matched)
  precision <- if (osm_total > 0) matched_osm_m / osm_total else NA_real_
  recall <- if (reference_total > 0) matched_reference_m / reference_total else NA_real_
  f1 <- if (is.finite(precision) && is.finite(recall) && precision + recall > 0) {
    2 * precision * recall / (precision + recall)
  } else if (is.finite(precision) && is.finite(recall)) {
    0
  } else {
    NA_real_
  }

  list(
    metrics = data.frame(
      tolerance_m = tolerance_m,
      osm_length_km = osm_total / 1000,
      reference_length_km = reference_total / 1000,
      osm_to_reference_length_ratio_pct = if (reference_total > 0) 100 * osm_total / reference_total else NA_real_,
      matched_osm_length_km = matched_osm_m / 1000,
      matched_reference_length_km = matched_reference_m / 1000,
      length_precision_pct = 100 * precision,
      length_recall_pct = 100 * recall,
      length_f1_pct = 100 * f1
    ),
    osm_matched = osm_matched,
    reference_matched = reference_matched,
    osm_unmatched = osm_unmatched,
    reference_unmatched = reference_unmatched
  )
}

sampled_offsets <- function(source, target, interval_m, max_points = 50000L) {
  source_length <- length_m(source)
  if (source_length <= 0 || length_m(target) <= 0) {
    return(c(sample_count = 0, median_offset_m = NA_real_, p95_offset_m = NA_real_))
  }
  density <- min(1 / interval_m, max_points / source_length)
    source_lines <- suppressWarnings(sf::st_cast(source, "LINESTRING", warn = FALSE))
  source_lines <- source_lines[!sf::st_is_empty(source_lines)]
  if (!length(source_lines)) {
    return(c(sample_count = 0, median_offset_m = NA_real_, p95_offset_m = NA_real_))
  }
  points <- suppressWarnings(sf::st_line_sample(source_lines, density = density, type = "regular"))
  points <- suppressWarnings(sf::st_cast(points, "POINT", warn = FALSE))
  points <- points[!sf::st_is_empty(points)]
  if (!length(points)) {
    return(c(sample_count = 0, median_offset_m = NA_real_, p95_offset_m = NA_real_))
  }
  distance_matrix <- sf::st_distance(points, target)
  offsets <- as.numeric(units::set_units(distance_matrix[, 1], "m"))
  c(
    sample_count = length(offsets),
    median_offset_m = stats::median(offsets, na.rm = TRUE),
    p95_offset_m = unname(stats::quantile(offsets, 0.95, na.rm = TRUE, names = FALSE))
  )
}

write_gpkg_layer <- function(geometry, path, layer) {
  if (!length(geometry)) return(invisible(FALSE))
  geometry <- geometry[!sf::st_is_empty(geometry)]
  if (!length(geometry)) return(invisible(FALSE))
  output <- sf::st_sf(geometry = geometry)
  sf::st_write(output, dsn = path, layer = layer, quiet = TRUE,
    append = file.exists(path), delete_layer = FALSE)
  invisible(TRUE)
}

source_hashes <- function(path) {
  candidates <- path
  if (tolower(tools::file_ext(path)) == "shp") {
    stem <- tools::file_path_sans_ext(path)
    sidecars <- paste0(stem, c(".shp", ".shx", ".dbf", ".prj", ".cpg"))
    candidates <- sidecars[file.exists(sidecars)]
  }
  hashes <- tools::md5sum(candidates)
  paste(paste(basename(names(hashes)), unname(hashes), sep = "="), collapse = "; ")
}

write_report <- function(path, metrics, metadata) {
  rows <- lapply(seq_len(nrow(metrics)), function(i) {
    row <- metrics[i, ]
    tags$tr(
      tags$td(paste0(row$tolerance_m, " m")),
      tags$td(sprintf("%.2f", row$osm_to_reference_length_ratio_pct)),
      tags$td(sprintf("%.2f", row$length_precision_pct)),
      tags$td(sprintf("%.2f", row$length_recall_pct)),
      tags$td(sprintf("%.2f", row$length_f1_pct))
    )
  })
  offsets <- metrics[1, , drop = FALSE]
  page <- tags$html(
    tags$head(
      tags$meta(charset = "utf-8"),
      tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
      tags$title("OSM hydrography reference assessment"),
      tags$style(HTML("body{font:15px/1.6 Arial,sans-serif;color:#173033;max-width:1000px;margin:36px auto;padding:0 22px}h1,h2{color:#0d4e4b}table{border-collapse:collapse;width:100%;display:block;overflow-x:auto}th,td{text-align:left;padding:10px;border-bottom:1px solid #d8e3e2}th{font-size:12px;text-transform:uppercase;color:#45615e}.note{padding:16px;background:#edf7f4;border-left:4px solid #198578}.meta{color:#536966;font-size:13px}"))
    ),
    tags$body(
      tags$main(
        tags$p(class = "meta", "OPENSTREETMAP HYDROGRAPHY · REFERENCE ASSESSMENT"),
        tags$h1("Waterway network comparison"),
        tags$p("Study area: ", metadata$aoi_label),
        tags$p("OSM snapshot: ", metadata$osm_snapshot, " · Reference: ", metadata$reference_label,
          " (", metadata$reference_date, ")"),
        tags$p("OSM filter: ", metadata$osm_filter, " · Reference scale/resolution: ", metadata$reference_scale),
        tags$p("Matching CRS: ", metadata$metric_crs),
        tags$h2("Tolerance sensitivity"),
        tags$table(
          tags$thead(tags$tr(
            tags$th("Match tolerance"), tags$th("OSM/reference length ratio %"),
            tags$th("Length precision %"), tags$th("Length recall %"), tags$th("Length F1 %")
          )),
          tags$tbody(rows)
        ),
        tags$h2("Sampled network proximity"),
        tags$p("Regular samples every approximately ", metadata$sample_interval_m,
          " m, capped at 50,000 points per network. Distances are to the nearest reference/OSM geometry in the local projected CRS."),
        tags$table(
          tags$thead(tags$tr(tags$th("Direction"), tags$th("Samples"), tags$th("Median offset (m)"), tags$th("95th percentile (m)"))),
          tags$tbody(
            tags$tr(tags$td("OSM to reference"), tags$td(offsets$osm_sample_count), tags$td(sprintf("%.2f", offsets$osm_median_offset_m)), tags$td(sprintf("%.2f", offsets$osm_p95_offset_m))),
            tags$tr(tags$td("Reference to OSM"), tags$td(offsets$reference_sample_count), tags$td(sprintf("%.2f", offsets$reference_median_offset_m)), tags$td(sprintf("%.2f", offsets$reference_p95_offset_m)))
          )
        ),
        tags$section(class = "note",
          tags$h2("Interpretation limits"),
          tags$p("The OSM/reference total-length ratio is descriptive and may exceed 100%; it is not an accuracy score."),
          tags$p("Length precision, recall, and F1 are geometric overlap measures under the stated buffer tolerance. They are sensitive to reference scale, capture date, class harmonization, and network generalization."),
          tags$p("Sampled offsets summarize nearest-line distances across the full networks, including unmatched portions; they are descriptive proximity summaries, not matched-only positional-accuracy estimates."),
          tags$p("A mismatch is a verification candidate, not proof that a waterway is absent or incorrectly mapped on the ground."),
          tags$p("This report evaluates line geometry only. It does not assess water-body polygons, water availability, flow, quality, or flood risk.")
        ),
        tags$h2("Data provenance"),
        tags$p("OSM source: ", metadata$osm_file, " · MD5 ", metadata$osm_md5),
        tags$p("Reference source: ", metadata$reference_file, " · MD5 ", metadata$reference_md5),
        tags$p("AOI source: ", metadata$aoi_file, " · MD5 ", metadata$aoi_md5),
        tags$p("Run generated: ", metadata$generated_at),
        tags$p(tags$a(href = "https://www.openstreetmap.org/copyright", "© OpenStreetMap contributors"))
      )
    )
  )
  writeLines(htmltools::renderTags(page)$html, path, useBytes = TRUE)
}

options <- parse_options(commandArgs(trailingOnly = TRUE))
required_files <- c(options[["--osm"]], options[["--reference"]], options[["--aoi"]])
if (any(!file.exists(required_files))) {
  missing <- required_files[!file.exists(required_files)]
  stop("Input file(s) not found: ", paste(missing, collapse = ", "), call. = FALSE)
}

output_dir <- options[["--output"]]
if (file.exists(output_dir)) {
  if (!dir.exists(output_dir) || length(list.files(output_dir, all.files = TRUE, no.. = TRUE))) {
    stop("Output path must be a new or empty directory: ", output_dir, call. = FALSE)
  }
} else {
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
}

tolerances <- suppressWarnings(as.numeric(strsplit(options[["--tolerances-m"]], ",", fixed = TRUE)[[1]]))
if (!length(tolerances) || any(!is.finite(tolerances)) || any(tolerances <= 0)) {
  stop("--tolerances-m must be comma-separated positive distances in metres.", call. = FALSE)
}
tolerances <- sort(unique(tolerances))

osm <- assert_line_layer(read_vector(options[["--osm"]], options[["--osm-layer"]], "OSM"), "OSM")
reference <- assert_line_layer(read_vector(options[["--reference"]], options[["--reference-layer"]], "Reference"), "Reference")
aoi <- assert_polygon_aoi(read_vector(options[["--aoi"]], options[["--aoi-layer"]], "AOI"))
metric_crs <- local_metric_crs(aoi)
aoi_metric <- sf::st_union(sf::st_transform(sf::st_geometry(sf::st_make_valid(aoi)), metric_crs))
osm_union <- union_lines(osm, aoi_metric, "OSM")
reference_union <- union_lines(reference, aoi_metric, "Reference")
if (length_m(reference_union) <= 0) stop("The reference network has no line length inside this AOI.", call. = FALSE)

sample_interval_m <- as.numeric(options[["--sample-interval-m"]] %||% "100")
if (length(sample_interval_m) != 1L || !is.finite(sample_interval_m) || sample_interval_m <= 0) {
  stop("--sample-interval-m must be one positive distance in metres.", call. = FALSE)
}
osm_offsets <- sampled_offsets(osm_union, reference_union, sample_interval_m)
reference_offsets <- sampled_offsets(reference_union, osm_union, sample_interval_m)
results <- lapply(tolerances, function(tolerance) line_match(osm_union, reference_union, tolerance))
metrics <- do.call(rbind, lapply(results, `[[`, "metrics"))
metrics$sample_interval_m <- sample_interval_m
metrics$osm_sample_count <- osm_offsets[["sample_count"]]
metrics$osm_median_offset_m <- osm_offsets[["median_offset_m"]]
metrics$osm_p95_offset_m <- osm_offsets[["p95_offset_m"]]
metrics$reference_sample_count <- reference_offsets[["sample_count"]]
metrics$reference_median_offset_m <- reference_offsets[["median_offset_m"]]
metrics$reference_p95_offset_m <- reference_offsets[["p95_offset_m"]]
metrics_path <- file.path(output_dir, "assessment_metrics.csv")
utils::write.csv(metrics, metrics_path, row.names = FALSE, na = "")

for (i in seq_along(tolerances)) {
  gpkg <- file.path(output_dir, sprintf("matched-unmatched-%gm.gpkg", tolerances[[i]]))
  result <- results[[i]]
  write_gpkg_layer(result$osm_matched, gpkg, "osm_matched")
  write_gpkg_layer(result$reference_matched, gpkg, "reference_matched")
  write_gpkg_layer(result$osm_unmatched, gpkg, "osm_unmatched")
  write_gpkg_layer(result$reference_unmatched, gpkg, "reference_unmatched")
}

aoi_wgs84 <- sf::st_transform(aoi, 4326)
osm_path <- options[["--osm"]]
reference_path <- options[["--reference"]]
aoi_path <- options[["--aoi"]]
metadata <- list(
  aoi_label = basename(aoi_path),
  osm_snapshot = options[["--osm-snapshot"]] %||% "Not supplied",
  osm_filter = options[["--osm-filter"]],
  reference_label = options[["--reference-label"]] %||% basename(reference_path),
  reference_date = options[["--reference-date"]] %||% "Not supplied",
  reference_scale = options[["--reference-scale"]] %||% "Not supplied",
  metric_crs = metric_crs,
  osm_file = basename(osm_path), osm_md5 = source_hashes(osm_path),
  osm_layer = options[["--osm-layer"]] %||% "First layer returned by GDAL",
  reference_file = basename(reference_path), reference_md5 = source_hashes(reference_path),
  reference_layer = options[["--reference-layer"]] %||% "First layer returned by GDAL",
  aoi_file = basename(aoi_path), aoi_md5 = source_hashes(aoi_path),
  aoi_layer = options[["--aoi-layer"]] %||% "First layer returned by GDAL",
  aoi_bbox_wgs84 = paste(sprintf("%.6f", sf::st_bbox(aoi_wgs84)), collapse = ", "),
  spatial_libraries = paste(names(sf::sf_extSoftVersion()), sf::sf_extSoftVersion(), sep = "=", collapse = "; "),
  sample_interval_m = sample_interval_m,
  generated_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S UTC", tz = "UTC")
)
write_report(file.path(output_dir, "assessment_report.html"), metrics, metadata)
manifest <- data.frame(
  key = names(metadata),
  value = vapply(metadata, function(x) paste(x, collapse = ";"), character(1)),
  stringsAsFactors = FALSE
)
manifest <- rbind(manifest, data.frame(
  key = c("tolerances_m", "r_version", "sf_version", "units_version"),
  value = c(
    paste(tolerances, collapse = ","),
    as.character(getRversion()),
    as.character(utils::packageVersion("sf")),
    as.character(utils::packageVersion("units"))
  ),
  stringsAsFactors = FALSE
))
utils::write.csv(manifest, file.path(output_dir, "run_manifest.csv"), row.names = FALSE)

message("Assessment complete. Outputs written to: ", normalizePath(output_dir))
