# ============================================================
# OSM Water Features Explorer — Modernized Shiny App v2.0
# Author: Anesu Chimbi
# Updated: 2025 — Modern UI, enhanced analysis, new features
# ============================================================

library(shiny)
library(bslib)
library(osmdata)
library(rmapshaper)
library(sf)
library(leaflet)
library(leaflet.extras)
library(htmlwidgets)
library(dplyr)
library(ggplot2)
library(plotly)
library(DT)
library(units)

# ── Colour palette ──────────────────────────────────────────
ACCENT        <- "#0ea5e9"
OSM_ATTRIBUTION <- "© OpenStreetMap contributors"
osm_query_cache <- new.env(parent = emptyenv())
osm_last_query_time <- as.POSIXct(0, origin = "1970-01-01", tz = "UTC")

# ── Helper: human-readable area ─────────────────────────────
fmt_area <- function(x_m2) {
  x <- as.numeric(x_m2)
  dplyr::case_when(
    x >= 1e6  ~ paste0(round(x / 1e6, 3), " km²"),
    x >= 1e4  ~ paste0(round(x / 1e4, 2), " ha"),
    TRUE       ~ paste0(round(x, 1), " m²")
  )
}

fmt_distance <- function(x_m) {
  x <- as.numeric(x_m)
  ifelse(x >= 1000, paste0(round(x / 1000, 2), " km"), paste0(round(x, 0), " m"))
}

# Use a metric CRS near the searched area so area measurements work globally.
metric_crs_for_bbox <- function(bbox) {
  lon <- mean(as.numeric(bbox["x", ]))
  lat <- mean(as.numeric(bbox["y", ]))

  if (!is.finite(lon) || !is.finite(lat)) return(6933)
  if (lat > 84) return(6931)  # north polar equal-area CRS
  if (lat < -80) return(6932) # south polar equal-area CRS

  zone <- min(60L, max(1L, floor((lon + 180) / 6) + 1L))
  if (lat >= 0) 32600L + zone else 32700L + zone
}

build_query_report <- function(data, meta) {
  has_data <- !is.null(data) && nrow(data) > 0
  feature_count <- if (has_data) nrow(data) else 0L
  total_area <- if (has_data) sum(data$area_m2, na.rm = TRUE) else 0
  mean_area <- if (has_data) mean(data$area_m2, na.rm = TRUE) else NA_real_
  median_distance <- if (has_data && any(is.finite(data$nearest_neighbor_m))) {
    median(data$nearest_neighbor_m[is.finite(data$nearest_neighbor_m)], na.rm = TRUE)
  } else NA_real_

  type_summary <- if (has_data) {
    counts <- sort(table(data$feature_type), decreasing = TRUE)
    lapply(names(counts), function(type) tags$tr(tags$td(type), tags$td(as.integer(counts[[type]]))))
  } else {
    list(tags$tr(tags$td(colspan = 2, "No matching mapped water features were returned.")))
  }

  top_features <- if (has_data) {
    ordered <- data[order(data$area_m2, decreasing = TRUE, na.last = TRUE), , drop = FALSE]
    ordered <- head(ordered, 10)
    lapply(seq_len(nrow(ordered)), function(i) {
      row <- ordered[i, ]
      tags$tr(
        tags$td(as.character(row$name)),
        tags$td(as.character(row$feature_type)),
        tags$td(as.character(row$area_fmt)),
        tags$td(if (is.finite(row$centroid_latitude)) sprintf("%.5f, %.5f", row$centroid_latitude, row$centroid_longitude) else "—")
      )
    })
  } else {
    list(tags$tr(tags$td(colspan = 4, "There are no features to list for this search.")))
  }

  buffer_note <- if ("waterway" %in% meta$feature_types) {
    paste0("Mapped waterway lines were buffered by ", meta$buffer_m,
      " m. Their area represents a display corridor, not water surface area.")
  } else {
    "No waterway line buffer was applied to this selection."
  }
  built_at <- format(Sys.time(), "%Y-%m-%d %H:%M:%S UTC", tz = "UTC")
  retrieved_at <- format(meta$retrieved_at, "%Y-%m-%d %H:%M:%S UTC", tz = "UTC")
  query_types <- if (length(meta$feature_types)) paste(meta$feature_types, collapse = ", ") else "None selected"
  cache_label <- if (isTRUE(meta$cache_hit)) "Cached OSM result" else "Fresh OSM query"
  status <- if (feature_count) "Features returned" else "No matching features"

  page <- tags$html(
    tags$head(
      tags$meta(charset = "utf-8"),
      tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
      tags$title(paste("OSM Water Explorer report —", meta$location)),
      tags$style(HTML("body{margin:0;background:#081416;color:#e8f1ec;font:15px Arial,sans-serif;line-height:1.6}.wrap{max-width:1000px;margin:36px auto;padding:0 22px}.eyebrow{color:#71e2ca;text-transform:uppercase;letter-spacing:2px;font-size:12px}.card{background:#0e2023;border:1px solid #254143;border-radius:12px;padding:20px;margin:14px 0}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px}.metric{font-size:24px;font-weight:700;color:#71e2ca}.label,small{color:#9cb0aa}table{width:100%;border-collapse:collapse;text-align:left}th,td{padding:10px;border-bottom:1px solid #254143}th{color:#9cb0aa;font-size:12px;text-transform:uppercase}a{color:#71e2ca}footer{color:#9cb0aa;font-size:12px;margin:24px 0}@media(max-width:600px){.wrap{padding:0 14px;margin:20px auto}.card{padding:14px;overflow-x:auto}h1{font-size:25px}}"))
    ),
    tags$body(
      tags$main(class = "wrap",
        tags$div(class = "eyebrow", "OpenStreetMap · Water features report"),
        tags$h1(paste("Water features near", meta$location)),
        tags$p("A reproducible summary of mapped water features returned for this search area."),
        tags$section(class = "card grid",
          tags$div(tags$div(class = "metric", feature_count), tags$div(class = "label", "Returned geometries")),
          tags$div(tags$div(class = "metric", fmt_area(total_area)), tags$div(class = "label", "Combined mapped area / corridor")),
          tags$div(tags$div(class = "metric", if (is.finite(mean_area)) fmt_area(mean_area) else "—"), tags$div(class = "label", "Average geometry area")),
          tags$div(tags$div(class = "metric", if (is.finite(median_distance)) fmt_distance(median_distance) else "—"), tags$div(class = "label", "Median nearest centroid"))
        ),
        tags$section(class = "card",
          tags$h2("Search details"),
          tags$p(tags$strong("Search place: "), meta$location),
          tags$p(tags$strong("Result: "), status, " · ", cache_label),
          tags$p(tags$strong("Retrieved: "), retrieved_at),
          tags$p(tags$strong("Report generated: "), built_at),
          tags$p(tags$strong("Selected layers: "), query_types),
          tags$p(tags$strong("Area projection: "), meta$crs_label),
          tags$p(tags$strong("Search bounds (W, S, E, N): "), paste(sprintf("%.5f", meta$bbox), collapse = ", "))
        ),
        tags$section(class = "card",
          tags$h2("Returned geometry by layer"),
          tags$table(tags$thead(tags$tr(tags$th("Layer"), tags$th("Count"))), tags$tbody(type_summary))
        ),
        tags$section(class = "card",
          tags$h2("Largest returned features"),
          tags$table(tags$thead(tags$tr(tags$th("Name"), tags$th("Layer"), tags$th("Area / corridor"), tags$th("Centroid lat, lon"))), tags$tbody(top_features))
        ),
        tags$section(class = "card",
          tags$h2("How to interpret this report"),
          tags$p(buffer_note),
          tags$p("OpenStreetMap is community-maintained. Missing features may not have been mapped; this result is not a complete inventory and does not establish the absence of water."),
          tags$p("Area is calculated from mapped geometry in a location-aware metric projection. The combined area is a sum; overlapping geometries may be counted more than once."),
          tags$p("Nearest-feature distance is straight-line distance between geometry centroids, not proof of a connected watercourse. This report does not estimate water volume, flow, quality, or availability."),
          tags$p(tags$a(href = "https://www.openstreetmap.org/copyright", "© OpenStreetMap contributors · Open Database License"))
        ),
        tags$footer("Generated by OSM Water Features Explorer.")
      )
    )
  )
  htmltools::renderTags(page)$html
}

