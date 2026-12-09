#' Null-Coalescing Helper
#'
#' @param x Primary value.
#' @param y Fallback value.
#' @return `x` when it is neither `NULL` nor zero-length, otherwise `y`.
#'   The zero-length check matters for values round-tripped through
#'   `jsonlite`: a `NULL` list element written with `write_json()` and read
#'   back with `fromJSON()` becomes an empty (non-`NULL`) list, not `NULL`.
#' @keywords internal
#' @noRd
`%||%` <- function(x, y) {
  if (is.null(x) || length(x) == 0) y else x
}

#' Load the Rwapor Agent Skills Reference
#'
#' Returns the path to (or content of) the canonical agent skills markdown file
#' that describes available workflows, data sources, and preprocessing steps for
#' the Rwapor package. Intended for use with AI coding assistants (e.g., Claude
#' Code, GitHub Copilot) — load this text into the assistant's context to enable
#' package-aware suggestions.
#'
#' @param as_text Logical. If `TRUE` (default), returns the file content as a
#'   single character string. If `FALSE`, returns only the file path.
#'
#' @return Character. The full markdown text (`as_text = TRUE`) or the file
#'   path (`as_text = FALSE`).
#'
#' @section AI assistant usage:
#' Pass the returned text as context to an LLM:
#' ```r
#' skills_text <- wapor_agent_skills()
#' # paste skills_text into your AI assistant's context window
#' ```
#'
#' @examples
#' # Get path (e.g., to pass to an LLM context loader)
#' path <- wapor_agent_skills(as_text = FALSE)
#'
#' # Read content directly
#' skills_text <- wapor_agent_skills()
#' cat(substr(skills_text, 1, 300))
#'
#' @export
wapor_agent_skills <- function(as_text = TRUE) {
  path <- system.file("agent_skills", "RWAPOR_AGENT_SKILLS.md", package = "Rwapor")
  if (!nzchar(path)) stop("Agent skills file not found. Reinstall the package.")
  if (!as_text) return(path)
  paste(readLines(path, warn = FALSE), collapse = "\n")
}

#' Parse Region Argument
#'
#' Parses various region input formats into a standardized structure
#' for use in other package functions.
#'
#' @param region One of:
#'   * Character path to a vector file (shapefile, GeoJSON, GeoPackage, etc.)
#'   * Character L3 region code (3 uppercase letters, e.g., "AWA")
#'   * Numeric vector of length 4 representing bounding box: `c(xmin, ymin, xmax, ymax)` in WGS84 (EPSG:4326)
#'
#' @return A list with components:
#'   * `type`: One of "l3_code", "vector", or "bbox"
#'   * `value`: The parsed region object (character code, sf object, or st_bbox)
#'
#' @export
#'
#' @importFrom sf st_read st_bbox st_crs st_transform
#'
#' @examples
#' # Parse a bounding box (xmin, ymin, xmax, ymax)
#' region_info <- wapor_parse_region(c(35.0, 33.0, 36.0, 34.0))
#' region_info$type
#' # [1] "bbox"
#'
#' # Parse an L3 region code
#' region_info <- wapor_parse_region("AWA")
#' region_info$type
#' # [1] "l3_code"
#'
#' \dontrun{
#' # Parse a shapefile
#' region_info <- wapor_parse_region("path/to/region.shp")
#' region_info$type
#' # [1] "vector"
#' }
wapor_parse_region <- function(region) {
  if (is.null(region)) {
    stop("'region' cannot be NULL", call. = FALSE)
  }

  if (inherits(region, c("sf", "sfc", "Spatial"))) {
    if (inherits(region, "Spatial")) {
      region <- sf::st_as_sf(region)
    }
    if (nrow(region) == 0) {
      stop("Vector object contains no features", call. = FALSE)
    }
    return(list(type = "vector", value = region))
  }

  if (is.character(region)) {
    if (length(region) != 1) {
      stop("'region' must be a single character string when providing a file path or L3 code", call. = FALSE)
    }

    # Check if it's an L3 code (3 uppercase letters)
    if (nchar(region) == 3 && toupper(region) == region && grepl("^[A-Z]{3}$", region)) {
      return(list(type = "l3_code", value = region))
    } else if (file.exists(region)) {
      # Check if it's a raster or vector
      is_raster <- grepl("\\.(tif|tiff|grd|nc)$", region, ignore.case = TRUE)
      
      if (is_raster) {
        # Raster file - extract extent
        r <- tryCatch({
          terra::rast(region)
        }, error = function(e) stop(sprintf("Failed to read raster file '%s': %s", region, e$message), call. = FALSE))
        
        # Get WGS84 bbox
        r_ext <- terra::ext(r)
        r_crs <- terra::crs(r)
        
        if (!nzchar(r_crs)) {
           # Fallback for missing CRS: assume geographic if values look correct
           if (r_ext$xmin >= -180 && r_ext$xmax <= 180 && r_ext$ymin >= -90 && r_ext$ymax <= 90) {
             r_crs <- "EPSG:4326"
           } else {
             stop(sprintf("Raster file '%s' has no CRS and coordinates don't look geographic.", region), call. = FALSE)
           }
        }
        
        p <- terra::as.polygons(r_ext, crs = r_crs)
        # Clear NA attributes to prevent "row names contain missing values" error
        terra::values(p) <- NULL
        p4326 <- wapor_safe_project(p, 4326)
        ext_4326 <- terra::ext(p4326)
        
        # Simple named numeric vector returned as bbox
        bb <- sf::st_bbox(c(xmin = as.numeric(ext_4326$xmin), 
                           ymin = as.numeric(ext_4326$ymin), 
                           xmax = as.numeric(ext_4326$xmax), 
                           ymax = as.numeric(ext_4326$ymax)), crs = 4326)
        
        return(list(type = "bbox", value = bb))
        
      } else {
        # Assume Vector file
        vect <- tryCatch({
          sf::st_read(region, quiet = TRUE)
        }, error = function(e) {
          stop(
            sprintf("Failed to read vector file '%s': %s", region, e$message),
            call. = FALSE
          )
        })

        if (nrow(vect) == 0) {
          stop(sprintf("Vector file '%s' contains no features", region), call. = FALSE)
        }

        return(list(type = "vector", value = vect))
      }
    } else {
      stop(
        sprintf("Region '%s' is neither a valid file path nor a 3-letter L3 code", region),
        call. = FALSE
      )
    }
  } else if (is.numeric(region)) {
    if (length(region) != 4) {
      stop("Numeric 'region' must have exactly 4 elements: c(xmin, ymin, xmax, ymax)", call. = FALSE)
    }

    # Validate bounding box values
    xmin <- region[1]
    ymin <- region[2]
    xmax <- region[3]
    ymax <- region[4]

    if (xmin >= xmax) {
      stop("Invalid bounding box: xmin must be less than xmax", call. = FALSE)
    }
    if (ymin >= ymax) {
      stop("Invalid bounding box: ymin must be less than ymax", call. = FALSE)
    }
    if (xmin < -180 || xmax > 180) {
      stop("Invalid bounding box: longitude must be between -180 and 180", call. = FALSE)
    }
    if (ymin < -90 || ymax > 90) {
      stop("Invalid bounding box: latitude must be between -90 and 90", call. = FALSE)
    }

    bb <- sf::st_bbox(c(xmin = xmin, ymin = ymin, xmax = xmax, ymax = ymax), crs = 4326)
    return(list(type = "bbox", value = bb))
  } else {
    stop(
      sprintf("Invalid 'region' type '%s'. Expected character (file path or L3 code) or numeric (bounding box)", class(region)[1]),
      call. = FALSE
    )
  }
}

