# Test suite for Rwapor package

# =============================================================================
# Tests for wapor_parse_region()
# =============================================================================

test_that("wapor_parse_region handles bounding box correctly", {
  # Valid bounding box
  result <- wapor_parse_region(c(35.0, 33.0, 36.0, 34.0))
  expect_equal(result$type, "bbox")
  expect_s3_class(result$value, "bbox")
  expect_equal(as.numeric(result$value["xmin"]), 35.0)
  expect_equal(as.numeric(result$value["ymax"]), 34.0)
})

test_that("wapor_parse_region rejects invalid bounding boxes", {
  # xmin >= xmax
  expect_error(
    wapor_parse_region(c(36.0, 33.0, 35.0, 34.0)),
    "xmin must be less than xmax"
  )

  # ymin >= ymax
  expect_error(
    wapor_parse_region(c(35.0, 35.0, 36.0, 34.0)),
    "ymin must be less than ymax"
  )

  # Out of range longitude
  expect_error(
    wapor_parse_region(c(-200, 33.0, 36.0, 34.0)),
    "longitude must be between"
  )

  # Out of range latitude
  expect_error(
    wapor_parse_region(c(35.0, -100, 36.0, 34.0)),
    "latitude must be between"
  )

  # Wrong number of elements
  expect_error(
    wapor_parse_region(c(35.0, 33.0, 36.0)),
    "exactly 4 elements"
  )
})

test_that("wapor_parse_region handles L3 codes correctly", {
  result <- wapor_parse_region("AWA")
  expect_equal(result$type, "l3_code")
  expect_equal(result$value, "AWA")

  result2 <- wapor_parse_region("ETH")
  expect_equal(result2$type, "l3_code")
})

test_that("wapor_parse_region rejects invalid inputs", {
  expect_error(wapor_parse_region(NULL), "cannot be NULL")
  expect_error(wapor_parse_region(list(a = 1)), "Invalid 'region' type")
  expect_error(wapor_parse_region("nonexistent_file.shp"), "neither a valid file path")
})

# =============================================================================
# Tests for wapor_date_info()
# =============================================================================

test_that("wapor_date_info parses dekadal dates correctly", {
  # WaPOR URL format: WAPOR-3.L1-AETI-D.YYYY-MM-DX.tif
  # First dekad
  result <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-D/WAPOR-3.L1-AETI-D.2023-01-D1.tif", "D")
  expect_equal(result$start_date, "2023-01-01")
  expect_equal(result$end_date, "2023-01-10")
  expect_equal(result$number_of_days, 10)

  # Second dekad
  result2 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-D/WAPOR-3.L1-AETI-D.2023-01-D2.tif", "D")
  expect_equal(result2$start_date, "2023-01-11")
  expect_equal(result2$end_date, "2023-01-20")
  expect_equal(result2$number_of_days, 10)

  # Third dekad (variable length)
  result3 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-D/WAPOR-3.L1-AETI-D.2023-01-D3.tif", "D")
  expect_equal(result3$start_date, "2023-01-21")
  expect_equal(result3$end_date, "2023-01-31")
  expect_equal(result3$number_of_days, 11)

  # February third dekad (shorter month)
  result4 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-D/WAPOR-3.L1-AETI-D.2023-02-D3.tif", "D")
  expect_equal(result4$end_date, "2023-02-28")
  expect_equal(result4$number_of_days, 8)
})

test_that("wapor_date_info parses monthly dates correctly", {
  # WaPOR URL format: WAPOR-3.L1-AETI-M.YYYY-MM.tif
  result <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-M/WAPOR-3.L1-AETI-M.2023-06.tif", "M")
  expect_equal(result$start_date, "2023-06-01")
  expect_equal(result$end_date, "2023-06-30")
  expect_equal(result$number_of_days, 30)

  # 31-day month
  result2 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-M/WAPOR-3.L1-AETI-M.2023-07.tif", "M")
  expect_equal(result2$end_date, "2023-07-31")
  expect_equal(result2$number_of_days, 31)
})

