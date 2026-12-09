test_that("legacy waporbox rasters carry usable metadata and values", {
  skip_if_not_installed("terra")
  fixture <- function(name) testthat::test_path("fixtures", "interchange", name)
  daily <- terra::rast(fixture("wb_aeti_daily_rate.tif"))
  total <- terra::rast(fixture("wb_aeti_dekad_total.tif"))
  indicator <- terra::rast(fixture("wb_agg_aeti.tif"))
  d <- wapor_read_metadata(daily)
  t <- wapor_read_metadata(total)
  a <- wapor_read_metadata(indicator)
  for (m in list(d, t, a)) {
    expect_true(m$tagged)
    expect_identical(m$producer, "waporbox")
  }
  expect_identical(d$units, "mm/day")
  expect_identical(d$temporal_unit, "day")
  expect_identical(t$units, "mm/dekad")
  expect_identical(t$temporal_unit, "dekad")
  expect_identical(a$units, "mm")
  expect_identical(a$temporal_unit, "season")
  expect_false(is.null(d$variable))
  expect_identical(a$indicator, "agg_aeti")
  for (m in list(d, t)) {
    expect_identical(m$band_start_dates, c("2023-01-01", "2023-01-11", "2023-01-21"))
    expect_identical(m$band_end_dates, c("2023-01-10", "2023-01-20", "2023-01-31"))
    expect_identical(m$band_number_of_days, c(10L, 10L, 11L))
  }
  expect_equal(terra::values(total), sweep(terra::values(daily), 2, c(10, 10, 11), `*`),
               tolerance = 1e-4, ignore_attr = TRUE)
  expect_false(wapor_is_dekad_total(d))
  expect_true(wapor_is_dekad_total(t))
})

test_that("WOIS tags round trip through GeoTIFF", {
  skip_if_not_installed("terra")
  starts <- c("2023-01-01", "2023-01-11", "2023-01-21")
  ends <- c("2023-01-10", "2023-01-20", "2023-01-31")
  r <- terra::rast(nrows = 2, ncols = 2, nlyrs = 3, vals = 1:12)
  r <- wapor_write_wois_tags(r, variable = "L2-AETI-D", units = "mm/day",
    temporal_unit = "day", unit_conversion = "none", source = "local", source_units = "raw",
    source_scale = 0.1, start_date = starts[1], end_date = ends[3],
    band_start_dates = starts, band_end_dates = ends, band_number_of_days = c(10, 10, 11),
    run_id = "run-1", scale_applied = TRUE)
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path)
  reread <- terra::rast(path)
  m <- wapor_read_metadata(reread)
  expected <- list(tagged = TRUE, producer = "rwapor",
    producer_version = as.character(utils::packageVersion("Rwapor")), wois_version = "1",
    content = "variable", variable = "L2-AETI-D", indicator = NULL, units = "mm/day",
    temporal_unit = "day", unit_conversion = "none", scale_applied = TRUE,
    source = "local", source_units = "raw", source_scale = 0.1, start_date = starts[1],
    end_date = ends[3], band_start_dates = starts, band_end_dates = ends,
    band_number_of_days = c(10L, 10L, 11L), run_id = "run-1")
  for (name in names(expected)) expect_identical(m[[name]], expected[[name]], info = name)
  expect_match(m$tags[["CREATED"]], "^[0-9]{4}-[0-9]{2}-[0-9]{2}T")
  expect_equal(terra::units(reread), rep("mm/day", 3))
  expect_equal(terra::time(reread), as.Date(starts))
  for (i in 1:3) {
    tags <- terra::metags(reread, layer = i)
    expect_equal(tags$value[match(c("START_DATE", "END_DATE", "NUMBER_OF_DAYS", "UNITS"),
                                  tags$name)], c(starts[i], ends[i], c("10", "10", "11")[i],
                                                "mm/day"))
  }
  indicator <- wapor_write_wois_tags(r[[1]], content = "indicator", indicator = "agg_aeti",
    units = "mm", temporal_unit = "season", start_date = starts[1], end_date = ends[3],
    scale_applied = FALSE)
  path2 <- tempfile(fileext = ".tif")
  terra::writeRaster(indicator, path2)
  m2 <- wapor_read_metadata(path2)
  expect_identical(m2$content, "indicator")
  expect_identical(m2$indicator, "agg_aeti")
  expect_identical(m2$units, "mm")
  expect_identical(m2$temporal_unit, "season")
  expect_false(m2$scale_applied)
})