distance_crs_for_bbox <- function(bbox) {
  lon <- mean(as.numeric(bbox["x", ]))
  lat <- mean(as.numeric(bbox["y", ]))
  sprintf(
    "+proj=aeqd +lat_0=%.8f +lon_0=%.8f +datum=WGS84 +units=m +no_defs +type=crs",
    lat, lon
  )
}

normalize_osm_layers <- function(layers, feature_type, geometry_type) {
  layers <- Filter(function(x) !is.null(x) && nrow(x) > 0, layers)
  if (!length(layers)) return(NULL)

  normalized <- lapply(layers, function(layer) {
    layer <- sf::st_as_sf(layer)
    layer <- sf::st_cast(layer, geometry_type, warn = FALSE)
    if (!"osm_id" %in% names(layer)) layer$osm_id <- NA_character_
    if (!"name" %in% names(layer)) layer$name <- NA_character_
    layer <- layer[, c("osm_id", "name"), drop = FALSE]
    layer$feature_type <- feature_type
    layer
  })
  do.call(rbind, normalized)
}

# ── UI ───────────────────────────────────────────────────────
ui <- page_sidebar(
  title = NULL,
  theme = bs_theme(
    version    = 5,
    bg         = "#0f172a",
    fg         = "#e2e8f0",
    primary    = ACCENT,
    secondary  = "#334155",
    success    = "#22c55e",
    info       = "#38bdf8",
    warning    = "#f59e0b",
    danger     = "#ef4444",
    base_font  = font_google("Inter"),
    heading_font = font_google("Space Grotesk"),
    font_scale = 1.0
  ),

  # ── Custom CSS ──────────────────────────────────────────────
  tags$head(tags$style(HTML("
    body { background: #0f172a; }

    .app-header {
      background: linear-gradient(135deg, #0f172a 0%, #1e3a5f 100%);
      border-bottom: 1px solid #1e40af40;
      padding: 1rem 1.5rem;
      display: flex; align-items: center; gap: 1rem;
    }
    .app-header .logo-icon {
      font-size: 2rem; filter: drop-shadow(0 0 8px #38bdf8aa);
    }
    .app-header h1 {
      margin: 0; font-size: 1.5rem; font-weight: 700;
      background: linear-gradient(90deg, #67e8f9, #a5b4fc);
      -webkit-background-clip: text; -webkit-text-fill-color: transparent;
    }
    .app-header p {
      margin: .3rem 0 0; font-size: .9rem; color: #b6c6d8;
    }

    .source-note {
      display: flex; flex-wrap: wrap; align-items: center; gap: .45rem;
      padding: .7rem 1rem; margin: .75rem 0; border-radius: 10px;
      background: #102b37; border: 1px solid #164e63; color: #d2e5eb;
      font-size: .84rem; line-height: 1.5;
    }
    .source-note a { color: #67e8f9; text-decoration: underline; }
    .query-summary { color: #b6c6d8; font-size: .84rem; margin: .25rem 0 .8rem; }
    .report-card {
      display: flex; align-items: center; justify-content: space-between; gap: 1rem;
      padding: 1rem 1.1rem; margin: .5rem 0 1rem; border-radius: 12px;
      background: linear-gradient(120deg, #10313a, #13233a);
      border: 1px solid #256070; color: #e2e8f0;
    }
    .report-card p { margin: .25rem 0 0; color: #b6c6d8; font-size: .82rem; }
    .report-card .btn { flex: 0 0 auto; min-height: 44px; }
    @media (max-width: 600px) { .report-card { align-items: stretch; flex-direction: column; } }
    .stats-grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: .75rem; margin: .8rem 0 1rem; }
    @media (max-width: 720px) {
      .stats-grid { grid-template-columns: 1fr; }
      .app-header { padding: 1rem; }
    }
    @media (min-width: 721px) and (max-width: 1050px) {
      .stats-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    }

    /* Sidebar */
    .bslib-sidebar-layout > .sidebar {
      background: #1e293b !important;
      border-right: 1px solid #334155 !important;
    }

    /* Stat cards */
    .stat-card {
      background: #1e293b;
      border: 1px solid #334155;
      border-radius: 12px;
      padding: 1rem;
      margin-bottom: 0.75rem;
      transition: border-color .2s;
    }
    .stat-card:hover { border-color: #38bdf8; }
    .stat-card .stat-val {
      font-size: 1.6rem; font-weight: 700; color: #38bdf8;
      font-family: 'Space Grotesk', sans-serif;
    }
    .stat-card .stat-lbl {
      font-size: 0.72rem; color: #afc1d2; text-transform: uppercase;
      letter-spacing: 0.06em; margin-top: 2px;
    }
    .stat-card .stat-icon { font-size: 1.4rem; float: right; opacity: .4; }

    /* Tabs */
    .nav-tabs { border-bottom: 1px solid #334155 !important; }
    .nav-tabs .nav-link { color: #a6b8ca !important; border: none !important; }
    .nav-tabs .nav-link.active {
      color: #38bdf8 !important; background: transparent !important;
      border-bottom: 2px solid #38bdf8 !important;
    }

    /* Map container */
    #map { border-radius: 12px; overflow: hidden; }

    /* Load button */
    #loadData {
      background: linear-gradient(135deg, #0ea5e9, #6366f1) !important;
      border: none !important; width: 100%; font-weight: 600;
      letter-spacing: .04em; border-radius: 8px !important;
      box-shadow: 0 4px 15px #0ea5e940;
    }
    #loadData:hover { opacity: .9; transform: translateY(-1px); }

    /* Download buttons */
    .dl-btn {
      background: #1e293b !important; border: 1px solid #334155 !important;
      color: #94a3b8 !important; width: 100%; margin-bottom: .4rem;
      border-radius: 8px !important; font-size: .82rem;
    }
    .dl-btn:hover { border-color: #38bdf8 !important; color: #38bdf8 !important; }

    /* Input */
    .form-control {
      background: #0f172a !important; border: 1px solid #334155 !important;
      color: #e2e8f0 !important; border-radius: 8px !important;
    }
    .form-control:focus {
      border-color: #38bdf8 !important;
      box-shadow: 0 0 0 3px #38bdf820 !important;
    }

    /* Feature type checkboxes */
    .shiny-input-checkboxgroup label { color: #94a3b8; font-size: .83rem; }
    .form-check-input:checked { background-color: #0ea5e9; border-color: #0ea5e9; }

    /* DT table */
    .dataTables_wrapper { color: #94a3b8; }
    table.dataTable thead { background: #1e293b; color: #a6b8ca; font-size: .8rem; }
    table.dataTable tbody tr { background: #0f172a !important; }
    table.dataTable tbody tr:hover { background: #1e293b !important; }
    table.dataTable tbody td { color: #94a3b8; font-size: .82rem; }
    .dataTables_filter input, .dataTables_length select {
      background: #1e293b !important; border: 1px solid #334155 !important;
      color: #e2e8f0 !important; border-radius: 6px; padding: 2px 6px;
    }

    /* Plot area */
    .plotly .bg { fill: #0f172a !important; }

    /* Loading overlay */
    #loading-overlay {
      display: none; position: fixed; inset: 0; z-index: 9999;
      background: #0f172a99; backdrop-filter: blur(4px);
      align-items: center; justify-content: center; flex-direction: column;
    }
    .spinner-ring {
      width: 60px; height: 60px; border-radius: 50%;
      border: 4px solid #1e293b;
      border-top-color: #38bdf8;
      animation: spin 1s linear infinite;
    }
    @keyframes spin { to { transform: rotate(360deg); } }
    .loading-text { color: #38bdf8; margin-top: 1rem; font-size: .9rem; }

    /* Section label */
    .section-label {
      font-size: .68rem; text-transform: uppercase; letter-spacing: .1em;
      color: #afc1d2; margin: 1rem 0 .4rem; font-weight: 700;
    }
    .form-label { color: #d2deea; }
    .form-text { color: #afc1d2 !important; }
    :focus-visible { outline: 3px solid #67e8f9 !important; outline-offset: 2px; }
    .btn, .form-control, .form-select { min-height: 44px; }
    @media (prefers-reduced-motion: reduce) {
      *, *::before, *::after { animation-duration: .01ms !important; transition-duration: .01ms !important; }
    }
  "))),

  # Loading overlay
  div(id = "loading-overlay",
    div(class = "spinner-ring"),
    div(class = "loading-text", "Fetching OSM data...")
  ),

  # ── Header ──────────────────────────────────────────────────
  div(class = "app-header",
    div(
      h1("OSM Water Features Explorer"),
      p("Explore community-mapped lakes, reservoirs and waterways in cities and regions around the world.")
    )
  ),

  div(class = "source-note",
    tags$strong("OpenStreetMap data"),
    span("Global place search · Coverage depends on community mapping. Waterway buffers show corridors, not measured water surfaces."),
    tags$a(href = "https://www.openstreetmap.org/copyright", target = "_blank", rel = "noopener", OSM_ATTRIBUTION)
  ),
  uiOutput("querySummary"),
  uiOutput("reportCard"),
  uiOutput("statsCards"),

  # ── Sidebar ─────────────────────────────────────────────────
  sidebar = sidebar(
    width = 290,
    bg = "#1e293b",

    div(class = "section-label", "Location"),
    textInput("location", label = NULL,
              value = "",
              placeholder = "City, region, or country anywhere in the world"),

    div(class = "section-label", "Feature Types"),
    checkboxGroupInput("feature_types", label = NULL,
      choices = list(
        "Natural Water"   = "natural:water",
        "Waterways"       = "waterway",
        "Reservoirs"      = "landuse:reservoir"
      ),
      selected = c("natural:water")
    ),

    sliderInput("waterway_buffer_m", "Waterway display buffer (m)",
      min = 5, max = 100, value = 15, step = 5
    ),
    helpText("Used to show line features as corridors; their area is not a water-surface measurement."),
    numericInput("min_area_ha", "Hide features smaller than (ha)",
      value = 0, min = 0, step = 0.1
    ),

    div(class = "section-label", "Map Style"),
    selectInput("basemap", label = NULL,
      choices = c(
        "Dark (CartoDB)"    = "CartoDB.DarkMatter",
        "Satellite"         = "Esri.WorldImagery",
        "Street"            = "OpenStreetMap",
        "Terrain"           = "Esri.WorldTopoMap"
      ), selected = "CartoDB.DarkMatter"
    ),

    br(),
    actionButton("loadData", "Load water features", class = "btn btn-primary"),
    helpText("Search one city, district, or smaller region at a time. Very large areas are limited to protect shared OSM services."),

    br(), br(),
    div(class = "section-label", "Export"),
    downloadButton("downloadMap", "Download map (HTML)", class = "dl-btn"),
    downloadButton("downloadCSV", "Download data (CSV)", class = "dl-btn"),
    downloadButton("downloadGeoJSON", "Download GeoJSON", class = "dl-btn"),
    downloadButton("downloadGPKG", "Download GeoPackage", class = "dl-btn")
  ),

  # ── Main panel ──────────────────────────────────────────────
  navset_tab(
    nav_panel("Map",
      leafletOutput("map", height = "calc(100vh - 160px)")
    ),
    nav_panel("Analytics",
      layout_columns(
        col_widths = c(6, 6),
        card(
          card_header("Area Distribution"),
          plotlyOutput("areaHistPlot", height = "280px")
        ),
        card(
          card_header("Largest Mapped Features"),
          plotlyOutput("topBodiesPlot", height = "280px")
        )
      ),
      layout_columns(
        col_widths = c(3, 3, 3, 3),
        card(card_header("Size Class Breakdown"), plotlyOutput("sizeBreakdownPlot", height = "240px")),
        card(card_header("Cumulative Area Share"), plotlyOutput("cumulPlot", height = "240px")),
        card(card_header("Feature Type Mix"),      plotlyOutput("typePiePlot",   height = "240px")),
        card(card_header("Nearest Feature Distance (full search)"), plotlyOutput("nearestDistPlot", height = "240px"))
      )
    ),
    nav_panel("Data table",
      card(DTOutput("dataTable"))
    ),
    nav_panel("Methodology",
      card(
        card_header("How to read these results"),
        p("Search for a city, district, or region anywhere in the world. Each search uses a public OpenStreetMap geocoder and the Overpass API; large areas are limited to keep requests manageable for shared services."),
        p("The explorer queries current OpenStreetMap features for the selected place. OSM is community-maintained, so a missing feature can mean it has not been mapped; it does not establish that no water feature exists."),
        p("Areas are calculated in a local UTM zone for the searched location, with polar equal-area projections for high-latitude searches. Buffers and centroid distances use a local azimuthal-equidistant projection centered on the search area."),
        p("Waterway lines are buffered by the selected distance so they can be displayed and compared as polygons. Their reported area is buffered corridor area, not actual water surface."),
        p("The combined area is a sum of mapped feature areas; overlapping features may be counted more than once. Nearest-feature distances use projected centroids and do not imply a connected water network."),
        p("OpenStreetMap data is available under the Open Database License. Attribution: © OpenStreetMap contributors."),
        tags$a(href = "https://www.openstreetmap.org/copyright", target = "_blank", rel = "noopener", "OpenStreetMap copyright and license")
      )
    )
  ),

  # JS for loading spinner
  tags$script(HTML("
    $(document).on('shiny:busy', function() {
      $('#loading-overlay').css('display','flex');
    });
    $(document).on('shiny:idle', function() {
      $('#loading-overlay').hide();
    });
  "))
)

# ── Server ───────────────────────────────────────────────────
server <- function(input, output, session) {

  water_data <- reactiveVal(NULL)
  query_metadata <- reactiveVal(NULL)
  query_report_html <- reactiveVal(NULL)
  filtered_data <- reactive({
    df <- water_data()
    req(df)
    minimum <- suppressWarnings(as.numeric(input$min_area_ha))
    if (!is.finite(minimum)) minimum <- 0
    df[df$area_ha >= minimum, , drop = FALSE]
  })

  output$querySummary <- renderUI({
    meta <- query_metadata()
    if (is.null(meta)) return(div(class = "query-summary", "Search any city or region worldwide to begin."))
    div(class = "query-summary",
      strong(meta$location), " · ", meta$n_features, " returned features · Retrieved ", format(meta$retrieved_at, "%d %b %Y, %H:%M UTC", tz = "UTC"),
      " · ", if (meta$cache_hit) "served from the in-memory cache" else "fresh OSM query",
      " · ", meta$crs_label,
      if ("waterway" %in% meta$feature_types) paste0(" · Waterways buffered by ", meta$buffer_m, " m") else NULL
    )
  })

  output$reportCard <- renderUI({
    meta <- query_metadata()
    report <- query_report_html()
    if (is.null(meta) || is.null(report)) return(NULL)
    div(class = "report-card",
      div(class = "report-card-copy",
        strong(if (meta$n_features > 0) "Your area report is ready" else "Your search report is ready"),
        p(if (meta$n_features > 0) {
          paste(meta$n_features, "mapped geometries summarized. The report includes the selected layers, retrieval time, area metrics, and largest returned features.")
        } else {
          "The report records the searched area, selected layers, retrieval time, and that no matching mapped water features were returned."
        })
      ),
      downloadButton("downloadReport", "Download HTML report", class = "btn btn-primary")
    )
  })

  # ── Fetch OSM data ─────────────────────────────────────────
  observeEvent(input$loadData, {
    req(nzchar(trimws(input$location)))
    tryCatch({
      bbox <- getbb(input$location)
      if (is.null(bbox) || !all(is.finite(bbox))) {
        showNotification("We could not find that place. Try a more specific name, such as a city and country.", type = "warning")
        return()
      }
      width <- diff(bbox["x", ])
      height <- diff(bbox["y", ])
      if (width > 2 || height > 2) {
        showNotification("That search covers a very large area. Search for a city, district, or smaller region.", type = "warning", duration = 8)
        return()
      }

      metric_crs <- metric_crs_for_bbox(bbox)
      distance_crs <- distance_crs_for_bbox(bbox)
      selected_types <- sort(if (is.null(input$feature_types)) character() else input$feature_types)
      cache_key <- paste(
        paste(round(as.numeric(bbox), 5), collapse = ","),
        paste(selected_types, collapse = ","),
        input$waterway_buffer_m,
        sep = "|"
      )
      cache_hit <- exists(cache_key, envir = osm_query_cache, inherits = FALSE)
      if (cache_hit) {
        cached <- get(cache_key, envir = osm_query_cache, inherits = FALSE)
        if (difftime(Sys.time(), cached$cached_at, units = "secs") > 1800) {
          rm(list = cache_key, envir = osm_query_cache)
          cache_hit <- FALSE
        }
      }
      if (!cache_hit) {
        wait_seconds <- 10 - as.numeric(difftime(Sys.time(), osm_last_query_time, units = "secs"))
        if (wait_seconds > 0) {
          showNotification(paste0("Please wait ", ceiling(wait_seconds), " seconds before making another live OSM query."), type = "message")
          return()
        }
        osm_last_query_time <<- Sys.time()
      }

      if (cache_hit) {
        combined <- cached$data
      } else {
        all_features <- list()

        if ("natural:water" %in% selected_types) {
          d <- osmdata_sf(opq(bbox = bbox) |> add_osm_feature("natural", "water"))
          all_features[["natural"]] <- normalize_osm_layers(
            list(d$osm_polygons, d$osm_multipolygons), "Natural Water", "MULTIPOLYGON"
          )
        }

        if ("waterway" %in% selected_types) {
          d <- osmdata_sf(opq(bbox = bbox) |> add_osm_feature("waterway"))
          lines <- normalize_osm_layers(
            list(d$osm_lines, d$osm_multilines), "Waterway", "MULTILINESTRING"
          )
          polygons <- normalize_osm_layers(
            list(d$osm_polygons, d$osm_multipolygons), "Waterway", "MULTIPOLYGON"
          )
          waterway_parts <- list()
          if (!is.null(lines)) {
            lines <- st_transform(lines, distance_crs) |>
              st_buffer(dist = input$waterway_buffer_m) |>
              st_transform(4326) |>
              st_cast("MULTIPOLYGON", warn = FALSE)
            waterway_parts[["buffered_lines"]] <- lines
          }
          if (!is.null(polygons)) waterway_parts[["mapped_areas"]] <- polygons
          if (length(waterway_parts)) all_features[["waterway"]] <- do.call(rbind, waterway_parts)
        }

        if ("landuse:reservoir" %in% selected_types) {
          d <- osmdata_sf(opq(bbox = bbox) |> add_osm_feature("landuse", "reservoir"))
          all_features[["reservoir"]] <- normalize_osm_layers(
            list(d$osm_polygons, d$osm_multipolygons), "Reservoir", "MULTIPOLYGON"
          )
        }

        all_features <- Filter(Negate(is.null), all_features)
        if (!length(all_features)) {
          water_data(NULL)
        meta <- list(location = input$location, retrieved_at = Sys.time(), cache_hit = FALSE,
          crs_label = paste0("area CRS EPSG:", metric_crs, "; local distance projection"),
          n_features = 0, feature_types = selected_types, buffer_m = input$waterway_buffer_m,
          bbox = as.numeric(bbox[c("x", "y"), c(1, 2)]))
        query_metadata(meta)
        query_report_html(build_query_report(NULL, meta))
          showNotification("No water features were returned. Try another place or feature type.", type = "warning")
          return()
        }

        combined <- do.call(rbind, all_features)
        combined <- st_make_valid(combined)
        if (!"name" %in% names(combined)) combined$name <- NA_character_
        combined$name[is.na(combined$name) | !nzchar(combined$name)] <- "Unnamed"

        # Calculate areas from source geometry before simplifying for display.
        metric_geometry <- st_transform(combined, metric_crs)
        combined$area_m2 <- as.numeric(st_area(metric_geometry))
        distance_geometry <- st_transform(combined, distance_crs)
        centroids <- st_centroid(distance_geometry)
        centroid_coordinates <- st_coordinates(st_transform(centroids, 4326))
        combined$centroid_longitude <- centroid_coordinates[, "X"]
        combined$centroid_latitude <- centroid_coordinates[, "Y"]
        if (nrow(metric_geometry) > 1) {
          distance_matrix <- units::drop_units(st_distance(centroids))
          diag(distance_matrix) <- Inf
          combined$nearest_neighbor_m <- apply(distance_matrix, 1, min, na.rm = TRUE)
        } else {
          combined$nearest_neighbor_m <- NA_real_
        }
        combined <- ms_simplify(combined, keep = 0.08)

        combined$area_ha <- round(combined$area_m2 / 1e4, 4)
        combined$area_km2 <- round(combined$area_m2 / 1e6, 6)
        combined$area_fmt <- fmt_area(combined$area_m2)
        combined$size_class <- cut(
          combined$area_m2,
          breaks = c(0, 1e4, 1e5, 1e6, Inf),
          labels = c("Small (<1ha)", "Medium (1-10ha)", "Large (10-100ha)", "Very Large (>100ha)"),
          right = FALSE
        )

        if (length(ls(osm_query_cache)) >= 24) {
          rm(list = ls(osm_query_cache)[1], envir = osm_query_cache)
        }
        assign(cache_key, list(data = combined, cached_at = Sys.time()), envir = osm_query_cache)
      }

      if (is.null(combined) || nrow(combined) == 0) {
        showNotification("No water features found for this location.", type = "warning")
        return()
      }
      water_data(combined)
      meta <- list(
        location = input$location,
        retrieved_at = if (cache_hit) cached$cached_at else Sys.time(),
        cache_hit = cache_hit,
        crs_label = paste0("area CRS EPSG:", metric_crs, "; local distance projection"),
        n_features = nrow(combined), feature_types = selected_types,
        buffer_m = input$waterway_buffer_m,
        bbox = as.numeric(bbox[c("x", "y"), c(1, 2)])
      )
      query_metadata(meta)
      query_report_html(build_query_report(combined, meta))

    }, error = function(e) {
      showNotification(paste("Could not load this search:", conditionMessage(e)), type = "danger", duration = 10)
    })
  })

  # ── Map ────────────────────────────────────────────────────
  output$map <- renderLeaflet({
    leaflet() |>
      addProviderTiles("CartoDB.DarkMatter") |>
      setView(lng = 0, lat = 15, zoom = 2)
  })

  observe({
    if (is.null(water_data())) {
      leafletProxy("map") |> clearShapes() |> clearControls() |> removeLayersControl()
      return()
    }
    df <- filtered_data()
    if (nrow(df) == 0) {
      leafletProxy("map") |> clearShapes() |> clearControls() |> removeLayersControl()
      return()
    }

    type_colors <- c(
      "Natural Water" = "#38bdf8",
      "Waterway"      = "#818cf8",
      "Reservoir"     = "#22d3ee"
    )
    pal <- colorFactor(
      palette = unname(type_colors),
      domain  = names(type_colors)
    )

    bb <- st_bbox(df)

    leafletProxy("map") |>
      clearShapes() |>
      clearControls() |>
      removeLayersControl() |>
      addProviderTiles(input$basemap) |>
      fitBounds(bb[[1]], bb[[2]], bb[[3]], bb[[4]]) |>
      addPolygons(
        data        = df,
        color       = ~pal(feature_type),
        fillColor   = ~pal(feature_type),
        fillOpacity = 0.55,
        weight      = 1,
        popup       = ~paste0(
          "<div style='font-family:Inter,sans-serif;font-size:13px;min-width:180px'>",
          "<b style='color:#38bdf8'>", htmltools::htmlEscape(name), "</b><br>",
          "<span style='color:#a6b8ca'>Type: </span>",   feature_type, "<br>",
          "<span style='color:#a6b8ca'>Area: </span>",   area_fmt,
          "</div>"
        ),
        label       = ~name,
        group       = ~feature_type,
        highlightOptions = highlightOptions(
          color = "#ffffff", weight = 3, fillOpacity = 0.8,
          bringToFront = TRUE
        )
      ) |>
      addLegend(
        position = "bottomright",
        pal      = pal,
        values   = df$feature_type,
        title    = "Feature Type",
        opacity  = 0.9
      ) |>
      addControl(htmltools::HTML(paste0(
        '<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">',
        OSM_ATTRIBUTION, '</a>'
      )), position = "topright") |>
      addScaleBar(position = "bottomleft") |>
      addLayersControl(
        overlayGroups = unique(df$feature_type),
        options = layersControlOptions(collapsed = FALSE)
      ) |>
      addFullscreenControl()
  })

  # ── Stats cards ────────────────────────────────────────────
  output$statsCards <- renderUI({
    df <- filtered_data()
    if (is.null(df)) {
      return(div(style = "color:#a6b8ca;font-size:.82rem", "Load data to see statistics."))
    }
    if (nrow(df) == 0) {
      return(div(class = "source-note", "No features meet this minimum area. Lower the size filter to see results."))
    }
    total_area <- sum(df$area_m2, na.rm = TRUE)
    div(class = "stats-grid",
      div(class = "stat-card",
        div(class = "stat-val", nrow(df)),
        div(class = "stat-lbl", "Mapped Features")
      ),
      div(class = "stat-card",
        div(class = "stat-val", fmt_area(total_area)),
        div(class = "stat-lbl", "Combined Area / Corridor")
      ),
      div(class = "stat-card",
        div(class = "stat-val", fmt_area(mean(df$area_m2, na.rm = TRUE))),
        div(class = "stat-lbl", "Average Feature Area")
      ),
      div(class = "stat-card",
        div(class = "stat-val", if (all(is.na(df$nearest_neighbor_m))) "—" else fmt_distance(median(df$nearest_neighbor_m, na.rm = TRUE))),
        div(class = "stat-lbl", "Median Nearest Feature (full search)")
      )
    )
  })

  # ── Analytics plots ────────────────────────────────────────
  plot_theme <- function() {
    theme_minimal(base_family = "Inter") +
    theme(
      plot.background  = element_rect(fill = "#0f172a", color = NA),
      panel.background = element_rect(fill = "#0f172a", color = NA),
      panel.grid.major = element_line(color = "#1e293b"),
      panel.grid.minor = element_blank(),
      text             = element_text(color = "#94a3b8"),
      axis.text        = element_text(color = "#a6b8ca", size = 8),
      axis.title       = element_text(color = "#94a3b8", size = 9),
      plot.title       = element_text(color = "#e2e8f0", size = 11, face = "bold"),
      legend.background = element_rect(fill = "#1e293b", color = NA),
      legend.text      = element_text(color = "#94a3b8", size = 8)
    )
  }

  plotly_config <- function(p) {
    p |> config(displayModeBar = FALSE) |>
      layout(
        paper_bgcolor = "#0f172a",
        plot_bgcolor  = "#0f172a",
        font          = list(color = "#94a3b8", family = "Inter"),
        margin        = list(l = 40, r = 20, t = 30, b = 40)
      )
  }

  output$areaHistPlot <- renderPlotly({
    df <- filtered_data(); req(nrow(df) > 0)
    p <- ggplot(df, aes(x = log10(area_m2 + 1))) +
      geom_histogram(bins = 25, fill = "#38bdf8", alpha = .8, color = "#0f172a") +
      labs(x = "log₁₀(Area m²)", y = "Count", title = "Area Distribution") +
      plot_theme()
    plotly_config(ggplotly(p, tooltip = c("x", "y")))
  })

  output$nearestDistPlot <- renderPlotly({
    df <- filtered_data(); req(nrow(df) > 0)
    distances <- df$nearest_neighbor_m[is.finite(df$nearest_neighbor_m)]
    validate(need(length(distances) > 0, "At least two features are needed for nearest-distance analysis."))
    p <- ggplot(data.frame(distance_m = distances), aes(x = log10(distance_m + 1))) +
      geom_histogram(bins = 20, fill = "#67e8f9", color = "#0f172a") +
      labs(x = "log₁₀(distance in metres + 1)", y = "Feature count", title = "Centroid proximity") +
      plot_theme()
    plotly_config(ggplotly(p, tooltip = c("x", "y")))
  })

  output$topBodiesPlot <- renderPlotly({
    df <- filtered_data(); req(nrow(df) > 0)
    top10 <- df |> as.data.frame() |>
      arrange(desc(area_m2)) |> head(10) |>
      mutate(label = ifelse(name == "Unnamed",
                            paste0("Feature ", row_number()), htmltools::htmlEscape(name)))
    p <- ggplot(top10, aes(x = reorder(label, area_m2), y = area_ha, fill = area_ha)) +
      geom_col(show.legend = FALSE) +
      scale_fill_gradient(low = "#1d4ed8", high = "#38bdf8") +
      coord_flip() +
      labs(x = NULL, y = "Area (ha)", title = "Largest Mapped Features") +
      plot_theme()
    plotly_config(ggplotly(p, tooltip = c("y")))
  })

  output$sizeBreakdownPlot <- renderPlotly({
    df <- filtered_data(); req(nrow(df) > 0)
    cnt <- df |> as.data.frame() |> count(size_class, .drop = FALSE)
    p <- ggplot(cnt, aes(x = size_class, y = n, fill = size_class)) +
      geom_col(show.legend = FALSE) +
      scale_fill_manual(values = c("#1d4ed8","#0ea5e9","#22d3ee","#38bdf8")) +
      labs(x = NULL, y = "Count", title = "Size Classes") +
      plot_theme() +
      theme(axis.text.x = element_text(angle = 25, hjust = 1, size = 7))
    plotly_config(ggplotly(p, tooltip = c("x","y")))
  })

  output$cumulPlot <- renderPlotly({
    df <- filtered_data(); req(nrow(df) > 0)
    sorted <- sort(df$area_m2, decreasing = TRUE)
    cum_pct <- cumsum(sorted) / sum(sorted) * 100
    d <- data.frame(rank = seq_along(sorted), cumulative = cum_pct)
    p <- ggplot(d, aes(x = rank, y = cumulative)) +
      geom_line(color = "#38bdf8", linewidth = 1) +
      geom_area(fill = "#38bdf8", alpha = .1) +
      labs(x = "Feature rank (largest first)", y = "Cumulative area (%)", title = "Cumulative Area Share") +
      plot_theme()
    plotly_config(ggplotly(p))
  })

  output$typePiePlot <- renderPlotly({
    df <- filtered_data(); req(nrow(df) > 0)
    cnt <- df |> as.data.frame() |> count(feature_type)
    plot_ly(cnt, labels = ~feature_type, values = ~n, type = "pie",
            marker = list(colors = c("#38bdf8","#818cf8","#22d3ee")),
            textinfo = "label+percent",
            hoverinfo = "label+value",
            showlegend = FALSE) |>
      plotly_config() |>
      layout(title = list(text = "Feature Types", font = list(color = "#e2e8f0", size = 12)))
  })

  # ── Data table ─────────────────────────────────────────────
  output$dataTable <- renderDT({
    df <- filtered_data()
    validate(need(nrow(df) > 0, "No features match the selected size filter."))
    tbl <- as.data.frame(df) |>
      select(osm_id, name, feature_type, area_fmt, area_ha, area_km2, centroid_latitude, centroid_longitude, nearest_neighbor_m, size_class) |>
      rename(
        "OSM ID"       = osm_id,
        "Name"         = name,
        "Type"         = feature_type,
        "Area"         = area_fmt,
        "Area (ha)"    = area_ha,
        "Area (km²)"   = area_km2,
        "Latitude"     = centroid_latitude,
        "Longitude"    = centroid_longitude,
        "Nearest feature (m)" = nearest_neighbor_m,
        "Size Class"   = size_class
      )
    datatable(tbl, extensions = "Buttons",
      options = list(
        dom = "Bfrtip",
        buttons = c("copy", "csv", "excel"),
        pageLength = 15,
        scrollX = TRUE,
        initComplete = JS("function(s,d) {
          $(s.nTable()).css({'background':'#0f172a','color':'#94a3b8'});
        }")
      ),
      rownames = FALSE, class = "compact stripe"
    )
  })

  add_export_metadata <- function(df) {
    meta <- query_metadata()
    if (!is.null(meta)) {
      df$search_location <- meta$location
      df$retrieved_at_utc <- format(meta$retrieved_at, "%Y-%m-%d %H:%M:%S", tz = "UTC")
      df$data_source <- "OpenStreetMap"
      df$attribution <- OSM_ATTRIBUTION
      df$query_feature_types <- paste(meta$feature_types, collapse = ", ")
      df$waterway_buffer_m <- if ("waterway" %in% meta$feature_types) meta$buffer_m else NA_real_
    }
    df
  }

  # ── Downloads ──────────────────────────────────────────────
  output$downloadReport <- downloadHandler(
    filename = function() {
      meta <- query_metadata()
      place <- if (is.null(meta)) "search" else meta$location
      slug <- tolower(gsub("[^a-z0-9]+", "-", place))
      paste0("osm-water-report-", gsub("(^-|-$)", "", slug), "-", format(Sys.Date(), "%Y%m%d"), ".html")
    },
    content = function(file) {
      report <- query_report_html()
      req(report)
      writeLines(report, file, useBytes = TRUE)
    }
  )

  output$downloadMap <- downloadHandler(
    filename = function() paste0("water_map_", Sys.Date(), ".html"),
    content  = function(file) {
      df <- add_export_metadata(filtered_data()); req(nrow(df) > 0)
      type_colors <- c("Natural Water" = "#38bdf8", "Waterway" = "#818cf8", "Reservoir" = "#22d3ee")
      pal <- colorFactor(unname(type_colors), domain = names(type_colors))
      m <- leaflet(data = df) |>
        addProviderTiles(input$basemap) |>
        addPolygons(
          color = ~pal(feature_type), fillColor = ~pal(feature_type),
          fillOpacity = 0.55, weight = 1,
          popup = ~paste0("<b>", htmltools::htmlEscape(name), "</b><br>Type: ", feature_type,
            ifelse(feature_type == "Waterway", "<br>Buffered corridor: ", "<br>Area: "), area_fmt)
        ) |>
        addLegend(position = "bottomright", pal = pal, values = df$feature_type,
          title = "Feature Type", opacity = 0.9) |>
        addScaleBar(position = "bottomleft") |>
        addControl(htmltools::HTML(paste0(
          '<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">',
          OSM_ATTRIBUTION, '</a>'
        )), position = "topright")
      saveWidget(m, file)
    }
  )

  output$downloadCSV <- downloadHandler(
    filename = function() paste0("water_data_", Sys.Date(), ".csv"),
    content  = function(file) {
      df <- add_export_metadata(filtered_data()); req(nrow(df) > 0)
      write.csv(st_drop_geometry(df) |>
        select(osm_id, name, feature_type, area_m2, area_ha, area_km2,
          centroid_latitude, centroid_longitude, nearest_neighbor_m, size_class,
          search_location, retrieved_at_utc, data_source, attribution,
          query_feature_types, waterway_buffer_m),
        file, row.names = FALSE)
    }
  )

  output$downloadGeoJSON <- downloadHandler(
    filename = function() paste0("water_data_", Sys.Date(), ".geojson"),
    content  = function(file) {
      df <- add_export_metadata(filtered_data()); req(nrow(df) > 0)
      st_write(df, file, driver = "GeoJSON", quiet = TRUE)
    }
  )

  output$downloadGPKG <- downloadHandler(
    filename = function() paste0("water_data_", Sys.Date(), ".gpkg"),
    content = function(file) {
      df <- add_export_metadata(filtered_data()); req(nrow(df) > 0)
      st_write(df, file, driver = "GPKG", layer = "water_features", quiet = TRUE)
    }
  )
}

shinyApp(ui = ui, server = server)