test_that("wapor_date_info parses annual dates correctly", {
  # WaPOR URL format: WAPOR-3.L1-AETI-A.YYYY.tif
  result <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-A/WAPOR-3.L1-AETI-A.2023.tif", "A")
  expect_equal(result$start_date, "2023-01-01")
  expect_equal(result$end_date, "2023-12-31")
  expect_equal(result$number_of_days, 365)
})

test_that("wapor_date_info handles leap year annual correctly", {
  result <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MAPSET/L1-AETI-A/WAPOR-3.L1-AETI-A.2024.tif", "A")
  expect_equal(result$start_date, "2024-01-01")
  expect_equal(result$end_date, "2024-12-31")
  expect_equal(result$number_of_days, 366)
})

test_that("wapor_date_info parses daily dates correctly", {
  # AgERA5 URL format: C3S.AGERA5-ET0-E.YYYY-MM-DD.tif
  result <- wapor_date_info("https://gismgr.fao.org/DATA/C3S/MAPSET/AGERA5-ET0-E/C3S.AGERA5-ET0-E.2023-06-15.tif", "E")
  expect_equal(result$start_date, "2023-06-15")
  expect_equal(result$end_date, "2023-06-15")
  expect_equal(result$number_of_days, 1)
})

test_that("wapor_date_info parses L3 URLs with region code correctly", {
  # L3 URL format includes region code: WAPOR-3.L3-AETI-D.AWA.YYYY-MM-DX.tif
  # Dekadal L3

  result <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MOSAICSET/L3-AETI-D/WAPOR-3.L3-AETI-D.AWA.2018-01-D1.tif", "D")
  expect_equal(result$start_date, "2018-01-01")
  expect_equal(result$end_date, "2018-01-10")
  expect_equal(result$number_of_days, 10)

  # Second dekad L3
  result2 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MOSAICSET/L3-AETI-D/WAPOR-3.L3-AETI-D.ETH.2023-06-D2.tif", "D")
  expect_equal(result2$start_date, "2023-06-11")
  expect_equal(result2$end_date, "2023-06-20")

  # Monthly L3
  result3 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MOSAICSET/L3-AETI-M/WAPOR-3.L3-AETI-M.AWA.2023-06.tif", "M")
  expect_equal(result3$start_date, "2023-06-01")
  expect_equal(result3$end_date, "2023-06-30")
  expect_equal(result3$number_of_days, 30)

  # Annual L3
  result4 <- wapor_date_info("https://gismgr.fao.org/DATA/WAPOR-3/MOSAICSET/L3-AETI-A/WAPOR-3.L3-AETI-A.AWA.2022.tif", "A")
  expect_equal(result4$start_date, "2022-01-01")
  expect_equal(result4$end_date, "2022-12-31")
  expect_equal(result4$number_of_days, 365)
})

test_that("wapor_date_info validates inputs", {
  expect_error(wapor_date_info(123, "D"), "must be a single character")
  expect_error(wapor_date_info("test.tif", "X"), "Must be one of: D, M, A, E")
})

# =============================================================================
# Tests for wapor_variable_metadata()
# =============================================================================

test_that("wapor_variable_metadata returns static WaPOR metadata", {
  meta <- wapor_variable_metadata("L1-AETI-D")
  expect_type(meta, "list")
  expect_equal(meta$long_name, "Actual EvapoTranspiration and Interception")
  expect_equal(meta$units, "mm/day")
  expect_equal(meta$scale, 0.1)
})

test_that("wapor_variable_metadata returns static AgERA5 metadata", {
  meta <- wapor_variable_metadata("AGERA5-ET0-E")
  expect_type(meta, "list")
  expect_equal(meta$long_name, "Reference Evapotranspiration")
  expect_equal(meta$units, "mm/day")
  expect_equal(meta$scale, 1.0)
})

