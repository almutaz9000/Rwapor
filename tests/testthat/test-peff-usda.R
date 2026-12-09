test_that("USDA-SCS Peff: raster and numeric implementations agree and match hand values", {
  skip_if_not_installed("terra")
  p <- c(0, 10, 50, 125, 249.9, 250, 250.1, 300, 600)
  # Hand values: P(125-0.2P)/125 up to 250 mm, 125 + 0.1P above.
  expected <- c(0, 9.84, 46, 100, 149.98, 150, 150.01, 155, 185)
  expect_equal(wapor_math_peff_usda(p), expected, tolerance = 1e-3)
  r <- terra::rast(nrows = 3, ncols = 3, vals = p)
  expect_equal(as.numeric(terra::values(.wapor_usda_peff(r))), expected, tolerance = 1e-3)
  expect_equal(.wapor_usda_peff(p), expected, tolerance = 1e-3)
  # Continuous at the 250 mm break and never above rainfall below it.
  expect_equal(wapor_math_peff_usda(250), 150)
  expect_equal(wapor_math_peff_usda(250), 125 + 0.1 * 250)
  expect_true(all(wapor_math_peff_usda(p[p <= 250]) <= p[p <= 250] + 1e-9))
})

test_that("monthly Peff raster helper equals the numeric formula", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, vals = c(0, 100, 250, 400))
  expect_equal(as.numeric(terra::values(.wapor_usda_peff(r))),
               wapor_math_peff_usda(c(0, 100, 250, 400)), tolerance = 1e-9)
})

test_that("peff_green_blue warns when it must fall back to seasonal splits", {
  skip_if_not_installed("terra")
  r <- function(v) terra::rast(nrows = 2, ncols = 2, vals = v)
  ctx <- new.env()
  ctx$indicators <- c("green_water", "blue_water")
  ctx$results <- list(
    monthly_pcp  = list(rasters = list("2023-01" = r(310), "2023-02" = r(0))),
    seasonal_aeti = list(raster = r(171))
  )
  expect_warning(
    wapor_get_indicator_step("peff_green_blue")(ctx),
    "SEASONAL totals"
  )
  expect_false(is.null(ctx$results$green_water))
})

test_that("peff_green_blue warns instead of silently dropping the indicator with no AETI", {
  skip_if_not_installed("terra")
  r <- function(v) terra::rast(nrows = 2, ncols = 2, vals = v)
  ctx <- new.env()
  ctx$indicators <- "green_water"
  ctx$results <- list(monthly_pcp = list(rasters = list("2023-01" = r(100))))
  expect_warning(
    wapor_get_indicator_step("peff_green_blue")(ctx),
    "cannot be computed"
  )
  expect_null(ctx$results$green_water)
})

test_that("monthly split does not warn when monthly AETI is present", {
  skip_if_not_installed("terra")
  r <- function(v) terra::rast(nrows = 2, ncols = 2, vals = v)
  ctx <- new.env()
  ctx$indicators <- c("green_water", "blue_water")
  ctx$results <- list(
    monthly_pcp  = list(rasters = list("2023-01" = r(310), "2023-02" = r(0))),
    monthly_aeti = list(rasters = list("2023-01" = r(31), "2023-02" = r(140))),
    seasonal_aeti = list(raster = r(171))
  )
  # Raster-compatibility metadata warnings (unitless mock rasters) are unrelated.
  msgs <- character()
  withCallingHandlers(
    wapor_get_indicator_step("peff_green_blue")(ctx),
    warning = function(w) {
      msgs <<- c(msgs, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_false(any(grepl("SEASONAL totals|cannot be computed", msgs)))
  expect_false(is.null(ctx$results$green_water))
})
