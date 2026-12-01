# Research direction: OSM hydrography fitness for use

## Purpose

The project should answer a practical planning question: **when is OpenStreetMap hydrography dependable enough for preliminary catchment analysis, where are the gaps, and where should a user verify the map before relying on it?**

That moves the product beyond a map and download utility. It becomes a reproducible way to assess the coverage, positional agreement, and spatial pattern of gaps in community-mapped rivers and surface-water features. The dashboard remains global for exploration, while empirical conclusions come from a transparent, deliberately selected set of study catchments.

## Proposed research question

> How do the completeness and positional agreement of OpenStreetMap waterways vary across selected catchments, and how are observed gaps associated with terrain, settlement context, land cover, and mapping activity?

Treat mapped water bodies as a separate analysis from linear waterways. A lake polygon, a mapped riverbank, a buffered river line, and satellite-detected water pixels represent different things and must not be scored as if they were the same class.

## Objectives

1. Build a versioned, reproducible extraction and processing pipeline for OSM rivers, streams, and selected water-body classes.
2. Compare OSM waterways against suitable independent hydrography references in a small set of catchments selected for reference-data quality and contrasting geographic context.
3. Estimate line-network completeness, matched-length precision/recall, positional agreement, and network connectivity using documented tolerances.
4. Test whether coverage patterns are associated with terrain, settlements, land cover, or OSM editing activity while accounting for catchment and spatial dependence.
5. Generate a report that states its data versions, parameters, reference limitations, metrics, uncertainty, and areas needing verification.

## Study design and geographic scope

Keep the **application** global: users can explore a compact place in any country. Keep the **MSc evaluation** scoped: first audit reference-data availability, then select approximately three to five catchments across at least two contrasting settings, including a Zimbabwe case study. The final number and locations should follow a documented data-availability and feasibility audit, not a desire to claim that a few cases represent the whole world.

Use catchments as the primary spatial frame where practical. Subdivide them into a consistent analysis unit, such as a 1 km grid or small subcatchments, for spatial pattern analysis. Preserve the watershed context and avoid treating administrative borders as hydrological boundaries.

## Reference data and comparison rules

Prefer a dated, authoritative local hydrography dataset for the principal accuracy assessment in each study catchment. Record its scale, lineage, date, license, positional accuracy, and known omissions.

Use HydroRIVERS as a **coarse global screening reference**, not as ground truth for every stream. Its v1 network is derived from 15 arc-second data (about 500 m at the equator) and omits streams below an upstream-area or long-term-discharge threshold. A small OSM stream absent from HydroRIVERS is therefore not automatically an OSM false positive.

Use JRC Global Surface Water v1.5 as **raster evidence for observed surface-water occurrence and seasonality**, especially for a separate water-body analysis. The 1984–2024 product changes Landsat collections partway through the record and documents residual co-registration offsets; the report must disclose this and match the analysis period and water season. This raster is not a line-network reference and does not establish that a mapped watercourse is absent when no water pixel is observed.

Before scoring, harmonize classes and dates. Document which OSM tags are included and why. Do not conflate natural waterways with drains, canals, reservoirs, wetlands, or buffered display corridors. Keep the independent reference sources and their licenses in the project manifest.

## Metrics

For linear waterways, match OSM and reference line segments within a stated positional tolerance. Report results at several tolerances (for example, 25 m, 50 m, and 100 m) so the finding is not an artefact of one threshold.

- **Length recall / completeness:** matched reference-network length divided by total reference-network length.
- **Length precision:** matched OSM length divided by total OSM length.
- **Length F1:** harmonic mean of length precision and recall.
- **Positional agreement:** median and 95th-percentile offset for matched segments.
- **Connectivity:** share of matched network junctions that remain connected within a stated snap tolerance, compared with the reference network.

Keep the simple OSM-to-reference total-length ratio as a descriptive measure only. It can exceed 100% and does not, by itself, measure completeness or accuracy. Report each metric by catchment, OSM feature class, and analysis unit, with uncertainty intervals where sampling is used.

For surface-water polygons, use a distinct protocol: harmonize definitions and time windows, then report area-based intersection-over-union and omission/commission measures against a suitable reference. Test sensitivity to pixel resolution and water-occurrence/seasonality thresholds. Do not apply polygon metrics to buffered waterway lines.

## Explanatory analysis

Candidate predictors include elevation and slope, distance to settlements and roads, land-cover class, population or built-up intensity, and OSM editing activity. These are explanatory associations, not causal claims. Pre-register the analysis choices after the reference-data audit; use spatially blocked validation or spatial models so nearby cells do not create falsely precise results. Test collinearity and report model uncertainty and residual spatial autocorrelation.

For OSM history, use a maintained historical extraction source and record its version. The ohsome ecosystem released v2 in October 2026; its legacy v1 and OSHDB service were scheduled to shut down after 30 November 2026. Any temporal module must use the supported v2 API and must verify its key, quota, and data window before it becomes a required workflow dependency.

## Reproducible workflow

Every run should save a machine-readable manifest with the AOI geometry and CRS, extraction date, OSM/reference source and version, OSM tag filters, query parameters, processing and matching tolerances, projection, software/package versions, and output checksums. Pin R dependencies and include automated tests for metric formulas, projection selection, geometry edge cases, and report generation before the research pipeline is treated as reproducible.

Separate two reports:

1. **Area query summary** — what OSM returned, when, from which layers, with descriptive counts and areas. This is appropriate for every ordinary app search.
2. **Reference assessment report** — quality metrics only when a compatible, versioned reference dataset is loaded and the matching protocol has run. Include definitions, tolerance sensitivity, uncertainty, data lineage, maps of matched and unmatched segments, results by stratum, and a clear statement of scope.

The report must never imply that OSM is complete just because a query returned features. Where no reference dataset exists, label the output exploratory and do not publish a completeness or accuracy score.

## Boundaries and interpretation

The project assesses **mapped data fitness for preliminary spatial analysis**. It does not measure water availability, flow, water quality, flood hazard, or the true absence of a water feature. OSM is community-maintained and unevenly mapped. A detected gap is a reason for verification, not proof that a river or water body is absent on the ground.

## Literature and data sources

- Veiga Monteiro, E. S., & Patrício, G. R. (2024). [Analysing Temporal Evolution of OpenStreetMap Waterways Completeness in a Mountain Region of Portugal](https://doi.org/10.3390/rs16173159). *Remote Sensing, 16*(17), 3159. A waterway-specific completeness comparison against official 1:25,000 hydrography; a useful precedent, not a reason to assume the result generalizes to other catchments.
- Lehner, B., & Grill, G. (2013). HydroRIVERS technical documentation, [HydroSHEDS](https://data.hydrosheds.org/file/technical-documentation/HydroRIVERS_TechDoc_v10.pdf). Describes the global network resolution and headwater thresholds.
- European Commission Joint Research Centre. [Global Surface Water data access and v1.5 update notes](https://global-surface-water.appspot.com/download). Documents the 1984–2024 release, collection transition, and data caveats.
- Herfort, B., Lautenbach, S., Porto de Albuquerque, J., Anderson, J., & Zipf, A. (2023). [A spatio-temporal analysis investigating completeness and inequalities of global urban building data in OpenStreetMap](https://doi.org/10.1038/s41467-023-39698-6). *Nature Communications, 14*, 3985. Evidence of spatially unequal OSM building coverage; use as a general bias warning, not as a water-feature result.
- HeiGIT. [ohsome 2.0 release and migration notes](https://heigit.org/ohsome-2-0-has-arrived/). Current information on OSM historical data analysis services.