test_that("wapor_variable_metadata validates input", {
  expect_error(wapor_variable_metadata(123), "must be a single character")
  expect_error(wapor_variable_metadata(c("L1-AETI-D", "L2-AETI-D")), "must be a single character")
})

test_that("Dynamic Metadata Fetching works", {
  skip_if_no_live_api()

  # L1-RET-E is not in static list, should fetch from API
  meta <- wapor_variable_metadata("L1-RET-E")

  expect_type(meta, "list")
  expect_true(!is.null(meta$units))
})

# =============================================================================
# Tests for wapor_generate_urls()
# =============================================================================

test_that("wapor_generate_urls validates inputs", {
  expect_error(
    wapor_generate_urls(123),
    "must be a single character"
  )

  expect_error(
    wapor_generate_urls("INVALID"),
    "Invalid variable format"
  )

  expect_error(
    wapor_generate_urls("X1-AETI-D"),
    "Invalid level"
  )

  expect_error(
    wapor_generate_urls("L1-AETI-D", period = c("2023-01-01")),
    "length 2"
  )

  expect_error(
    wapor_generate_urls("L1-AETI-D", period = c("2023-12-31", "2023-01-01")),
    "Start date must be before"
  )
})

test_that("wapor_generate_urls generates correct URLs", {
  skip_if_no_live_api()

  urls <- wapor_generate_urls(
    variable = "L1-AETI-D",
    period = c("2023-01-01", "2023-01-10")
  )

  expect_type(urls, "character")
  expect_true(length(urls) > 0)
  expect_true(all(grepl("^https://", urls)))
})

# =============================================================================
# Tests for wapor_convert_units()
# =============================================================================

test_that("wapor_convert_units returns unchanged for 'none'", {
  df <- data.frame(
    mean = c(2.5, 3.0),
    start_date = c("2023-01-01", "2023-01-11"),
    number_of_days = c(10, 10)
  )
  attr(df, "units") <- "mm/day"

  result <- wapor_convert_units(df, "none")
  expect_equal(result$mean, df$mean)
})

test_that("wapor_convert_units converts day to month", {
  df <- data.frame(
    mean = c(1.0, 1.0),
    min = c(0.5, 0.5),
    max = c(1.5, 1.5),
    start_date = c("2023-01-01", "2023-02-01"),
    number_of_days = c(1, 1)
  )
  attr(df, "units") <- "mm/day"

  result <- wapor_convert_units(df, "month")

  # January has 31 days, February has 28 days
  expect_equal(result$mean[1], 31)
  expect_equal(result$mean[2], 28)
  expect_equal(attr(result, "units"), "mm/month")
  expect_equal(attr(result, "original_units"), "mm/day")
})

test_that("wapor_convert_units validates inputs", {
  expect_error(wapor_convert_units("not a df", "day"), "must be a data.frame")
  expect_error(
    wapor_convert_units(data.frame(x = 1), "invalid"),
    "must be one of"
  )
})

# =============================================================================
# Tests for calculate_conversion_factor()
# =============================================================================

test_that("calculate_conversion_factor returns correct values", {
  # Same units
  expect_equal(calculate_conversion_factor("day", "day", 10, 30), 1)

  # Day to month
  expect_equal(calculate_conversion_factor("day", "month", 10, 31), 31)

  # Day to year (non-leap, no days_in_year arg = default 365)
  expect_equal(calculate_conversion_factor("day", "year", 10, 30), 365)

  # Dekad to day
  expect_equal(calculate_conversion_factor("dekad", "day", 10, 30), 0.1)

  # Month to year
  expect_equal(calculate_conversion_factor("month", "year", 30, 30), 12)
})

