.wois_units <- list(
  mm = c("millimetre", "millimeter", "mm/season", "mm/dekad_total"),
  `mm/day` = c("mm d-1", "mm/d", "mm per day"), `mm/dekad` = "mm per dekad",
  `mm/month` = character(), `mm/year` = character(), `t/ha` = c("t ha-1", "ton/ha"),
  `kg/ha` = "kg ha-1", `kg/m3` = c("kg m-3", "kg/m^3"),
  `gC/m2` = "gC/m2/season", `gC/m2/day` = character(), `%` = "percent",
  `1` = c("dimensionless", "ratio", "-", ""), degC = c("C", "celsius"), K = "kelvin"
)

#' Normalise WOIS units and temporal basis
#'
#' Resolve the WOIS v1 unit vocabulary and check explicit time bases for conflicts.
#' @param units A single unit string, canonical or a recognised alias.
#' @param temporal_unit Optional one of day, dekad, month, year, season or none.
#' @return A list with canonical `units` and `temporal_unit`.
#' @export
#' @examples
#' wapor_normalise_units("mm/season")
wapor_normalise_units <- function(units, temporal_unit = NULL) {
  if (!is.character(units) || length(units) != 1L || is.na(units)) {
    stop("units must be a single character string", call. = FALSE)
  }
  if (!is.null(temporal_unit) && (length(temporal_unit) != 1L ||
      is.na(temporal_unit) || !temporal_unit %in% c("day", "dekad", "month", "year",
                                                   "season", "none"))) {
    stop("Unknown temporal_unit", call. = FALSE)
  }
  hit <- names(.wois_units)[vapply(names(.wois_units), function(key) {
    units %in% c(key, .wois_units[[key]])
  }, logical(1))]
  if (length(hit) != 1L) {
    stop(structure(
      class = c("wapor_unknown_units", "error", "condition"),
      list(message = paste0("Unknown units: ", units), call = NULL, units = units)
    ))
  }
  implied <- switch(units, `mm/season` = "season", `mm/dekad_total` = "dekad",
                    `gC/m2/season` = "season", NULL)
  if (is.null(implied)) {
    implied <- switch(hit, `mm/day` = "day", `mm/dekad` = "dekad",
                      `mm/month` = "month", `mm/year` = "year",
                      `gC/m2/day` = "day", NULL)
  }
  if (!is.null(implied) && !is.null(temporal_unit) && temporal_unit != implied) {
    stop("Conflicting units and temporal_unit: ", units, " and ", temporal_unit,
         call. = FALSE)
  }
  list(units = hit, temporal_unit = if (is.null(temporal_unit)) implied else temporal_unit)
}

#' Resolve WOIS indicator identifiers
#'
#' Unverified waporbox identifiers are returned unchanged with an attribute.
#' @param id A single indicator identifier.
#' @return The identifier, with `wois_alias = "unverified"` when applicable.
#' @export
#' @examples
#' wapor_wois_indicator_id("agg_aeti")
wapor_wois_indicator_id <- function(id) {
  if (!is.character(id) || length(id) != 1L || is.na(id)) {
    stop("id must be a single character string", call. = FALSE)
  }
  if (id %in% c("biomass", "yield", "cwp", "bwp", "peff", "variability_aeti")) {
    attr(id, "wois_alias") <- "unverified"
  }
  id
}

.wois_tag_vector <- function(x) {
  if (is.null(x) || !nrow(x)) return(character())
  stats::setNames(as.character(x$value), as.character(x$name))
}

