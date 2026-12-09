make_scaled_tif <- function(raw, scale = 0.1, offset = 0, nodata = -9999) {
  r <- terra::rast(nrows = 2, ncols = 2, vals = raw)
  path <- tempfile(fileext = ".tif")
  # Write raw integers + scale/offset the way WaPOR COGs store them.
  terra::writeRaster(r, path, overwrite = TRUE, datatype = "INT4S", NAflag = nodata)
  r2 <- terra::rast(path)
  terra::scoff(r2) <- cbind(scale, offset)
  path2 <- tempfile(fileext = ".tif")
  terra::writeRaster(r2, path2, overwrite = TRUE, datatype = "INT4S", NAflag = nodata)
  path2
}

test_that("sentinel nodata is masked before scale/offset is applied", {
  skip_if_not_installed("terra")
  path <- make_scaled_tif(c(100, -9999, 250, 300), scale = 0.1, offset = 5)
  r <- terra::rast(path)
  det <- .wapor_detach_source_scale(r)
  raw <- as.numeric(terra::values(det$raster))
  # The sentinel is already NA in the raw values: scale/offset can never turn it
  # into a plausible number such as -9999 * 0.1 + 5 = -994.9.
  expect_true(is.na(raw[2]))
  scaled <- as.numeric(terra::values(.wapor_apply_source_scale(det$raster, det$scale, det$offset)))
  expect_true(is.na(scaled[2]))
  expect_false(any(scaled < -900, na.rm = TRUE))
  expect_equal(scaled[-2], raw[-2] * det$scale[1] + det$offset[1])
})

test_that("detaching scale/offset is a no-op for unscaled rasters and keeps NA", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, vals = c(1, NA, 3, 4))
  det <- .wapor_detach_source_scale(r)
  expect_equal(det$scale, 1)
  expect_equal(det$offset, 0)
  expect_identical(.wapor_apply_source_scale(det$raster, det$scale, det$offset), det$raster)
})

test_that("NA written with NAflag -9999 round-trips to NA, and real values are untouched", {
  skip_if_not_installed("terra")
  r <- terra::rast(nrows = 2, ncols = 2, vals = c(0, NA, -5, 12.5))
  path <- tempfile(fileext = ".tif")
  terra::writeRaster(r, path, overwrite = TRUE, NAflag = -9999)
  back <- as.numeric(terra::values(terra::rast(path)))
  expect_equal(back, c(0, NA, -5, 12.5))
  expect_false(any(back %in% -9999, na.rm = TRUE))
})

test_that("crop-class extraction drops sentinel nodata codes but keeps real classes", {
  skip_if_not_installed("terra")
  m <- terra::rast(nrows = 20, ncols = 20,
                   vals = rep(c(41, 42, 255, 0, -9999), each = 80))
  classes <- wapor_extract_crop_classes(m, min_pixels = 10)
  codes <- if (is.data.frame(classes)) classes[[1]] else classes
  expect_true(all(c(41, 42) %in% codes))
  expect_false(any(c(255, 0, -9999) %in% codes))
})

test_that("zonal weights finer than the data grid are averaged (exact area fraction)", {
  skip_if_not_installed("terra")
  skip_if_not_installed("sf")
  set.seed(7)
  mk <- function(n, ext = 1000) terra::rast(nrows = n, ncols = n, xmin = 0, xmax = ext,
                                            ymin = 0, ymax = ext, crs = "EPSG:32636")
  r <- mk(10); vals <- seq_len(100) * 1.0; terra::values(r) <- vals
  names(r) <- "x"; terra::units(r) <- "mm"
  w <- mk(100); terra::values(w) <- as.numeric(stats::runif(10000) < 0.3)
  frac <- as.numeric(terra::values(terra::aggregate(w, 10, "mean")))
  exact <- sum(vals * frac) / sum(frac) # weighted mean with exact area fractions
  zone <- sf::st_sf(id = "a", geometry = sf::st_as_sfc(sf::st_bbox(
    c(xmin = 0, ymin = 0, xmax = 1000, ymax = 1000), crs = 32636)))
  res <- wapor_zonal_stats(r, zone, id = "id", stats = "mean", weights = w, aoi = FALSE)
  got <- res$value[res$stat == "mean"]
  expect_equal(got, exact, tolerance = 1e-6)
  # Bilinear would not reproduce it, so this really exercises the averaging path.
  bil <- as.numeric(terra::values(terra::resample(w, r, method = "bilinear")))
  expect_gt(abs(sum(vals * bil) / sum(bil) - exact), 1e-6)
})

test_that("weights outside [0, 1] are still rejected after resampling", {
  skip_if_not_installed("terra")
  skip_if_not_installed("sf")
  r <- terra::rast(nrows = 4, ncols = 4, xmin = 0, xmax = 400, ymin = 0, ymax = 400,
                   crs = "EPSG:32636", vals = 1)
  names(r) <- "x"; terra::units(r) <- "mm"
  w <- terra::rast(nrows = 8, ncols = 8, xmin = 0, xmax = 400, ymin = 0, ymax = 400,
                   crs = "EPSG:32636", vals = 2)
  zone <- sf::st_sf(id = "a", geometry = sf::st_as_sfc(sf::st_bbox(
    c(xmin = 0, ymin = 0, xmax = 400, ymax = 400), crs = 32636)))
  expect_error(wapor_zonal_stats(r, zone, id = "id", stats = "mean", weights = w, aoi = FALSE),
               "between 0 and 1")
})