test_that("resolve_output_unit_conversion uses safe public modes", {
  expect_equal(resolve_output_unit_conversion("L1-AETI-D", NULL), "dekad")
  expect_equal(resolve_output_unit_conversion("L1-AETI-D", "unit_conversion"), "dekad")
  expect_equal(resolve_output_unit_conversion("L3-AETI-M", NULL), "none")
  expect_equal(resolve_output_unit_conversion("L3-AETI-M", "unit_conversion"), "none")
  expect_equal(resolve_output_unit_conversion("L3-AETI-M", "none"), "none")

  expect_error(
    resolve_output_unit_conversion("L3-AETI-M", "dekad"),
    "must be one of: none, unit_conversion"
  )
})

test_that("calculate_conversion_factor handles leap years correctly", {
  # Day to year in a leap year
  expect_equal(
    calculate_conversion_factor("day", "year", 10, 29, days_in_year = 366),
    366
  )

  # Year to day in a leap year
  expect_equal(
    calculate_conversion_factor("year", "day", 10, 30, days_in_year = 366),
    1 / 366
  )

  # Dekad to year in a leap year (should use actual year length)
  expect_equal(
    calculate_conversion_factor("dekad", "year", 10, 30, days_in_year = 366),
    366 / 10
  )
})

test_that("dekad -> month extrapolates the dekad rate over the real month length", {
  # `num_days` is the length of the SOURCE period (the dekad)
  # 10-day dekad in a 30-day month equals the old flat factor of 3
  expect_equal(calculate_conversion_factor("dekad", "month", 10, 30), 3)
  # 11-day dekad in a 31-day month: 31 / 11, not 3 (3 would imply a 33-day month)
  expect_equal(calculate_conversion_factor("dekad", "month", 11, 31), 31 / 11)
  # 8-day dekad in a non-leap February, 9-day in a leap February
  expect_equal(calculate_conversion_factor("dekad", "month", 8, 28), 28 / 8)
  expect_equal(calculate_conversion_factor("dekad", "month", 9, 29), 29 / 9)
})

test_that("conversion factors are exact for every WaPOR/AgERA5 temporal level", {
  # Daily-rate sources (-E layers, and -D layers whose unit is mm/day):
  # num_days = days in the period the row represents.
  expect_equal(calculate_conversion_factor("day", "dekad", 11, 31, days_in_year = 365L), 11)
  expect_equal(calculate_conversion_factor("day", "month", 11, 31, days_in_year = 365L), 31)
  expect_equal(calculate_conversion_factor("day", "year", 11, 31, days_in_year = 366L), 366)

  # Dekad totals (num_days = dekad length)
  expect_equal(calculate_conversion_factor("dekad", "day", 9, 29, days_in_year = 366L), 1 / 9)
  expect_equal(calculate_conversion_factor("dekad", "year", 9, 29, days_in_year = 366L), 366 / 9)

  # Monthly totals (-M layers, num_days = month length): exact recovery of the
  # daily rate, and the mean dekad of a month (a month always has 3 dekads)
  expect_equal(calculate_conversion_factor("month", "day", 28, 28), 1 / 28)
  expect_equal(calculate_conversion_factor("month", "day", 31, 31), 1 / 31)
  expect_equal(calculate_conversion_factor("month", "dekad", 31, 31), 1 / 3)
  expect_equal(calculate_conversion_factor("month", "dekad", 28, 28), 1 / 3)
  expect_equal(calculate_conversion_factor("month", "year", 30, 30), 12)

  # Annual totals (-A layers, num_days = year length): never 1 for a dekad
  expect_equal(calculate_conversion_factor("year", "day", 365, 31, days_in_year = 365L), 1 / 365)
  expect_equal(calculate_conversion_factor("year", "day", 366, 31, days_in_year = 366L), 1 / 366)
  expect_equal(calculate_conversion_factor("year", "dekad", 365, 31, days_in_year = 365L), 1 / 36)
  expect_equal(calculate_conversion_factor("year", "month", 365, 31, days_in_year = 365L), 1 / 12)
})