#' Calculate Conversion Factor for Temporal Units
#'
#' Internal helper function to calculate the conversion factor between
#' different temporal units.
#'
#' @param source_time Source temporal unit ("day", "dekad", "month", "year")
#' @param target_unit Target temporal unit ("day", "dekad", "month", "year")
#' @param num_days Number of days in the source period
#' @param days_in_month Number of days in the month
#'
#' @return Numeric conversion factor
#'
#' @keywords internal
#' @noRd
calculate_conversion_factor <- function(source_time, target_unit, num_days, days_in_month, days_in_year = NULL) {
  if (source_time == target_unit) {
    return(1)
  }

  # Use actual year length when available, otherwise default to 365
  yr_days <- if (!is.null(days_in_year)) days_in_year else 365L
  yr_dekads <- yr_days / num_days  # approximate dekads in year

  # Conversion matrix logic
  factor <- switch(
    source_time,
    "day" = switch(
      target_unit,
      "day" = 1,
      "dekad" = num_days,
      "month" = days_in_month,
      "year" = yr_days,
      stop(sprintf("Unknown target unit: %s", target_unit), call. = FALSE)
    ),
    "dekad" = switch(
      target_unit,
      "day" = 1 / num_days,
      "dekad" = 1,
      # Rate-preserving: a dekad is 8-11 days, so a month is days_in_month /
      # num_days dekad-equivalents, not a flat 3.
      "month" = days_in_month / num_days,
      "year" = yr_days / num_days,
      stop(sprintf("Unknown target unit: %s", target_unit), call. = FALSE)
    ),
    "month" = switch(
      target_unit,
      "day" = 1 / days_in_month,
      # `num_days` is the SOURCE period length here (the month), so it cannot give
      # the target dekad's length. A WaPOR month always has exactly three dekads,
      # so the mean dekad of the month is one third of the monthly total.
      "dekad" = 1 / 3,
      "month" = 1,
      "year" = 12,
      stop(sprintf("Unknown target unit: %s", target_unit), call. = FALSE)
    ),
    "year" = switch(
      target_unit,
      "day" = 1 / yr_days,
      # A year has 36 dekads (12 months x 3); `num_days` is the source (year)
      # length so it cannot be used for the target dekad.
      "dekad" = 1 / 36,
      "month" = 1 / 12,
      "year" = 1,
      stop(sprintf("Unknown target unit: %s", target_unit), call. = FALSE)
    ),
    stop(sprintf("Unknown source unit: %s", source_time), call. = FALSE)
  )

  return(factor)
}

#' Extract the Temporal Unit Encoded in Metadata Units
#'
#' @param units Character scalar such as `"mm/day"` or `"kg/ha"`.
#' @return One of `"day"`, `"dekad"`, `"month"`, `"year"`, or `NULL`.
#' @keywords internal
#' @noRd
extract_temporal_unit <- function(units) {
  if (!is.character(units) || length(units) != 1 || is.na(units)) {
    return(NULL)
  }

  match <- regexec("/(day|dekad|month|year)$", units)
  parts <- regmatches(units, match)[[1]]
  if (length(parts) < 2) {
    return(NULL)
  }

  parts[2]
}

#' Resolve Default Temporal Unit Conversion for Raster Outputs
#'
#' @param variable Character variable code.
#' @param unit_conversion User-supplied conversion or `NULL`.
#' @return Character conversion code.
#' @keywords internal
#' @noRd
resolve_output_unit_conversion <- function(variable, unit_conversion = NULL) {
  if (!is.null(unit_conversion)) {
    valid_public_modes <- c("none", "unit_conversion")
    if (!unit_conversion %in% valid_public_modes) {
      stop(
        sprintf(
          "'unit_conversion' must be one of: %s",
          paste(c("none", "unit_conversion"), collapse = ", ")
        ),
        call. = FALSE
      )
    }
    if (identical(unit_conversion, "none")) {
      return("none")
    }
  }

  parts <- strsplit(variable, "-", fixed = TRUE)[[1]]
  tres <- parts[length(parts)]
  meta <- wapor_variable_metadata(variable)
  unit_time <- extract_temporal_unit(meta$units %||% NA_character_)

  if (identical(tres, "D") && identical(unit_time, "day")) {
    return("dekad")
  }

  "none"
}

#' Determine the Seasonal Aggregation Rule for a Variable
#'
#' @param variable Character variable code.
#' @return Either `"weighted_sum"` or `"weighted_mean"`.
#' @keywords internal
#' @noRd
get_seasonal_aggregation_rule <- function(variable) {
  parts <- strsplit(variable, "-", fixed = TRUE)[[1]]
  tres <- parts[length(parts)]
  meta <- wapor_variable_metadata(variable)
  unit_time <- extract_temporal_unit(meta$units %||% NA_character_)

  if (tres %in% c("D", "E") && is.null(unit_time)) {
    return("weighted_mean")
  }

  "weighted_sum"
}

#' Check Whether a Variable Can Be Seasonally Summed
#'
#' A seasonal sum is meaningful only for products whose source values represent
#' accumulations. State and rate products (for example root-zone soil moisture)
#' use the package's weighted-mean seasonal rule and cannot be explicitly
#' summed.
#'
#' @param variable Character vector of WaPOR or AgERA5 variable codes.
#' @return A logical vector, `TRUE` for variables that can be seasonally summed.
#' @export
wapor_is_seasonally_summable <- function(variable) {
  if (!is.character(variable) || anyNA(variable) || any(!nzchar(variable))) {
    stop("'variable' must be a non-missing character vector of variable codes.", call. = FALSE)
  }

  vapply(variable, function(x) {
    identical(get_seasonal_aggregation_rule(x), "weighted_sum")
  }, logical(1))
}

