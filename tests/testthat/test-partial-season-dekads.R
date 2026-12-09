test_that("the dekad table clips n_days to the window but keeps the full-dekad key", {
  tbl <- build_dekad_table("2023-01-05", "2023-01-25")
  expect_equal(tbl$n_days, c(6L, 10L, 5L))
  expect_equal(as.character(tbl$dekad_key), c("2023-01-01", "2023-01-11", "2023-01-21"))
  # The clipped days always add up to the window length, across months and years.
  for (w in list(c("2023-01-05", "2023-03-17"), c("2024-02-01", "2024-02-29"),
                 c("2023-12-25", "2024-01-04"), c("2023-01-31", "2023-01-31"))) {
    t <- build_dekad_table(w[1], w[2])
    expect_equal(sum(t$n_days), as.integer(as.Date(w[2]) - as.Date(w[1])) + 1L)
    expect_true(all(t$n_days >= 1L))
  }
})

test_that(".wapor_full_dekad_days gives 10/10/(dim-20) including leap February", {
  expect_equal(.wapor_full_dekad_days(c("2023-01-01", "2023-01-11", "2023-01-21")), c(10, 10, 11))
  expect_equal(.wapor_full_dekad_days(c("2023-02-21", "2024-02-21")), c(8, 9))
  expect_equal(.wapor_full_dekad_days(c("2023-04-21", "2023-12-21")), c(10, 11))
})

test_that("raw rate layers give exactly rate x overlap days on a clipped window", {
  tbl <- build_dekad_table("2023-01-05", "2023-01-25")
  mult <- get_analysis_layer_multipliers("L2-AETI-D", tbl)
  expect_equal(mult, tbl$n_days)
  # Season covers the whole window: fraction 1 in each (clipped) dekad.
  expect_equal(sum(2 * mult * 1), 2 * 21)
})

make_dekad_files <- function(tbl, rate, units, tag = TRUE) {
  full_n <- .wapor_full_dekad_days(tbl$dekad_key)
  vapply(seq_len(nrow(tbl)), function(i) {
    r <- terra::rast(nrows = 2, ncols = 2, vals = rate * full_n[i])
    key <- as.Date(tbl$dekad_key[i])
    if (tag) {
      r <- wapor_write_wois_tags(r, variable = "L2-AETI-D", units = units,
        temporal_unit = "dekad", band_start_dates = as.character(key),
        band_end_dates = as.character(key + full_n[i] - 1L), band_number_of_days = full_n[i])
    } else {
      terra::units(r) <- units
    }
    p <- tempfile(fileext = ".tif")
    terra::writeRaster(r, p)
    p
  }, character(1))
}

test_that("pre-converted dekad-total files do not overcount a clipped first or last dekad", {
  skip_if_not_installed("terra")
  rate <- 2
  for (win in list(c("2023-01-05", "2023-01-25"),  # clips first and last dekad
                   c("2023-01-11", "2023-01-20"),  # exactly one full dekad
                   c("2023-01-01", "2023-01-31"),  # all full dekads
                   c("2023-01-28", "2023-02-03"))) { # clips across a month boundary
    tbl <- build_dekad_table(win[1], win[2])
    truth <- rate * (as.integer(as.Date(win[2]) - as.Date(win[1])) + 1L)
    for (tag in c(TRUE, FALSE)) {
      files <- make_dekad_files(tbl, rate, "mm/dekad", tag = tag)
      mult <- get_analysis_layer_multipliers("L2-AETI-D", tbl, files)
      full_n <- .wapor_full_dekad_days(tbl$dekad_key)
      # Season covers the window, so each weight is 1; layer value is the full-dekad total.
      expect_equal(sum(rate * full_n * mult), truth,
                   info = paste(win, collapse = ".."))
    }
  }
})

test_that("rate layers and dekad-total layers agree for the same partial season", {
  skip_if_not_installed("terra")
  tbl <- build_dekad_table("2023-03-08", "2023-04-14")
  rate <- 3.5
  # Season covers day 10 of the first dekad onwards: weights = overlap / clipped n_days.
  w <- c(0.6, 1, 1, 0.3, 1, 0.8)[seq_len(nrow(tbl))]
  rate_total <- sum(rate * get_analysis_layer_multipliers("L2-AETI-D", tbl) * w)
  files <- make_dekad_files(tbl, rate, "mm/dekad")
  full_n <- .wapor_full_dekad_days(tbl$dekad_key)
  tot_total <- sum(rate * full_n * get_analysis_layer_multipliers("L2-AETI-D", tbl, files) * w)
  expect_equal(tot_total, rate_total)
})

test_that("season weights x clipped n_days equal the overlap days raster", {
  skip_if_not_installed("terra")
  s <- terra::rast(nrows = 2, ncols = 2, vals = c(10, 15, 30, 1))   # season start DOY
  e <- terra::rast(nrows = 2, ncols = 2, vals = c(40, 18, 60, 90))   # season end DOY
  sw <- wapor_build_season_weights("2023-01-05", "2023-01-25", s, e, 2023)
  n <- sw$dekad_table$n_days
  for (i in seq_along(n)) {
    expect_equal(as.numeric(terra::values(sw$weights[[i]])) * n[i],
                 as.numeric(terra::values(sw$days[[i]])))
  }
  # Seasonal day count inside the window = days overlap per pixel: [10,25]=16, [15,18]=4,
  # [30,60] outside = 0, [1,90] covers the whole 21-day window.
  expect_equal(as.numeric(terra::values(Reduce(`+`, as.list(sw$days)))), c(16, 4, 0, 21))
})
