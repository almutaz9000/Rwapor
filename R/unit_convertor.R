#' Convert DataFrame Values Between Temporal Units
#'
#' Converts statistical values (mean, min, max, median) in a data frame
#' from one temporal unit to another. Commonly used to convert dekadal
#' values to monthly or annual totals.
#'
#' @param df A data.frame containing columns to convert. Must have:
#'   * At least one of: `mean`, `min`, `max`, `median`
#'   * `start_date`: Date string for calculating conversion factors
#'   * `number_of_days`: Number of days in the source period
#'
#'   Must also have a `units` attribute specifying the source unit
#'   (e.g., "mm/day", "mm/dekad").
#' @param unit_conversion Character. Target temporal unit. One of:
#'   * "none": No conversion (returns input unchanged)
#'   * "day": Convert to daily rate
#'   * "dekad": Convert to 10-day total
#'   * "month": Convert to monthly total
#'   * "year": Convert to annual total
#'
#' @return The input data.frame with converted values. The following
#'   attributes are updated:
#'   * `units`: New unit string (e.g., "mm/month")
#'   * `original_units`: Original unit string before conversion
#'
#' @details
#' **Layer time semantics.** WaPOR and AgERA5 `-E` (daily) and `-D` (dekadal)
#' layers are daily rates in `mm/day` (a `-D` pixel is the *average daily* value
#' within the dekad), `-M` layers are monthly totals in `mm/month` and `-A`
#' layers are annual totals in `mm/year`. A dekad total is therefore
#' `rate x number_of_days`, the dekads of a month sum to the monthly total, and
#' the months of a year sum to the annual total.
#'
#' Conversion factors (`number_of_days` is the length of the *source* period):
#' * day -> dekad: multiply by `number_of_days` (8-11 days)
#' * day -> month: multiply by the days in the month
#' * day -> year: multiply by 365 (366 in a leap year)
#' * dekad -> day: divide by `number_of_days`
#' * dekad -> month: multiply by `days_in_month / number_of_days`, i.e. the
#'   dekad's rate extrapolated over the real month length (this equals 3 only for
#'   a 10-day dekad in a 30-day month)
#' * dekad -> year: multiply by `days_in_year / number_of_days`
#' * month -> day: divide by the days in the month
#' * month -> dekad: multiply by 1/3 (a month always has three dekads)
#' * month -> year: multiply by 12 (nominal twelve equal months)
#' * year -> day: divide by 365 (366 in a leap year)
#' * year -> month: multiply by 1/12; year -> dekad: multiply by 1/36
#'
#' `dekad -> month` extrapolates one dekad's rate, whereas `month -> dekad` gives
#' the mean dekad of the month, so the two are not inverses of each other.
#'
#' @export
#'
#' @importFrom lubridate days_in_month ymd
#'
#' @examples
#' # Create sample data
#' df <- data.frame(
#'   mean = c(2.5, 3.0, 2.8),
#'   min = c(1.0, 1.5, 1.2),
#'   max = c(4.0, 4.5, 4.2),
#'   start_date = c("2023-01-01", "2023-01-11", "2023-01-21"),
#'   number_of_days = c(10, 10, 11)
#' )
#' attr(df, "units") <- "mm/day"
#'
#' # Convert to monthly totals
#' df_monthly <- wapor_convert_units(df, "month")
#' attr(df_monthly, "units")
#' # [1] "mm/month"
wapor_convert_units <- function(df, unit_conversion) {
  # Input validation
  if (!is.data.frame(df)) {
    stop("'df' must be a data.frame", call. = FALSE)
  }

  valid_conversions <- c("none", "day", "dekad", "month", "year")
  if (!unit_conversion %in% valid_conversions) {
    stop(
      sprintf("'unit_conversion' must be one of: %s", paste(valid_conversions, collapse = ", ")),
      call. = FALSE
    )
  }

  if (unit_conversion == "none") {
    return(df)
  }

  source_unit <- attr(df, "units")
  if (is.null(source_unit)) {
    warning("No 'units' attribute found on data.frame. Cannot perform conversion.", call. = FALSE)
    return(df)
  }

  parts <- strsplit(source_unit, "/")[[1]]
  source_time <- parts[length(parts)]

  # Validate required columns
  if (!"start_date" %in% names(df)) {
    stop("'df' must have a 'start_date' column for unit conversion", call. = FALSE)
  }
  if (!"number_of_days" %in% names(df)) {
    stop("'df' must have a 'number_of_days' column for unit conversion", call. = FALSE)
  }

  # Calculate conversion factors
  parsed_dates <- lubridate::ymd(df$start_date)
  days_in_current_month <- lubridate::days_in_month(parsed_dates)
  num_days <- df$number_of_days
  # Determine actual year length for leap-year-aware conversion
  years <- as.integer(format(parsed_dates, "%Y"))
  days_in_yr <- ifelse(lubridate::leap_year(years), 366L, 365L)

  factor <- vapply(seq_len(nrow(df)), function(i) {
    calculate_conversion_factor(
      source_time,
      unit_conversion,
      num_days[i],
      days_in_current_month[i],
      days_in_year = days_in_yr[i]
    )
  }, numeric(1))

  # Apply conversion to statistical columns
  stat_cols <- c("mean", "min", "max", "median")
  existing_cols <- intersect(names(df), stat_cols)

  if (length(existing_cols) == 0) {
    warning("No statistical columns (mean, min, max, median) found to convert", call. = FALSE)
    return(df)
  }

  df[existing_cols] <- df[existing_cols] * factor

  # Update attributes
  attr(df, "original_units") <- source_unit
  new_unit <- paste0(paste(parts[-length(parts)], collapse = "/"), "/", unit_conversion)
  attr(df, "units") <- new_unit

  return(df)
}