test_that("converted dekads add up to the month and months add up to the year", {
  for (yr in c(2023L, 2024L)) {
    yr_days <- if (yr == 2024L) 366L else 365L
    month_totals <- numeric(12)
    for (m in 1:12) {
      first <- as.Date(sprintf("%d-%02d-01", yr, m))
      dim <- as.integer(lubridate::days_in_month(first))
      dekad_days <- c(10L, 10L, dim - 20L)
      expect_equal(sum(dekad_days), dim)

      # A constant daily rate of 1: dekad totals must sum to the monthly total
      dekad_totals <- vapply(dekad_days, function(n) {
        calculate_conversion_factor("day", "dekad", n, dim, days_in_year = yr_days)
      }, numeric(1))
      month_total <- calculate_conversion_factor("day", "month", dim, dim, days_in_year = yr_days)
      expect_equal(sum(dekad_totals), month_total, info = format(first))

      # Extrapolating any single dekad's total (rate 1 -> total n) over the
      # month recovers the month total exactly
      for (n in dekad_days) {
        expect_equal(
          n * calculate_conversion_factor("dekad", "month", n, dim), dim,
          info = paste(format(first), n)
        )
      }
      month_totals[m] <- month_total
    }
    year_total <- calculate_conversion_factor("day", "year", yr_days, 31L, days_in_year = yr_days)
    expect_equal(sum(month_totals), year_total, info = yr)
  }
})

test_that("dekad -> day -> month composes to the direct dekad -> month factor", {
  for (dim in c(28, 29, 30, 31)) {
    for (n in c(8, 9, 10, 11)) {
      expect_equal(
        calculate_conversion_factor("dekad", "day", n, dim) *
          calculate_conversion_factor("day", "month", n, dim),
        calculate_conversion_factor("dekad", "month", n, dim)
      )
    }
  }
  # The nominal 3 dekads/month, 12 months/year and 36 dekads/year are consistent
  expect_equal(
    calculate_conversion_factor("year", "month", 365, 31, days_in_year = 365L) *
      calculate_conversion_factor("month", "dekad", 31, 31),
    calculate_conversion_factor("year", "dekad", 365, 31, days_in_year = 365L)
  )
})

test_that("wapor_convert_units handles leap year dates correctly", {
  df <- data.frame(
    mean = c(1.0),
    start_date = c("2024-02-01"),  # 2024 is a leap year
    number_of_days = c(1)
  )
  attr(df, "units") <- "mm/day"

  result <- wapor_convert_units(df, "year")
  # Leap year: should multiply by 366, not 365
  expect_equal(result$mean[1], 366)
  expect_equal(attr(result, "units"), "mm/year")
})

test_that("wapor_map has mask parameter", {
  # Verify the mask parameter exists in the function signature
  args <- formals(wapor_map)
  expect_true("mask" %in% names(args))
  expect_equal(args$mask, FALSE)
})

test_that("wapor_crop_to_region applies mask when do_mask is TRUE", {
  skip_if_not_installed("terra")
  skip_if_not_installed("sf")

  # Create a test raster
  r <- terra::rast(nrows = 20, ncols = 20, xmin = 35, xmax = 37,
                   ymin = 33, ymax = 35, vals = seq_len(400))
  terra::crs(r) <- "EPSG:4326"

  # Create a triangle that doesn't cover the full extent corners
  poly_coords <- matrix(c(
    35.5, 33.5,
    36.5, 33.5,
    36.0, 34.5,
    35.5, 33.5
  ), ncol = 2, byrow = TRUE)
  poly <- sf::st_polygon(list(poly_coords))
  sf_poly <- sf::st_sf(geometry = sf::st_sfc(poly, crs = 4326), id = 1)

  reg_info <- list(type = "vector", value = sf_poly)

  # Without mask: should have no NA from masking
  r_crop <- wapor_crop_to_region(r, reg_info, do_mask = FALSE)
  vals_crop <- terra::values(r_crop, na.rm = FALSE)
  expect_true(all(!is.na(vals_crop)))  # rectangular crop, no NAs

  # With mask: pixels outside polygon boundary should be NA
  r_masked <- wapor_crop_to_region(r, reg_info, do_mask = TRUE)
  vals_masked <- terra::values(r_masked, na.rm = FALSE)
  expect_true(any(is.na(vals_masked)))  # polygon mask creates NAs at corners
  # Masked version should have fewer non-NA pixels than cropped
  expect_true(sum(!is.na(vals_masked)) <= sum(!is.na(vals_crop)))
})