#' Read WOIS raster metadata
#'
#' Reads dataset tags, with band tags as a fallback for missing band vectors.
#' Legacy `WAPORBOX_VERSION` identifies waporbox as the producer. Untagged
#' rasters are accepted silently. WOIS tags take precedence over terra metadata.
#' Units outside the WOIS vocabulary (for example from a third-party producer) do
#' not abort the read: a warning is issued and the raw string is kept in `units`
#' alongside the declared `temporal_unit`. A recognised unit that contradicts the
#' temporal unit is still an error.
#' @param x A GeoTIFF path or a `terra::SpatRaster`.
#' @return A `wapor_metadata` list containing canonical fields and raw `tags`.
#' @export
#' @examples
#' r <- terra::rast(nrows = 2, ncols = 2)
#' wapor_read_metadata(r)
wapor_read_metadata <- function(x) {
  if (is.character(x) && length(x) == 1L) x <- terra::rast(x)
  if (!inherits(x, "SpatRaster")) stop("x must be a path or SpatRaster", call. = FALSE)
  tags <- .wois_tag_vector(terra::metags(x))
  keys <- c("WOIS_VERSION", "PRODUCER", "PRODUCER_VERSION", "WAPORBOX_VERSION",
            "CONTENT", "VARIABLE", "INDICATOR", "UNITS", "TEMPORAL_UNIT",
            "UNIT_CONVERSION", "SCALE_APPLIED", "SOURCE", "SOURCE_UNITS", "SOURCE_SCALE",
            "START_DATE", "END_DATE", "BAND_START_DATES", "BAND_END_DATES",
            "BAND_NUMBER_OF_DAYS", "RUN_ID", "CREATED")
  get <- function(key) if (key %in% names(tags)) unname(tags[[key]]) else NULL
  tagged <- any(names(tags) %in% keys)
  if (!tagged) tags <- character()
  band <- function(dataset_key, layer_key) {
    value <- get(dataset_key)
    if (!is.null(value)) return(strsplit(value, ",", fixed = TRUE)[[1L]])
    values <- lapply(seq_len(terra::nlyr(x)), function(i) {
      t <- .wois_tag_vector(terra::metags(x, layer = i))
      if (layer_key %in% names(t)) unname(t[[layer_key]]) else NA_character_
    })
    if (all(is.na(unlist(values)))) NULL else unlist(values, use.names = FALSE)
  }
  unit <- get("UNITS")
  # Third-party producers may use units outside the WOIS vocabulary. Keep the raw
  # string and the declared temporal unit instead of aborting; conflicts between
  # recognised units and the temporal unit remain errors.
  norm <- NULL
  if (!is.null(unit)) {
    norm <- tryCatch(
      wapor_normalise_units(unit, get("TEMPORAL_UNIT")),
      wapor_unknown_units = function(e) {
        warning("Unrecognised WOIS units '", unit, "'; keeping the raw string. ",
                "Unit-dependent conversions will not be applied.", call. = FALSE)
        list(units = unit, temporal_unit = get("TEMPORAL_UNIT"))
      }
    )
  }
  legacy <- get("WAPORBOX_VERSION")
  producer <- get("PRODUCER")
  if (is.null(producer) && !is.null(legacy)) producer <- "waporbox"
  version <- get("PRODUCER_VERSION")
  if (is.null(version)) version <- legacy
  days <- if (tagged) band("BAND_NUMBER_OF_DAYS", "NUMBER_OF_DAYS") else NULL
  result <- list(tagged = tagged, producer = producer, producer_version = version,
    wois_version = get("WOIS_VERSION"), content = get("CONTENT"), variable = get("VARIABLE"),
    indicator = get("INDICATOR"), units = norm$units,
    temporal_unit = if (is.null(norm)) get("TEMPORAL_UNIT") else norm$temporal_unit,
    unit_conversion = get("UNIT_CONVERSION"),
    scale_applied = if (is.null(get("SCALE_APPLIED"))) NULL else
      toupper(get("SCALE_APPLIED")) %in% c("YES", "TRUE", "1"),
    source = get("SOURCE"), source_units = get("SOURCE_UNITS"),
    source_scale = if (is.null(get("SOURCE_SCALE"))) NULL else as.numeric(get("SOURCE_SCALE")),
    start_date = get("START_DATE"), end_date = get("END_DATE"),
    band_start_dates = if (tagged) band("BAND_START_DATES", "START_DATE") else NULL,
    band_end_dates = if (tagged) band("BAND_END_DATES", "END_DATE") else NULL,
    band_number_of_days = if (is.null(days)) NULL else as.integer(days),
    run_id = get("RUN_ID"), tags = tags)
  structure(result, class = "wapor_metadata")
}

#' @export
print.wapor_metadata <- function(x, ...) {
  cat("WOIS raster metadata:", if (x$tagged) "tagged" else "untagged", "\n")
  if (x$tagged) print(unclass(x)[setdiff(names(x), "tags")])
  invisible(x)
}

#' Test whether metadata describes dekad totals
#' @param meta A `wapor_metadata` object.
#' @return `TRUE` if its temporal unit is dekad, otherwise `FALSE`.
#' @export
#' @examples
#' wapor_is_dekad_total(wapor_read_metadata(terra::rast(nrows = 2, ncols = 2)))
wapor_is_dekad_total <- function(meta) identical(meta$temporal_unit, "dekad")

.wois_dates <- function(x, name) {
  if (is.null(x)) return(invisible(NULL))
  if (!is.character(x) || anyNA(x) || any(!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x)) ||
      any(is.na(as.Date(x, format = "%Y-%m-%d"))) ||
      any(format(as.Date(x, format = "%Y-%m-%d"), "%Y-%m-%d") != x)) {
    stop(name, " must contain ISO dates (YYYY-MM-DD)", call. = FALSE)
  }
}