#' Convert Raster Values Between Temporal Units
#'
#' Converts raster layer values from one temporal unit to another.
#' Each layer is converted individually based on its date information.
#'
#' @param r A `SpatRaster` object from the terra package.
#' @param variable Character. Variable name to determine temporal resolution
#'   (e.g., "L1-AETI-D" where "D" indicates dekadal data).
#' @param urls Character vector. URLs corresponding to each raster layer,
#'   used to extract date information for conversion factors.
#' @param unit_conversion Character. Target temporal unit. One of:
#'   * "none": No conversion (returns input unchanged)
#'   * "day": Convert to daily rate
#'   * "dekad": Convert to 10-day total
#'   * "month": Convert to monthly total
#'   * "year": Convert to annual total
#'
#' @return The input `SpatRaster` with converted values.
#'
#' @details
#' The function determines the source temporal unit from the variable name:
#' * "D" suffix -> dekadal source
#' * "M" suffix -> monthly source
#' * "A" suffix -> annual source
#' * "E" suffix -> daily source
#'
#' @export
#'
#' @importFrom terra nlyr
#' @importFrom lubridate days_in_month ymd
#' @importFrom utils tail
#'
#' @examples
#' \dontrun{
#' # Load raster and convert dekadal to monthly
#' r <- terra::rast(urls)
#' r_monthly <- wapor_convert_raster(
#'   r,
#'   variable = "L1-AETI-D",
#'   urls = urls,
#'   unit_conversion = "month"
#' )
#' }
wapor_convert_raster <- function(r, variable, urls, unit_conversion) {
  # Input validation
  if (!inherits(r, "SpatRaster")) {
    stop("'r' must be a SpatRaster object from the terra package", call. = FALSE)
  }

  valid_conversions <- c("none", "day", "dekad", "month", "year")
  if (!unit_conversion %in% valid_conversions) {
    stop(
      sprintf("'unit_conversion' must be one of: %s", paste(valid_conversions, collapse = ", ")),
      call. = FALSE
    )
  }

  if (unit_conversion == "none") {
    return(r)
  }

  if (length(urls) != terra::nlyr(r)) {
    stop(
      sprintf("Number of URLs (%d) must match number of raster layers (%d)",
              length(urls), terra::nlyr(r)),
      call. = FALSE
    )
  }

  # Extract temporal resolution from variable name
  parts <- strsplit(variable, "-")[[1]]
  tres <- tail(parts, 1)

  # Determine source time from variable metadata units
  meta <- wapor_variable_metadata(variable)
  if (!is.null(meta) && !is.null(meta$units) && grepl("/", meta$units)) {
    unit_parts <- strsplit(meta$units, "/")[[1]]
    source_time <- unit_parts[length(unit_parts)]
  } else {
    # Fallback to defaults if metadata not found
    source_time <- switch(
      EXPR = tres,
      "D" = "day",
      "M" = "month",
      "A" = "year",
      "E" = "day",
      stop(sprintf("Unknown temporal resolution code: %s. Cannot determine source unit.", tres), call. = FALSE)
    )
  }

  # Compute all per-layer conversion factors up front (one date parse per URL,
  # no repeated raster reads). terra broadcasts a numeric vector of length
  # nlyr(r) element-wise across layers, so the multiplication below triggers
  # a single read pass instead of nlyr separate passes.
  date_infos <- lapply(urls, function(u) wapor_date_info(u, tres))

  factors <- vapply(date_infos, function(di) {
    sd <- lubridate::ymd(di$start_date)
    yr <- as.integer(format(sd, "%Y"))
    calculate_conversion_factor(
      source_time,
      unit_conversion,
      di$number_of_days,
      lubridate::days_in_month(sd),
      days_in_year = ifelse(lubridate::leap_year(yr), 366L, 365L)
    )
  }, numeric(1))

  if (any(factors != 1)) {
    r <- r * factors
  }

  return(r)
}