#' Get Available Seasonal Summary Options
#'
#' Returns the seasonal summary choices that are valid for every supplied
#' variable. A weighted sum is available only when all variables represent
#' accumulations; equal-step summaries are always available.
#'
#' @param variable Character vector of WaPOR or AgERA5 variable codes.
#' @return A list containing named `choices` suitable for a user interface and
#'   `non_summable`, the supplied variables that cannot be seasonally summed.
#' @export
wapor_seasonal_summary_options <- function(variable) {
  summable <- wapor_is_seasonally_summable(variable)
  non_summable <- variable[!summable]
  choices <- c("Automatic (variable-aware)" = "")

  if (length(non_summable) == 0) {
    choices <- c(choices, "Weighted sum" = "sum")
  }

  list(
    choices = c(
      choices,
      "Mean" = "mean",
      "Standard deviation" = "std",
      "Minimum" = "min",
      "Maximum" = "max",
      "Median" = "median"
    ),
    non_summable = unname(non_summable)
  )
}

#' Resolve a Seasonal Summary Function
#'
#' @param variable Character variable code.
#' @param fun Optional seasonal summary function.
#' @return A list describing the requested aggregation semantics.
#' @keywords internal
#' @noRd
resolve_seasonal_summary_function <- function(variable, fun = NULL) {
  allowed <- c("sum", "mean", "std", "min", "max", "median")

  if (!is.null(fun) &&
      (!is.character(fun) || length(fun) != 1L || is.na(fun) || !(fun %in% allowed))) {
    stop(
      sprintf("'fun' must be NULL or one of: %s.", paste(sprintf("'%s'", allowed), collapse = ", ")),
      call. = FALSE
    )
  }

  if (identical(fun, "sum") && !wapor_is_seasonally_summable(variable)) {
    stop(
      sprintf(
        "Variable '%s' is a state or rate product and cannot be seasonally summed. Use NULL, 'mean', 'std', 'min', 'max', or 'median'.",
        variable
      ),
      call. = FALSE
    )
  }

  if (is.null(fun)) {
    aggregation_rule <- get_seasonal_aggregation_rule(variable)
    return(list(
      fun = if (identical(aggregation_rule, "weighted_mean")) "mean" else "sum",
      aggregation_rule = aggregation_rule,
      weighted = TRUE,
      explicit = FALSE
    ))
  }

  list(
    fun = fun,
    aggregation_rule = if (identical(fun, "sum")) "weighted_sum" else fun,
    weighted = identical(fun, "sum"),
    explicit = TRUE
  )
}

#' Summarize Equal-Step Seasonal Values
#'
#' @param values Numeric vector of source-layer values.
#' @param fun Character summary function returned by
#'   `resolve_seasonal_summary_function()`.
#' @return A scalar summary, or `NA_real_` when there are insufficient values.
#' @keywords internal
#' @noRd
summarize_equal_step_seasonal_values <- function(values, fun) {
  values <- values[!is.na(values)]
  if (length(values) == 0) return(NA_real_)

  switch(
    fun,
    mean = mean(values),
    std = if (length(values) < 2L) NA_real_ else stats::sd(values),
    min = min(values),
    max = max(values),
    median = stats::median(values),
    stop(sprintf("Unsupported equal-step seasonal function: %s", fun), call. = FALSE)
  )
}

#' Compute Seasonal Multipliers for Planned Raster Slices
#'
#' @param variable Character variable code for the slices being downloaded.
#' @param plan_rows Data frame rows from `wapor_plan_time_slices()`.
#' @param aggregation_rule Seasonal aggregation rule for the requested variable.
#' @return Numeric vector of per-layer multipliers.
#' @keywords internal
#' @noRd
get_seasonal_multiplier_values <- function(variable, plan_rows, aggregation_rule = get_seasonal_aggregation_rule(variable)) {
  if (!is.data.frame(plan_rows) || nrow(plan_rows) == 0) {
    return(numeric(0))
  }

  if (identical(aggregation_rule, "weighted_mean")) {
    return(plan_rows$overlap_days)
  }

  parts <- strsplit(variable, "-", fixed = TRUE)[[1]]
  tres <- parts[length(parts)]
  meta <- wapor_variable_metadata(variable)
  unit_time <- extract_temporal_unit(meta$units %||% NA_character_)

  if (tres %in% c("D", "E") && identical(unit_time, "day")) {
    return(plan_rows$overlap_days)
  }

  plan_rows$weight
}

# Files already reported as having neither WOIS tags nor units (one warning per session).
.wapor_unitless_warned <- new.env(parent = emptyenv())

# Policy for rasters with neither WOIS tags nor units: "error" (default), "warn"
# (assume daily rates and warn once per file) or "assume_daily" (silent).
# The legacy option rwapor.warn_unitless = FALSE maps to "assume_daily".
.wapor_unitless_policy <- function() {
  policy <- getOption("rwapor.unitless_policy", NULL)
  if (is.null(policy)) {
    legacy <- getOption("rwapor.warn_unitless", NULL)
    policy <- if (is.null(legacy)) "error" else if (isFALSE(legacy)) "assume_daily" else "warn"
  }
  if (!is.character(policy) || length(policy) != 1L ||
      !policy %in% c("error", "warn", "assume_daily")) {
    stop("option rwapor.unitless_policy must be one of: error, warn, assume_daily",
         call. = FALSE)
  }
  policy
}

#' Full length in days of the standard dekad that starts on `key`
#'
#' D1 and D2 are 10 days; D3 runs to the end of the month (8-11 days). `key` is
#' the unclipped dekad start, so this is independent of any analysis window.
#' @keywords internal
#' @noRd
.wapor_full_dekad_days <- function(key) {
  key <- as.Date(key)
  day <- as.integer(format(key, "%d"))
  ifelse(day <= 20L, 10L, as.integer(lubridate::days_in_month(key)) - 20L)
}

