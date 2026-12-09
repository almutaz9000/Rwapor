test_that("WOIS daily rates and dekad totals produce the same seasonal sums", {
  skip_if_not_installed("terra")
  periods <- data.frame(dekad_key = c("2023-01-01", "2023-01-11", "2023-01-21"),
                        n_days = c(10L, 10L, 11L))
  path <- function(name) testthat::test_path("fixtures", "interchange", name)
  daily <- path("wb_aeti_daily_rate.tif")
  total <- path("wb_aeti_dekad_total.tif")
  daily_m <- get_analysis_layer_multipliers("L2-AETI-D", periods, rep(daily, 3))
  total_m <- get_analysis_layer_multipliers("L2-AETI-D", periods, rep(total, 3))
  expect_equal(daily_m, c(10, 10, 11))
  expect_equal(total_m, c(1, 1, 1))
  sums <- function(file, multipliers) {
    r <- terra::rast(file)
    rowSums(terra::values(r) * rep(multipliers, each = terra::ncell(r)))
  }
  expect_equal(sums(daily, daily_m), sums(total, total_m), tolerance = 1e-3)
  expect_equal(sums(daily, daily_m)[1], 98.4779, tolerance = 1e-3)
})

test_that("untagged files preserve unit conversion and warn once without units", {
  skip_if_not_installed("terra")
  periods <- data.frame(dekad_key = c("2023-01-01", "2023-01-11", "2023-01-21"),
                        n_days = c(10L, 10L, 11L))
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
  terra::units(r) <- "mm/dekad"
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path)
  expect_false(wapor_read_metadata(path)$tagged)
  file_time <- extract_temporal_unit(terra::units(terra::rast(path))[1])
  starts <- as.Date(periods$dekad_key)
  expected <- vapply(seq_len(nrow(periods)), function(i) {
    periods$n_days[i] / calculate_conversion_factor(
      "day", file_time, periods$n_days[i], lubridate::days_in_month(starts[i]),
      days_in_year = if (lubridate::leap_year(starts[i])) 366L else 365L
    )
  }, numeric(1))
  expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods, rep(path, 3)), expected)

  withr::local_options(rwapor.unitless_policy = "warn")
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(terra::rast(nrows = 2, ncols = 2, vals = 1:4), path)
  warnings <- character()
  result <- withCallingHandlers(
    get_analysis_layer_multipliers("L2-AETI-D", periods, rep(path, 3)),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_equal(result, periods$n_days)
  expect_length(warnings, 1)
  expect_match(warnings, "daily rates are assumed")
  expect_match(warnings, "10x too high")
  expect_true(grepl(path, warnings, fixed = TRUE))
})

test_that("unitless rasters error by default and policy options are honoured", {
  skip_if_not_installed("terra")
  periods <- data.frame(dekad_key = "2023-01-01", n_days = 10L)
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(terra::rast(nrows = 2, ncols = 2, vals = 1:4), path)

  # Package default (no policy, no legacy option) is a hard error
  withr::local_options(rwapor.unitless_policy = NULL, rwapor.warn_unitless = NULL)
  expect_error(get_analysis_layer_multipliers("L2-AETI-D", periods, path),
               "No WOIS tags or units")

  # Explicit opt-in keeps the daily-rate assumption, silently
  withr::local_options(rwapor.unitless_policy = "assume_daily")
  expect_silent(res <- get_analysis_layer_multipliers("L2-AETI-D", periods, path))
  expect_equal(res, 10)

  # Legacy option still maps to the silent assumption
  withr::local_options(rwapor.unitless_policy = NULL, rwapor.warn_unitless = FALSE)
  expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods, path), 10)

  # Tagged / unit-bearing rasters are never affected by the policy
  withr::local_options(rwapor.unitless_policy = NULL, rwapor.warn_unitless = NULL)
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
  terra::units(r) <- "mm/day"
  path2 <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path2)
  expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods, path2), 10)

  # Invalid policy is rejected
  withr::local_options(rwapor.unitless_policy = "bogus")
  expect_error(get_analysis_layer_multipliers("L2-AETI-D", periods, path),
               "must be one of")
})

test_that("season tags fail and unreadable tags fall back to units", {
  skip_if_not_installed("terra")
  periods <- data.frame(dekad_key = "2023-01-01", n_days = 10L)
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
  terra::metags(r) <- c(UNITS = "mm", TEMPORAL_UNIT = "season")
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path)
  expect_error(get_analysis_layer_multipliers("L2-AETI-D", periods, path),
               "not a valid time-slice")
  # Unrecognised units no longer discard the tags: the declared temporal unit is used.
  terra::metags(r) <- c(UNITS = "bogus", TEMPORAL_UNIT = "dekad")
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path)
  expect_warning(result <- get_analysis_layer_multipliers("L2-AETI-D", periods, path),
                 "Unrecognised WOIS units")
  expect_equal(result, 1)
  terra::metags(r) <- c(UNITS = "bogus", TEMPORAL_UNIT = "day")
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path)
  expect_warning(result <- get_analysis_layer_multipliers("L2-AETI-D", periods, path),
                 "Unrecognised WOIS units")
  expect_equal(result, 10)
})

test_that("written WOIS dekad totals round trip to unit multipliers", {
  skip_if_not_installed("terra")
  periods <- data.frame(dekad_key = c("2023-01-01", "2023-01-11", "2023-01-21"),
                        n_days = c(10L, 10L, 11L))
  r <- terra::rast(nrows = 2, ncols = 2, nlyrs = 3, vals = 1:12)
  r <- wapor_write_wois_tags(r, variable = "L2-AETI-D", units = "mm/dekad",
                             temporal_unit = "dekad")
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path)
  expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods, rep(path, 3)),
               c(1, 1, 1))
})

test_that("tagged time bases take precedence and reject dimensionless slices", {
  skip_if_not_installed("terra")
  periods <- data.frame(dekad_key = "2023-01-21", n_days = 11L)
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
  path <- tempfile(fileext = ".tif")
  for (basis in c("month", "year")) {
    terra::metags(r) <- c(UNITS = paste0("mm/", basis), TEMPORAL_UNIT = basis)
    terra::writeRaster(r, path, overwrite = TRUE)
    factor <- calculate_conversion_factor("day", basis, 11, 31, days_in_year = 365L)
    expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods, path), 11 / factor)
  }
  terra::units(r) <- "mm/day"
  terra::metags(r) <- c(UNITS = "mm/dekad", TEMPORAL_UNIT = "dekad")
  terra::writeRaster(r, path, overwrite = TRUE)
  expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods, path), 1)
  terra::metags(r) <- c(UNITS = "1", TEMPORAL_UNIT = "none")
  terra::writeRaster(r, path, overwrite = TRUE)
  expect_error(get_analysis_layer_multipliers("L2-AETI-D", periods, path),
               "not a valid time-slice")
  expect_equal(get_analysis_layer_multipliers("L2-AETI-D", periods), 11)
})
