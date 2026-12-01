FROM rocker/shiny:4.6.2

RUN apt-get update && apt-get install -y --no-install-recommends \
    libudunits2-dev \
    libgdal-dev \
    libgeos-dev \
    libnode-dev \
    libproj-dev \
    libsqlite3-dev \
    libcurl4-openssl-dev \
    libssl-dev \
    libxml2-dev \
    curl \
    && rm -rf /var/lib/apt/lists/*

RUN R -q -e 'install.packages(c(\
  "bslib", "osmdata", "rmapshaper", "sf", "leaflet", \
  "leaflet.extras", "htmlwidgets", "dplyr", "ggplot2", \
  "plotly", "DT", "units"\
), repos = "https://cloud.r-project.org")'

COPY --chown=shiny:shiny app.R /srv/shiny-server/app.R

EXPOSE 3838