#' Compute Analysis Multipliers for Time-Slice Rasters
#'
#' @param variable Character variable code for the loaded raster stack.
#' @param period_table Data frame with one row per loaded layer and an `n_days`
#'   column describing each time slice.
#' @param paths Optional local file paths, one per row of `period_table`. A
#'   file whose units say it was saved with a temporal conversion (for example
#'   `"mm/dekad"` from `wapor_map()`'s default) gets the inverse factor, so every
#'   layer still contributes its dekad total exactly once.
#' @return Numeric vector of per-layer multipliers.
#' @keywords internal
#' @noRd
get_analysis_layer_multipliers <- function(variable, period_table, paths = NULL) {
  if (!is.data.frame(period_table) || nrow(period_table) == 0) {
    return(numeric(0))
  }

  parts <- strsplit(variable, "-", fixed = TRUE)[[1]]
  tres <- parts[length(parts)]
  meta <- wapor_variable_metadata(variable)
  unit_time <- extract_temporal_unit(meta$units %||% NA_character_)

  if (!(identical(tres, "D") && identical(unit_time, "day"))) {
    return(rep(1, nrow(period_table)))
  }
  n_days <- period_table$n_days
  if (is.null(paths)) return(n_days)
  if (length(paths) != nrow(period_table)) {
    stop("'paths' must have one file per row of 'period_table'.", call. = FALSE)
  }

  # A file saved as mm/dekad (or /month, /year) was multiplied by
  # calculate_conversion_factor("day", unit, ...); divide it back out.
  starts <- as.Date(period_table$dekad_key)
  warned_unitless <- FALSE
  vapply(seq_along(paths), function(i) {
    metadata <- tryCatch(wapor_read_metadata(paths[i]), error = function(e) {
      warning("Could not read tags for '", paths[i], "': ", conditionMessage(e),
              call. = FALSE)
      NULL
    })
    if (!is.null(metadata) && isTRUE(metadata$tagged)) {
      file_time <- metadata$temporal_unit
      if (identical(file_time, "day")) return(n_days[i])
      # A dekad-total file holds the FULL dekad. When the analysis window clips this
      # dekad (n_days < full length) only the clipped share of it may contribute,
      # because the season weight is expressed against the clipped length.
      if (identical(file_time, "dekad")) return(n_days[i] / .wapor_full_dekad_days(starts[i]))
      if (!is.null(file_time) && file_time %in% c("season", "none")) {
        stop("Raster '", paths[i], "' has temporal unit '", file_time,
             "', which is not a valid time-slice input.", call. = FALSE)
      }
      if (!is.null(file_time) && file_time %in% c("month", "year")) {
        saved_factor <- calculate_conversion_factor(
          "day", file_time, n_days[i], lubridate::days_in_month(starts[i]),
          days_in_year = if (lubridate::leap_year(starts[i])) 366L else 365L
        )
        return(n_days[i] / saved_factor)
      }
    }
    file_units <- tryCatch(terra::units(terra::rast(paths[i]))[1], error = function(e) NA_character_)
    if (!is.null(metadata) && !isTRUE(metadata$tagged) &&
        (is.na(file_units) || !nzchar(file_units)) && !warned_unitless) {
      policy <- .wapor_unitless_policy()
      if (identical(policy, "error")) {
        stop("No WOIS tags or units for '", paths[i], "'. Daily rates cannot be ",
             "assumed safely: per-dekad totals would be about 10x too high if the ",
             "raster is not mm/day. Tag the file with wapor_write_wois_tags(), set ",
             "terra::units(), or opt in with ",
             "options(rwapor.unitless_policy = \"assume_daily\").", call. = FALSE)
      }
      if (identical(policy, "warn")) {
        path_key <- normalizePath(paths[i], winslash = "/", mustWork = FALSE)
        # Warn once per file per R session: the same unitless input is re-read many times.
        if (!isTRUE(.wapor_unitless_warned[[path_key]])) {
          warning("No tags or units for '", paths[i], "'; daily rates are assumed. ",
                  "Per-dekad totals would be about 10x too high.", call. = FALSE)
          assign(path_key, TRUE, envir = .wapor_unitless_warned)
        }
        warned_unitless <<- TRUE
      }
    }
    file_time <- extract_temporal_unit(file_units)
    if (is.null(file_time) || identical(file_time, "day")) return(n_days[i])
    if (identical(file_time, "dekad")) return(n_days[i] / .wapor_full_dekad_days(starts[i]))
    saved_factor <- calculate_conversion_factor(
      "day", file_time, n_days[i], lubridate::days_in_month(starts[i]),
      days_in_year = if (lubridate::leap_year(starts[i])) 366L else 365L
    )
    n_days[i] / saved_factor
  }, numeric(1))
}

#' Resolve Units for Seasonal Outputs
#'
#' @param variable Character variable code.
#' @param aggregation_rule Seasonal aggregation rule.
#' @return Character units string for the seasonal result.
#' @keywords internal
#' @noRd
get_seasonal_output_units <- function(variable, aggregation_rule = get_seasonal_aggregation_rule(variable)) {
  meta <- wapor_variable_metadata(variable)
  if (is.null(meta) || is.null(meta$units)) {
    return(NULL)
  }

  result_units <- if (identical(aggregation_rule, "weighted_sum")) {
    sub("/(day|dekad|month|year)$", "", meta$units)
  } else {
    meta$units
  }
  
  # Handle temperature conversion (Kelvin to Celsius)
  if (grepl("^AGERA5-(TMIN|TMAX)-", variable, ignore.case = FALSE)) {
    result_units <- sub("^K$", "degC", result_units)
  }
  
  result_units
}

# Base-R date helpers. lubridate::ymd() costs about 5 ms per call, which made
# wapor_date_info() take ~35 ms per URL (35 s for a 1000-layer series).
.wapor_ymd <- function(x) as.Date(x, format = "%Y-%m-%d", tz = "UTC")

.wapor_days_in_month <- function(date_string) {
  d <- .wapor_ymd(date_string)
  if (is.na(d)) return(NA_integer_)
  first <- as.Date(format(d, "%Y-%m-01"), tz = "UTC")
  nxt <- seq(first, by = "month", length.out = 2L)[2L]
  as.integer(format(nxt - 1L, "%d"))
}