# =============================================================================
# Integration Tests (require network)
# =============================================================================

test_that("Zonal Statistics works with exactextractr", {
  skip_if_no_live_api()

  # Create a small polygon for fast testing
  poly_coords <- matrix(c(
    35.75, 33.70,
    35.82, 33.70,
    35.82, 33.75,
    35.75, 33.75,
    35.75, 33.70
  ), ncol = 2, byrow = TRUE)
  poly <- sf::st_polygon(list(poly_coords))
  sf_poly <- sf::st_sf(
    geometry = sf::st_sfc(poly, crs = 4326),
    id = 1,
    name = "TestArea"
  )

  tmp_poly <- tempfile(fileext = ".geojson")
  sf::st_write(sf_poly, tmp_poly, quiet = TRUE)

  variable <- "L1-AETI-D"
  period   <- c("2021-01-01", "2021-01-10")

  df <- wapor_ts(
    tmp_poly,
    variable,
    period,
    identifier     = "name",
    unit_conversion = "unit_conversion"
  )

  expect_s3_class(df, "data.frame")
  expect_true(nrow(df) > 0)
  expect_true("mean"       %in% names(df))
  expect_true("min"        %in% names(df))
  expect_true("max"        %in% names(df))
  expect_true("start_date" %in% names(df))

  unlink(tmp_poly)
})

test_that("wapor_ts works with bounding box", {
  skip_if_no_live_api()

  region   <- c(35.75, 33.70, 35.82, 33.75)
  variable <- "L1-AETI-D"
  period   <- c("2021-01-01", "2021-01-10")

  df <- wapor_ts(region, variable, period)

  expect_s3_class(df, "data.frame")
  expect_true(nrow(df) > 0)
  expect_false(is.null(attr(df, "units")))
})

test_that("wapor_map rejects multiple variables in seasonal mode", {
  # Seasonal mode is single-variable-per-call by design (see wapor_map.R):
  # calling with more than one variable is a caller error, not something
  # wapor_map() fans out internally. This is a pure input-validation check
  # and does not require network access.
  region    <- c(35.75, 33.70, 35.82, 33.75)
  variables <- c("L1-AETI-D", "L1-PCP-D")
  period    <- c("2021-01-01", "2021-01-31")
  tmp_dir   <- tempfile("wapor_test_multi")
  dir.create(tmp_dir)
  on.exit(unlink(tmp_dir, recursive = TRUE))

  expect_error(
    wapor_map(
      region = region,
      variable = variables,
      period = period,
      folder = tmp_dir,
      seasonal = TRUE
    ),
    "seasonal mode requires a single variable"
  )
})

test_that("wapor_map handles multiple variables in seasonal mode via separate calls", {
  skip_if_no_live_api()

  region    <- c(35.75, 33.70, 35.82, 33.75)
  variables <- c("L1-AETI-D", "L1-PCP-D")
  period    <- c("2021-01-01", "2021-01-31")
  tmp_dir   <- tempfile("wapor_test_multi")
  dir.create(tmp_dir)
  on.exit(unlink(tmp_dir, recursive = TRUE))

  results <- lapply(variables, function(var) {
    wapor_map(
      region = region,
      variable = var,
      period = period,
      folder = tmp_dir,
      seasonal = TRUE
    )
  })

  expect_type(results, "list")
  expect_length(results, 2)
  extract_path <- function(res) {
    if (is.list(res) && !is.null(res$seasonal_aggregate)) res$seasonal_aggregate else res
  }
  expect_true(all(vapply(results, function(r) file.exists(extract_path(r)), logical(1))))
})