#' Check if Variable is a Temperature Variable
#'
#' Determines if a variable represents temperature data that should be
#' converted from Kelvin to Celsius.
#'
#' @param variable Character. Variable name (e.g., "AGERA5-TMIN-E", "AGERA5-TMAX-E").
#' @return Logical. TRUE if variable is a temperature variable.
#' @keywords internal
#' @noRd
is_temperature_variable <- function(variable) {
  grepl("^AGERA5-(TMIN|TMAX|TAVG|TDEW|TEMP)-", variable, ignore.case = FALSE)
}

#' Convert Temperature Raster from Kelvin to Celsius
#'
#' Converts AgERA5 temperature rasters from Kelvin to degrees Celsius
#' by subtracting 273.15. This function is automatically applied to
#' TMIN and TMAX variables during download.
#'
#' @param r A `SpatRaster` object from the terra package.
#' @param variable Character. Variable name to verify it's a temperature variable.
#'
#' @return The input `SpatRaster` with values converted to Celsius,
#'   or the original raster unchanged if not a temperature variable.
#'
#' @details
#' The conversion formula is: °C = K - 273.15
#'
#' This conversion is automatically applied during download for:
#' * AGERA5-TMIN-E (Minimum Air Temperature)
#' * AGERA5-TMAX-E (Maximum Air Temperature)
#' * AGERA5-TAVG-E (Mean Air Temperature)
#' * AGERA5-TDEW-E (Dew Point Temperature)
#'
#' @export
#'
#' @examples
#' \dontrun{
#' # Load temperature raster in Kelvin
#' r <- terra::rast("AGERA5-TMIN-E_2023-01-01.tif")
#' 
#' # Convert to Celsius
#' r_celsius <- wapor_convert_temperature(r, "AGERA5-TMIN-E")
#' }
wapor_convert_temperature <- function(r, variable) {
  # Input validation
  if (!inherits(r, "SpatRaster")) {
    stop("'r' must be a SpatRaster object from the terra package", call. = FALSE)
  }
  
  if (!is_temperature_variable(variable)) {
    return(r)
  }
  
  # Convert Kelvin to Celsius: °C = K - 273.15
  r <- r - 273.15
  
  return(r)
}