#' Extract Date Information from URL
#'
#' Parses WaPOR or AgERA5 raster filenames to extract date information
#' including start date, end date, and period duration.
#'
#' @param url Character. Resource URL or filename containing date information.
#' @param tres Character. Temporal resolution code:
#'   * "D" = Dekadal (10-day periods)
#'   * "M" = Monthly
#'   * "A" = Annual
#'   * "E" = Daily
#'
#' @return A list with components:
#'   * `start_date`: Character date string in "YYYY-MM-DD" format
#'   * `end_date`: Character date string in "YYYY-MM-DD" format
#'   * `number_of_days`: Integer number of days in the period
#'
#' @export
#'
#' @importFrom lubridate days_in_month ymd
#'
#' @examples
#' # Parse dekadal data URL (WaPOR format: WAPOR-3.L1-AETI-D.YYYY-MM-DX.tif)
#' date_info <- wapor_date_info(
#'   "https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-D/WAPOR-3.L1-AETI-D.2023-01-D1.tif",
#'   tres = "D"
#' )
#' date_info$start_date
#' # [1] "2023-01-01"
#' date_info$number_of_days
#' # [1] 10
#'
#' # Parse monthly data URL (WaPOR format: WAPOR-3.L1-AETI-M.YYYY-MM.tif)
#' date_info <- wapor_date_info(
#'   "https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-M/WAPOR-3.L1-AETI-M.2023-06.tif",
#'   tres = "M"
#' )
#' date_info$start_date
#' # [1] "2023-06-01"
wapor_date_info <- function(url, tres) {
  # Input validation
  if (!is.character(url) || length(url) != 1) {
    stop("'url' must be a single character string", call. = FALSE)
  }
  if (!is.character(tres) || length(tres) != 1) {
    stop("'tres' must be a single character string", call. = FALSE)
  }
  if (!tres %in% c("D", "M", "A", "E")) {
    stop(
      sprintf("Invalid temporal resolution '%s'. Must be one of: D, M, A, E", tres),
      call. = FALSE
    )
  }

  filename <- basename(url)
  base <- tools::file_path_sans_ext(filename)

  # WaPOR URL format: WAPOR-3.L1-AETI-D.2018-01-D1.tif
  # The date component is the last dot-separated part before extension
  # Split by "." first to isolate the date component
  dot_parts <- strsplit(base, "\\.")[[1]]
  date_component <- dot_parts[length(dot_parts)]

  # Now split the date component by "-"
  parts <- strsplit(date_component, "-")[[1]]

  if (tres == "D") {
    # Dekadal format: YYYY-MM-DX (e.g., 2018-01-D1) or YYYYMMDD (e.g., 20180101)
    if (length(parts) < 3) {
      if (nchar(date_component) == 8 && grepl("^\\d{8}$", date_component)) {
        year_str <- substr(date_component, 1, 4)
        month_str <- substr(date_component, 5, 6)
        day_val <- as.numeric(substr(date_component, 7, 8))
        start_day <- sprintf("%02d", day_val)
        start_date <- paste(year_str, month_str, start_day, sep = "-")
        # Map back to D1/D2/D3 for consistency
        dekad_str <- if (day_val <= 10) "D1" else if (day_val <= 20) "D2" else "D3"
      } else {
        stop(sprintf("Cannot parse date from URL for Dekadal data: %s", filename), call. = FALSE)
      }
    } else {
      year_str <- parts[1]
      month_str <- parts[2]
      dekad_str <- parts[3]
      
      dekad_map <- list("D1" = "01", "D2" = "11", "D3" = "21",
                        "1" = "01", "2" = "11", "3" = "21")
      
      if (!dekad_str %in% names(dekad_map)) {
        stop(sprintf("Unknown dekad format: %s", dekad_str), call. = FALSE)
      }
      
      start_day <- dekad_map[[dekad_str]]
      start_date <- paste(year_str, month_str, start_day, sep = "-")
    }

    # Calculate end date based on dekad
    if (dekad_str %in% c("D1", "1")) {
      end_date <- paste(year_str, month_str, "10", sep = "-")
    } else if (dekad_str %in% c("D2", "2")) {
      end_date <- paste(year_str, month_str, "20", sep = "-")
    } else {
      # Third dekad ends on last day of month
      end_day <- .wapor_days_in_month(start_date)
      end_date <- paste(year_str, month_str, end_day, sep = "-")
    }

  } else if (tres == "M") {
    # Monthly format: YYYY-MM (e.g., 2018-01)
    if (length(parts) < 2) {
      stop(sprintf("Cannot parse date from URL for Monthly data: %s", filename), call. = FALSE)
    }
    year_str <- parts[1]
    month_str <- parts[2]
    start_date <- paste(year_str, month_str, "01", sep = "-")
    end_date <- paste(year_str, month_str, .wapor_days_in_month(start_date), sep = "-")

  } else if (tres == "A") {
    # Annual format: YYYY (e.g., 2018)
    year_str <- parts[1]
    start_date <- paste(year_str, "01", "01", sep = "-")
    end_date <- paste(year_str, "12", "31", sep = "-")

  } else if (tres == "E") {
    # Daily format: YYYY-MM-DD (e.g., 2018-01-15)
    if (length(parts) < 3) {
      stop(sprintf("Cannot parse date from URL for Daily data: %s", filename), call. = FALSE)
    }
    year_str <- parts[1]
    month_str <- parts[2]
    day_str <- parts[3]
    start_date <- paste(year_str, month_str, day_str, sep = "-")
    end_date <- start_date
  }

  # Validate parsed dates
  start_dt <- .wapor_ymd(start_date)
  end_dt <- .wapor_ymd(end_date)

  ndays <- as.numeric(difftime(end_dt, start_dt, units = "days")) + 1

  return(list(
    start_date = start_date,
    end_date = end_date,
    number_of_days = ndays,
    raw_date = date_component
  ))
}


#' Safe Terra Projection Wrapper
#'
#' Eliminates PROJ database collisions on some Windows environments
#' when projecting between WGS84 and UTM.
#'
#' @param x SpatVector or SpatRaster
#' @param y target CRS
#' @return SpatVector or SpatRaster
#' @export
wapor_safe_project <- function(x, y) {
  y_crs <- y
  if (is.character(y) && grepl("ID\\[\"EPSG\"", y)) {
    m <- regmatches(y, regexpr("ID\\[\"EPSG\",\\s*([0-9]+)\\]\\]$", y))
    if (length(m) > 0) {
      epsg_num <- gsub("[^0-9]", "", m)
      y_crs <- as.integer(epsg_num)
    }
  }

  if (inherits(x, "SpatVector")) {
    x_sf <- sf::st_as_sf(x)
  } else {
    x_sf <- x
  }
  
  res_sf <- tryCatch(suppressWarnings(sf::st_transform(x_sf, y_crs)), error=function(e) {
      stop(sprintf("wapor_safe_project sf projection failed: %s", e$message), call. = FALSE)
  })
  
  if (inherits(x, "SpatVector")) {
    return(suppressWarnings(terra::vect(res_sf)))
  }
  return(res_sf)
}

