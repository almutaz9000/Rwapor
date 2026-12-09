test_that("AgERA5 RH layers are declared in percent, as the FAO catalog serves them", {
  for (v in grep("^AGERA5-RH", names(AGERA5_VARS), value = TRUE)) {
    expect_identical(AGERA5_VARS[[v]]$units, "%", info = v)
  }
})

test_that("percent RH is kept as percent (the regression: it was clamped to 100)", {
  # Real values over the Nile Delta, January 2023: 41-52 %
  rh12 <- c(45.9, 41.1, 51.6, 47.0)
  rh15 <- c(44.0, 43.5, 49.0, 46.1)
  expect_equal(.wapor_agera5_rh_min_percent(rh12, rh15), c(44.0, 41.1, 49.0, 46.1))
  expect_true(all(.wapor_agera5_rh_min_percent(rh12, rh15) < 100))
})

test_that("0-1 fractions are still accepted and rescaled to percent", {
  rh12 <- c(0.459, 0.411, 0.516)
  rh15 <- c(0.440, 0.435, 0.490)
  expect_equal(.wapor_agera5_rh_min_percent(rh12, rh15), c(44.0, 41.1, 49.0))
  # A saturated fraction series (max exactly 1) is still treated as fractions
  expect_equal(.wapor_agera5_rh_min_percent(c(1, 0.8), c(0.9, 1)), c(90, 80))
})

test_that("RH helper handles NA, clamping and empty input", {
  # pmin ignores NA when the other layer is present, NA when both are missing
  expect_equal(.wapor_agera5_rh_min_percent(c(50, NA, NA), c(40, 60, NA)), c(40, 60, NA))
  # Values outside 0-100 are clamped
  expect_equal(.wapor_agera5_rh_min_percent(c(-3, 120), c(10, 130)), c(0, 100))
  expect_equal(.wapor_agera5_rh_min_percent(numeric(0), numeric(0)), numeric(0))
  expect_true(all(is.na(.wapor_agera5_rh_min_percent(c(NA_real_, NA_real_), c(NA_real_, NA_real_)))))
})

mock_agera5_ts <- function(rh_scale) {
  function(region, variable, period, ...) {
    dates <- format(seq(as.Date(period[1]), as.Date(period[2]), by = "day"))
    n <- length(dates)
    mean <- switch(variable,
      "AGERA5-WS-E" = rep(3, n),
      "AGERA5-RH12-E" = rep(46, n) / rh_scale,
      "AGERA5-RH15-E" = rep(44, n) / rh_scale,
      stop("unexpected variable: ", variable)
    )
    data.frame(start_date = dates, mean = mean)
  }
}

test_that("wapor_extract_agera5_climate returns realistic rh_min for percent layers", {
  testthat::local_mocked_bindings(wapor_ts = mock_agera5_ts(1), .package = "Rwapor")
  clim <- wapor_extract_agera5_climate(c(30, 30, 30.5, 30.5), c("2023-01-10", "2023-01-14"))
  expect_equal(nrow(clim), 5L)
  expect_equal(clim$rh_min, rep(44, 5))   # min of 46 and 44, not 100
  expect_equal(clim$u2, rep(3, 5))
})

test_that("wapor_extract_agera5_climate also handles fraction layers", {
  testthat::local_mocked_bindings(wapor_ts = mock_agera5_ts(100), .package = "Rwapor")
  clim <- wapor_extract_agera5_climate(c(30, 30, 30.5, 30.5), c("2023-01-10", "2023-01-14"))
  expect_equal(clim$rh_min, rep(44, 5))
})

test_that("the climate Kc adjustment is no longer driven by a spurious 100% RH", {
  # FAO-56 Eq. 62: delta = [0.04 (u2 - 2) - 0.004 (RHmin - 45)] (h / 3)^0.3
  testthat::local_mocked_bindings(wapor_ts = mock_agera5_ts(1), .package = "Rwapor")
  clim <- wapor_extract_agera5_climate(c(30, 30, 30.5, 30.5), c("2023-01-10", "2023-01-14"))
  real <- wapor_adjust_kc_climate(kc_mid = 1.15, u2 = clim$u2[1], rh_min = clim$rh_min[1], h = 1.0)
  # The old bug fed RH = 100, which FAO-56 clamps to 80 (with a warning)
  spurious <- suppressWarnings(
    wapor_adjust_kc_climate(kc_mid = 1.15, u2 = clim$u2[1], rh_min = 100, h = 1.0)
  )
  # delta_kc is rounded to 4 decimals by wapor_adjust_kc_climate()
  expected_delta <- (0.04 * 1 - 0.004 * (44 - 45)) * (1 / 3)^0.3
  expect_lt(abs(real$delta_kc - expected_delta), 1e-4)
  expect_gt(real$delta_kc, 0)        # RH 44 % < 45 % reference: Kc goes up
  expect_lt(spurious$delta_kc, 0)    # the bug pushed Kc down
  expect_gt(real$kc_mid_adj - spurious$kc_mid_adj, 0.1)
})