#' Add WOIS tags to a raster
#'
#' Adds dataset and band metadata in memory. Write the returned raster using
#' `terra::writeRaster()` to persist it. Values and scale are not modified.
#' @param x A `terra::SpatRaster`.
#' @param content Either `"variable"` or `"indicator"`.
#' @param variable,indicator Identifier appropriate to `content`.
#' @param units Canonical WOIS unit string.
#' @param temporal_unit Canonical temporal basis.
#' @param unit_conversion Optional description of a time-basis conversion.
#' @param source,source_units,source_scale Optional source and original units and scale.
#' @param start_date,end_date Optional ISO dates covering the raster.
#' @param band_start_dates,band_end_dates Optional ISO dates, one per layer.
#' @param band_number_of_days Optional integer day counts, one per layer.
#' @param run_id Optional run identifier.
#' @param scale_applied Whether the scale factor has already been applied.
#' @return The modified `SpatRaster`.
#' @export
#' @examples
#' r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
#' r <- wapor_write_wois_tags(r, variable = "AETI", units = "mm/day",
#'                            temporal_unit = "day")
wapor_write_wois_tags <- function(x, content = c("variable", "indicator"), variable = NULL,
    indicator = NULL, units, temporal_unit, unit_conversion = NULL, source = NULL,
    source_units = NULL, source_scale = NULL, start_date = NULL, end_date = NULL,
    band_start_dates = NULL, band_end_dates = NULL, band_number_of_days = NULL,
    run_id = NULL, scale_applied = TRUE) {
  if (!inherits(x, "SpatRaster")) stop("x must be a SpatRaster", call. = FALSE)
  content <- match.arg(content)
  valid_id <- function(id) is.character(id) && length(id) == 1L && !is.na(id) && nzchar(id)
  if ((content == "variable" && (!valid_id(variable) || !is.null(indicator))) ||
      (content == "indicator" && (!valid_id(indicator) || !is.null(variable)))) {
    stop("Provide exactly the identifier matching content", call. = FALSE)
  }
  norm <- wapor_normalise_units(units, temporal_unit)
  if (!identical(units, norm$units) || is.null(temporal_unit)) {
    stop("units and temporal_unit must be canonical", call. = FALSE)
  }
  if (!is.logical(scale_applied) || length(scale_applied) != 1L || is.na(scale_applied)) {
    stop("scale_applied must be TRUE or FALSE", call. = FALSE)
  }
  if (!is.null(source_scale) && (!is.numeric(source_scale) || length(source_scale) != 1L ||
      !is.finite(source_scale))) stop("source_scale must be finite numeric", call. = FALSE)
  for (v in c("start_date", "end_date")) {
    value <- get(v)
    if (!is.null(value) && length(value) != 1L) stop(v, " must be scalar", call. = FALSE)
    .wois_dates(value, v)
  }
  for (v in c("band_start_dates", "band_end_dates", "band_number_of_days")) {
    value <- get(v)
    if (!is.null(value) && length(value) != terra::nlyr(x)) {
      stop(v, " must have one value per layer", call. = FALSE)
    }
  }
  .wois_dates(band_start_dates, "band_start_dates")
  .wois_dates(band_end_dates, "band_end_dates")
  if (!is.null(band_number_of_days) && (!is.numeric(band_number_of_days) ||
      anyNA(band_number_of_days) || any(!is.finite(band_number_of_days)) ||
      any(band_number_of_days <= 0 | band_number_of_days != floor(band_number_of_days)))) {
    stop("band_number_of_days must contain positive integers", call. = FALSE)
  }
  fields <- list(WOIS_VERSION = "1", PRODUCER = "rwapor",
    PRODUCER_VERSION = as.character(utils::packageVersion("Rwapor")), CONTENT = content,
    VARIABLE = variable, INDICATOR = indicator, UNITS = units, TEMPORAL_UNIT = temporal_unit,
    UNIT_CONVERSION = unit_conversion, SCALE_APPLIED = if (scale_applied) "YES" else "NO",
    SOURCE = source, SOURCE_UNITS = source_units, SOURCE_SCALE = source_scale,
    START_DATE = start_date, END_DATE = end_date,
    BAND_START_DATES = if (!is.null(band_start_dates)) paste(band_start_dates, collapse = ","),
    BAND_END_DATES = if (!is.null(band_end_dates)) paste(band_end_dates, collapse = ","),
    BAND_NUMBER_OF_DAYS = if (!is.null(band_number_of_days))
      paste(band_number_of_days, collapse = ","), RUN_ID = run_id,
    CREATED = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  fields <- fields[!vapply(fields, is.null, logical(1))]
  terra::metags(x) <- vapply(fields, as.character, character(1))
  terra::units(x) <- rep(units, terra::nlyr(x))
  if (!is.null(band_start_dates)) terra::time(x) <- as.Date(band_start_dates)
  for (i in seq_len(terra::nlyr(x))) {
    layer_tags <- c(UNITS = units)
    if (!is.null(band_start_dates)) layer_tags <- c(layer_tags, START_DATE = band_start_dates[i])
    if (!is.null(band_end_dates)) layer_tags <- c(layer_tags, END_DATE = band_end_dates[i])
    if (!is.null(band_number_of_days)) {
      layer_tags <- c(layer_tags, NUMBER_OF_DAYS = as.character(band_number_of_days[i]))
    }
    terra::metags(x, layer = i) <- layer_tags
  }
  x
}