#' Get Path to Persistent L3 Extent Cache
#'
#' Returns the path to the RDS file where L3 region extents are cached
#' persistently across sessions.
#'
#' @return Character. Path to the cache RDS file.
#' @keywords internal
#' @noRd
get_l3_cache_path <- function() {
  cache_dir <- tools::R_user_dir("Rwapor", which = "cache")
  if (!dir.exists(cache_dir)) {
    dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)
  }
  file.path(cache_dir, "l3_extents.rds")
}

#' Load Persistent L3 Extent Cache
#'
#' Reads the cached L3 extents from disk. Returns an empty named list
#' if no cache exists.
#'
#' @return A named list of extent vectors (xmin, ymin, xmax, ymax) keyed by region code.
#' @keywords internal
#' @noRd
load_l3_extent_cache <- function() {
  path <- get_l3_cache_path()
  if (file.exists(path)) {
    tryCatch(readRDS(path), error = function(e) list())
  } else {
    list()
  }
}

#' Save Persistent L3 Extent Cache
#'
#' @param cache Named list of extent vectors.
#' @keywords internal
#' @noRd
save_l3_extent_cache <- function(cache) {
  path <- get_l3_cache_path()
  tryCatch(saveRDS(cache, path), error = function(e) {
    warning("Could not save L3 extent cache: ", e$message, call. = FALSE)
  })
}

#' Get L3 Raster Extent (Persistently Cached)
#'
#' Fetches the extent of a remote raster and returns it as a WGS84 polygon.
#' Results are cached to disk so they persist across R sessions, eliminating
#' expensive remote raster opens on subsequent calls.
#'
#' @param url Character. Download URL for the raster.
#' @param code Character. 3-letter L3 region code used as cache key.
#' @return A SpatVector polygon in EPSG:4326, or NULL on failure.
#' @importFrom terra rast ext as.polygons crs
#' @export
wapor_l3_extent <- function(url, code) {
  # Check persistent cache first
  cache <- load_l3_extent_cache()
  if (code %in% names(cache)) {
    ext_vec <- cache[[code]]
    bb_ext <- terra::ext(ext_vec[1], ext_vec[3], ext_vec[2], ext_vec[4])
    poly <- terra::as.polygons(bb_ext, crs = "EPSG:4326")
    terra::values(poly) <- NULL  # Clear NA attributes
    return(poly)
  }

  # Fetch from remote
  vsi_url <- .wapor_resolve_remote_sources(url)[[1]]
  r <- tryCatch({
    suppressWarnings(terra::rast(vsi_url))
  }, error = function(e) NULL)
  
  if (is.null(r) || terra::nlyr(r) == 0) return(NULL)

  r_ext <- tryCatch(terra::ext(r), error = function(e) NULL)
  if (is.null(r_ext)) return(NULL)
  r_poly <- terra::as.polygons(r_ext, crs = terra::crs(r))
  terra::values(r_poly) <- NULL  # Clear NA attributes
  r_poly_4326 <- wapor_safe_project(r_poly, 4326)

  # Save to persistent cache
  ext_4326 <- terra::ext(r_poly_4326)
  cache[[code]] <- c(xmin = ext_4326$xmin, ymin = ext_4326$ymin,
                     xmax = ext_4326$xmax, ymax = ext_4326$ymax)
  save_l3_extent_cache(cache)

  r_poly_4326
}

#' Guess L3 Region from Spatial Intersection
#'
#' @param variable Character. The WaPOR variable name (e.g., L3-AETI-D)
#' @param reg_info List from wapor_parse_region()
#' @param period Date period vector
#' @return Character vector of intersecting L3 regions, or NULL
#' @importFrom terra rast ext as.polygons is.related crs project vect
#' @export
wapor_guess_region <- function(variable, reg_info, period) {
  # Temporarily suppress the warning from wapor_generate_urls
  urls <- suppressWarnings(wapor_generate_urls(variable, period = c(period[1], period[1])))

  if (length(urls) == 0) {
    urls <- suppressWarnings(wapor_generate_urls(variable, period = period))
  }

  if (length(urls) == 0) return(NULL)

  extracted_codes <- character()
  unique_urls <- character()

  # Extract distinct L3 codes from the filenames
  for (u in urls) {
    fname <- tools::file_path_sans_ext(basename(u))
    parts <- strsplit(fname, "\\.")[[1]]
    if (length(parts) >= 4) {
      code <- parts[3]
      if (!code %in% extracted_codes && nchar(code) == 3 && toupper(code) == code) {
        extracted_codes <- c(extracted_codes, code)
        unique_urls <- c(unique_urls, u)
      }
    }
  }

  if (length(unique_urls) == 0) return(NULL)

  # Build the user region polygon once (outside the loop)
  user_poly <- NULL
  if (is.null(reg_info)) {
     # No region info provided
  } else if (reg_info$type == "vector") {
    v <- suppressWarnings(terra::vect(reg_info$value))
    v_ext <- terra::ext(v)
    v_bb_poly <- terra::as.polygons(v_ext, crs = terra::crs(v))
    terra::values(v_bb_poly) <- NULL  # Clear NA attributes
    user_poly <- wapor_safe_project(v_bb_poly, 4326)
  } else if (reg_info$type == "bbox") {
    bbox <- reg_info$value
    # Ensure correct order for terra::ext
    bb_ext <- terra::ext(as.numeric(bbox[c("xmin", "xmax", "ymin", "ymax")]))
    user_poly <- terra::as.polygons(bb_ext, crs = "EPSG:4326")
    terra::values(user_poly) <- NULL  # Clear NA attributes
  }

  intersecting_codes <- character()

  for (i in seq_along(unique_urls)) {
    code <- extracted_codes[i]

    # Use persistent disk cache for L3 extents
    r_poly_4326 <- tryCatch(wapor_l3_extent(unique_urls[i], code), error = function(e) NULL)
    if (is.null(r_poly_4326)) next

    if (!is.null(user_poly) &&
        any(suppressWarnings(terra::is.related(r_poly_4326, user_poly, "intersects")))) {
      intersecting_codes <- c(intersecting_codes, code)
    }
  }

  if (length(intersecting_codes) > 0) {
    .wapor_inform(sprintf("Found intersecting L3 regions: %s", paste(intersecting_codes, collapse = ", ")))
    return(intersecting_codes)
  }

  return(NULL)
}