test_that("unit vocabulary, aliases and untagged rasters behave as specified", {
  skip_if_not_installed("terra")
  expect_equal(wapor_normalise_units("dimensionless")$units, "1")
  expect_equal(wapor_normalise_units("mm d-1"), list(units = "mm/day", temporal_unit = "day"))
  expect_equal(wapor_normalise_units("mm/season"), list(units = "mm", temporal_unit = "season"))
  expect_error(wapor_normalise_units("unknown"), "Unknown units")
  expect_error(wapor_normalise_units("mm/day", "dekad"), "Conflicting")
  expect_silent(m <- wapor_read_metadata(terra::rast(nrows = 2, ncols = 2)))
  expect_false(m$tagged)
  expect_true(all(vapply(m[-1], function(v) is.null(v) || length(v) == 0L, logical(1))))
  for (id in c("agg_aeti", "agg_ret", "etc", "nbwp")) {
    expect_identical(wapor_wois_indicator_id(id), id)
  }
  for (id in c("biomass", "yield", "cwp", "bwp", "peff", "variability_aeti")) {
    result <- wapor_wois_indicator_id(id)
    expect_identical(as.character(result), id)
    expect_identical(attr(result, "wois_alias"), "unverified")
  }
})

test_that("band tags fill gaps and dataset tags take precedence", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, nlyrs = 2, vals = 1:8)
  terra::metags(r) <- c(CONTENT = "variable", UNITS = "mm/day", TEMPORAL_UNIT = "day")
  terra::metags(r, layer = 1) <- c(START_DATE = "2023-01-01", END_DATE = "2023-01-10",
                                  NUMBER_OF_DAYS = "10")
  terra::metags(r, layer = 2) <- c(START_DATE = "2023-01-11", END_DATE = "2023-01-20",
                                  NUMBER_OF_DAYS = "10")
  m <- wapor_read_metadata(r)
  expect_identical(m$band_start_dates, c("2023-01-01", "2023-01-11"))
  expect_identical(m$band_end_dates, c("2023-01-10", "2023-01-20"))
  expect_identical(m$band_number_of_days, c(10L, 10L))
  terra::metags(r) <- c(CONTENT = "variable", BAND_NUMBER_OF_DAYS = "9,9")
  expect_identical(wapor_read_metadata(r)$band_number_of_days, c(9L, 9L))
})

test_that("writer validates identifiers, dates, units and band lengths", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, nlyrs = 2, vals = 1:8)
  expect_error(wapor_write_wois_tags(r, units = "mm/day", temporal_unit = "day"),
               "identifier")
  expect_error(wapor_write_wois_tags(r, variable = "A", units = "mm d-1",
                                    temporal_unit = "day"), "canonical")
  expect_error(wapor_write_wois_tags(r, variable = "A", units = "mm/day",
                                    temporal_unit = "dekad"), "Conflicting")
  expect_error(wapor_write_wois_tags(r, variable = "A", units = "mm/day",
    temporal_unit = "day", band_start_dates = "2023-01-01"), "one value per layer")
  expect_error(wapor_write_wois_tags(r, variable = "A", units = "mm/day",
    temporal_unit = "day", start_date = "2023-02-30"), "ISO dates")
})

test_that("unknown third-party units degrade to a warning in wapor_read_metadata", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1)
  terra::metags(r) <- c(WOIS_VERSION = "1", PRODUCER = "thirdparty",
                        UNITS = "furlongs/fortnight", TEMPORAL_UNIT = "dekad")
  expect_warning(m <- wapor_read_metadata(r), "Unrecognised WOIS units")
  expect_true(m$tagged)
  expect_identical(m$producer, "thirdparty")
  expect_identical(m$units, "furlongs/fortnight")
  # The declared temporal unit survives, so time-slice handling still works.
  expect_identical(m$temporal_unit, "dekad")
  # The strict normaliser itself is unchanged, with a classed condition.
  expect_error(wapor_normalise_units("furlongs/fortnight"), class = "wapor_unknown_units")
  expect_error(wapor_normalise_units("unknown"), "Unknown units")
})

test_that("conflicting recognised units and temporal unit remain an error", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1)
  terra::metags(r) <- c(WOIS_VERSION = "1", UNITS = "mm/day", TEMPORAL_UNIT = "month")
  expect_error(wapor_read_metadata(r), "Conflicting units")
})