#' Resolve L3 coverage selection
#'
#' Converts discovered L3 region codes into an explicit caller choice. Multiple
#' matches never silently fall back to the first code.
#'
#' @param detected_codes Character vector of intersecting L3 codes.
#' @param l3_region Optional selected L3 code.
#' @param l3_mode One of `"select"` or `"mosaic_all"`.
#' @return A single code for `select`, or all detected codes for `mosaic_all`.
#' @keywords internal
#' @noRd
wapor_resolve_l3_selection <- function(detected_codes, l3_region = NULL,
                                       l3_mode = c("select", "mosaic_all")) {
  l3_mode <- match.arg(l3_mode)
  detected_codes <- sort(unique(as.character(detected_codes)))
  detected_codes <- detected_codes[grepl("^[A-Z]{3}$", detected_codes)]
  if (!length(detected_codes)) {
    stop("The AOI does not intersect an available L3 region.", call. = FALSE)
  }
  if (identical(l3_mode, "mosaic_all")) return(detected_codes)
  if (!is.null(l3_region)) {
    if (!is.character(l3_region) || length(l3_region) != 1L || !l3_region %in% detected_codes) {
      stop(sprintf("'l3_region' must be one of: %s", paste(detected_codes, collapse = ", ")), call. = FALSE)
    }
    return(l3_region)
  }
  if (length(detected_codes) == 1L) return(detected_codes)
  stop(
    sprintf(
      "The AOI intersects multiple L3 regions (%s). Supply 'l3_region' or set l3_mode = 'mosaic_all'.",
      paste(detected_codes, collapse = ", ")
    ),
    call. = FALSE
  )
}

#' Crop (and Optionally Mask) a Raster to a Parsed Region
#'
#' Internal helper that handles CRS alignment, cropping, and optional masking
#' for vector or bounding-box regions. Eliminates duplicated crop/mask logic
#' across wapor_map, wapor_ts, and seasonal_download.
#'
#' @param r SpatRaster to crop.
#' @param reg_info List from \code{wapor_parse_region()} with \code{$type} and \code{$value}.
#' @param do_mask Logical. If TRUE, also mask to vector geometry (not just crop).
#' @return Cropped (and optionally masked) SpatRaster.
#' @export
wapor_crop_to_region <- function(r, reg_info, do_mask = FALSE) {
  r_crs <- terra::crs(r)
  
  # Handle empty CRS (common if PROJ DB is misconfigured or metadata is missing)
  if (!nzchar(r_crs)) {
    ext_r <- terra::ext(r)
    # If the extent looks like geographic coordinates (decimal degrees), assume WGS84
    if (ext_r$xmin >= -180 && ext_r$xmax <= 180 && ext_r$ymin >= -90 && ext_r$ymax <= 90) {
      suppressWarnings(terra::crs(r) <- "EPSG:4326")
      r_crs <- terra::crs(r)
    }
  }
  
  has_r_crs <- nzchar(r_crs)

  if (reg_info$type == "vector") {
    vect_data <- reg_info$value
    vect_crs <- sf::st_crs(vect_data)
    if (!is.na(vect_crs) && !is.na(vect_crs$epsg) && vect_crs$epsg != 4326) {
      vect_data <- sf::st_transform(vect_data, 4326)
    }
    v <- suppressWarnings(terra::vect(vect_data))
    v_crs <- terra::crs(v)
    if (has_r_crs && nzchar(v_crs) && v_crs != r_crs) {
      v <- wapor_safe_project(v, r_crs)
    }
    r <- suppressWarnings(terra::crop(r, v, snap = "out"))
    if (do_mask) {
      r <- suppressWarnings(terra::mask(r, v, touches = TRUE))
    }
  } else if (reg_info$type == "bbox") {
    # Use sf to build the polygon to avoid terra PROJ collisions during CRS setting
    bb_sf <- sf::st_as_sfc(sf::st_bbox(reg_info$value))
    bb_poly <- suppressWarnings(terra::vect(bb_sf))
    bb_crs <- terra::crs(bb_poly)
    
    # Project if CRS differs or if one is lonlat and the other isn't
    needs_proj <- FALSE
    if (has_r_crs) {
      r_is_ll <- isTRUE(suppressWarnings(terra::is.lonlat(r)))
      bb_is_ll <- isTRUE(suppressWarnings(terra::is.lonlat(bb_poly)))
      
      if (bb_crs != r_crs) needs_proj <- TRUE
      if (r_is_ll != bb_is_ll) needs_proj <- TRUE
    }
    
    if (needs_proj) {
      bb_poly <- wapor_safe_project(bb_poly, r_crs)
    }
    
    r <- suppressWarnings(terra::crop(r, bb_poly, snap = "out"))
  }
  r
}

#' Get URL Chunks for Batching
#'
#' Internal helper to split a vector of URLs into chunks for batch processing.
#'
#' @param urls Character vector of URLs.
#' @param batching Logical. If TRUE, splits URLs into chunks. If FALSE, returns all in one chunk.
#' @param batch_size Integer. Maximum number of URLs per chunk.
#'
#' @return A list of character vectors.
#' @keywords internal
#' @noRd
get_url_chunks <- function(urls, batching = TRUE, batch_size = 12L) {
  if (!batching || length(urls) <= batch_size) {
    return(list(urls))
  }
  
  split(urls, ceiling(seq_along(urls) / batch_size))
}

#' Prefix URLs for GDAL virtual file system access
#'
#' Ensures every URL in `urls` begins with `/vsicurl/` exactly once. URLs that
#' already start with `/vsicurl/` are returned unchanged; bare filenames and
#' absolute `https://` URLs get the prefix prepended. This centralises the
#' prefix logic so all streaming call sites behave identically and never double
#' prefix.
#'
#' @param urls Character vector of URLs or filenames.
#' @return Character vector of the same length, each element starting with
#'   `/vsicurl/`.
#' @keywords internal
#' @noRd
.wapor_prefix_vsicurl <- function(urls) {
  if (!is.character(urls) || length(urls) == 0) return(character(0))
  needs_prefix <- !grepl("^/vsicurl/", urls)
  out <- urls
  out[needs_prefix] <- paste0("/vsicurl/", urls[needs_prefix])
  out
}

#' Classify errors that can be retried after GDAL's request-level retries
#'
#' GDAL already retries its configured HTTP status codes. This outer retry is
#' only for a remote operation that still reports a transient HTTP/network
#' failure; local filesystem, validation, and unknown errors are not retried.
#' @param error Condition returned by the remote operation.
#' @return `TRUE` for recognized transient HTTP or libcurl failures.
#' @keywords internal
#' @noRd
.wapor_is_transient_remote_error <- function(error) {
  if (!inherits(error, "condition")) return(FALSE)
  message <- conditionMessage(error)
  http_pattern <- sprintf(
    "HTTP[^\\n]*\\b(%s)\\b",
    paste(.WAPOR_TRANSIENT_HTTP_STATUS, collapse = "|")
  )
  http_status <- grepl(
    http_pattern,
    message,
    ignore.case = TRUE,
    perl = TRUE
  )
  curl_code <- grepl(
    "CURL[^0-9]*(92|56|55|52|28|18|16|7|6|5)\\b",
    message,
    ignore.case = TRUE,
    perl = TRUE
  )
  network_message <- grepl(
    paste(
      "could not resolve host", "failed to connect", "operation timed out",
      "connection timed out", "connection reset by peer", "empty reply from server",
      "failure when receiving data", "network is unreachable", sep = "|"
    ),
    message,
    ignore.case = TRUE,
    perl = TRUE
  )
  http_status || curl_code || network_message
}

#' Clear GDAL's VSI cache before retrying a failed remote operation
#'
#' A failed `/vsicurl/` open can be cached by GDAL under the same URL. Clear the
#' process-local VSI cache so the next bounded retry performs a fresh request.
#' @keywords internal
#' @noRd
.wapor_clear_vsi_cache <- function() {
  try(terra::clearVSIcache(), silent = TRUE)
  invisible(NULL)
}

#' Retry a complete remote raster operation
#'
#' The operation must include all work that forces pixel I/O. Retrying only
#' terra::rast() is insufficient because rast() can return a lazy reference.
#' Only recognized transient HTTP/network errors are retried; local filesystem,
#' validation, and unrecognized errors are returned immediately.
#' @param operation Zero-argument function that performs the complete operation.
#' @param label Short label used in retry messages.
#' @param max_retries Positive integer number of attempts.
#' @param retry_delay Numeric base delay in seconds; waits use bounded exponential
#'   full jitter up to 30 seconds.
#' @param retry_cleanup Zero-argument function called before each transient retry.
#'   Defaults to clearing GDAL's process-local VSI cache.
#' @return The value returned by `operation()`.
#' @keywords internal
#' @noRd
.wapor_retry_remote_operation <- function(operation, label = "remote raster operation",
                                           max_retries = 3L, retry_delay = 2,
                                           retry_cleanup = .wapor_clear_vsi_cache) {
  if (!is.function(operation)) stop("'operation' must be a function", call. = FALSE)
  if (length(max_retries) != 1L || is.na(max_retries) || max_retries < 1) {
    stop("'max_retries' must be a positive integer", call. = FALSE)
  }
  if (length(retry_delay) != 1L || is.na(retry_delay) || retry_delay < 0) {
    stop("'retry_delay' must be a non-negative number", call. = FALSE)
  }
  if (!is.function(retry_cleanup)) {
    stop("'retry_cleanup' must be a function", call. = FALSE)
  }
  max_retries <- as.integer(max_retries)
  last_error <- NULL
  for (attempt in seq_len(max_retries)) {
    last_error <- NULL
    result <- tryCatch(operation(), error = function(e) {
      last_error <<- e
      NULL
    })
    if (!is.null(result)) return(result)
    if (is.null(last_error)) {
      last_error <- simpleError("remote operation returned NULL")
    }
    if (!.wapor_is_transient_remote_error(last_error)) {
      stop(sprintf("%s failed after %d attempt(s): %s", label, attempt,
                   conditionMessage(last_error)), call. = FALSE)
    }
    if (attempt < max_retries) {
      try(retry_cleanup(), silent = TRUE)
      delay <- .wapor_remote_retry_backoff(attempt, base_delay = retry_delay)
      .wapor_inform(sprintf("Attempt %d/%d failed for %s; retrying in %.1f seconds: %s",
                      attempt, max_retries, label, delay,
                      conditionMessage(last_error)))
      if (delay > 0) Sys.sleep(delay)
    }
  }
  stop(sprintf("%s failed after %d attempt(s): %s", label, max_retries,
              conditionMessage(last_error)), call. = FALSE)
}

#' Progress message that honours options(Rwapor.verbose)
#' @keywords internal
#' @noRd
.wapor_inform <- function(...) {
  if (isTRUE(getOption("Rwapor.verbose", TRUE))) message(...)
  invisible(NULL)
}

#' Log Message with Timestamp
#' @param ... Passed to paste()
#' @keywords internal
#' @noRd
log_msg <- function(...) {
  if (!isTRUE(getOption("Rwapor.verbose", TRUE))) return(invisible(NULL))
  msg <- paste(...)
  message(sprintf("[%s] %s", format(Sys.time(), "%H:%M:%S"), msg))
  invisible(NULL)
}

#' Assign Metadata to Raster Layers
#'
#' @param r SpatRaster
#' @param variable Character. Variable code.
#' @param unit_conversion Character.
#' @param units_override Optional explicit units string.
#' @return SpatRaster with updated units and long names.
#' @keywords internal
#' @noRd
assign_raster_metadata <- function(r, variable, unit_conversion = "none", units_override = NULL) {
  # Safety check: ensure r is a SpatRaster and not empty
  if (!inherits(r, "SpatRaster") || terra::nlyr(r) == 0) return(r)

  meta <- wapor_variable_metadata(variable)
  if (is.null(meta)) return(r)

  # Determine units
  res_units <- units_override %||% meta$units
  
  # Handle temperature conversion (Kelvin to Celsius)
  if (grepl("^AGERA5-(TMIN|TMAX)-", variable, ignore.case = FALSE)) {
    res_units <- sub("^K$", "degC", res_units)
  }
  
  if (is.null(units_override) && !is.null(unit_conversion) && unit_conversion != "none") {
    # If converted, update the time part of the unit string
    # e.g., mm/day -> mm/dekad
    parts <- strsplit(res_units, "/")[[1]]
    if (length(parts) > 1) {
      res_units <- paste0(paste(parts[-length(parts)], collapse = "/"), "/", unit_conversion)
    }
  }

  # Assign metadata using try to prevent fatal errors during check (metags can fail on some platforms)
  try({
    # Assign units
    terra::units(r) <- res_units
    
    # Assign long name to both layers and GDAL metadata for maximum compatibility
    if (!is.null(meta$long_name)) {
      # Try setting longnames (layer descriptions)
      try(terra::longnames(r) <- rep(as.character(meta$long_name), terra::nlyr(r)), silent = TRUE)
      # Try setting GDAL metadata (LongName)
      try(terra::metags(r) <- c(long_name = as.character(meta$long_name)), silent = TRUE)
    }
  }, silent = TRUE)
  
  return(r)
}
