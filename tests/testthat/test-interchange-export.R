test_that("offline exports carry interoperable WOIS tags", {
  root <- withr::local_tempdir()
  in_dir <- file.path(root, "inputs")
  out_dir <- file.path(root, "exports")
  dir.create(in_dir, recursive = TRUE)

  make_r <- function(vals) {
    r <- terra::rast(
      nrows = 4, ncols = 4,
      xmin = 30, xmax = 32, ymin = 30, ymax = 32,
      crs = "EPSG:4326"
    )
    terra::values(r) <- vals
    r
  }

  dates <- c("2022-01-01", "2022-01-11", "2022-01-21")
  vars <- list(
    "L1-AETI-D" = c(2.0, 2.5, 3.0),
    "L1-RET-D"  = c(4.0, 4.0, 4.5),
    "L1-PCP-D"  = c(1.0, 2.0, 1.5),
    "L1-NPP-D"  = c(3.5, 4.0, 4.5),
    "L1-T-D"    = c(1.5, 2.0, 2.2)
  )

  for (v in names(vars)) {
    v_dir <- file.path(in_dir, v)
    dir.create(v_dir, recursive = TRUE)
    for (i in seq_along(dates)) {
      base_val <- vars[[v]][[i]]
      vals <- seq(base_val, by = 0.05, length.out = 16)
      p <- file.path(v_dir, sprintf("WAPOR-3.%s.%s.tif", v, dates[[i]]))
      terra::writeRaster(make_r(vals), p, overwrite = TRUE)
    }
  }

  mask_vals <- c(rep(1L, 8), rep(2L, 6), NA_integer_, NA_integer_)
  crop_mask <- make_r(mask_vals)
  season_start <- make_r(rep(1L, 16))
  season_end <- make_r(rep(31L, 16))

  crop_params <- data.frame(
    class_value = c(1L, 2L),
    crop_label = c("Wheat", "Maize"),
    kc_ini = c(0.4, 0.5),
    kc_mid = c(1.15, 1.10),
    kc_end = c(0.6, 0.5),
    l_ini_days = c(10L, 10L),
    l_mid_days = c(10L, 10L),
    l_late_days = c(11L, 11L),
    HI = c(0.40, 0.45),
    MC = c(0.15, 0.12),
    fc = c(0.45, 0.45),
    AOT = c(0.80, 0.85),
    stringsAsFactors = FALSE
  )

  req_indicators <- c(
    "agg_aeti", "agg_ret", "agg_pcp", "agg_peff", "agg_npp", "agg_t",
    "etc", "adequacy_etc", "adequacy_p95", "beneficial_fraction",
    "green_water", "blue_water", "et_rain", "rainfall_surplus",
    "agg_biomass_kg", "agg_biomass_t", "yield_npp", "cwp_bwp",
    "nir", "nbwp", "cv_aeti", "theil_aeti"
  )

  config <- list(
    period = c("2022-01-01", "2022-01-31"),
    ref_year = 2022L,
    aeti_var = "L1-AETI-D",
    ret_var = "L1-RET-D",
    precip_var = "L1-PCP-D",
    npp_var = "L1-NPP-D",
    t_var = "L1-T-D",
    data_source = "local",
    folder = in_dir,
    indicators = req_indicators,
    use_crop_mask = TRUE,
    use_season_rasters = TRUE,
    incremental = FALSE,
    processing = "memory"
  )

  res <- wapor_run_seasonal_analysis(
    config = config,
    crop_params = crop_params,
    rasters = list(
      crop_mask = crop_mask,
      season_start = season_start,
      season_end = season_end
    )
  )

  res$dekadal_stacks <- list(custom = make_r(rep(2, 16)))
  wapor_export_analysis_outputs(res, out_dir, indicators = req_indicators,
                                season_label = "S2022", include_dekadal = TRUE)
  season_dir <- file.path(out_dir, "S2022")
  paths <- list.files(file.path(season_dir, "seasonal_rasters"), "[.]tif$", full.names = TRUE)
  ids <- c("agg_aeti", "agg_ret", "agg_pcp", "agg_peff", "agg_npp", "agg_t", "etc",
           "adequacy_etc", "adequacy_p95", "beneficial_fraction", "green_water",
           "blue_water", "et_rain", "rainfall_surplus", "agg_biomass_kg", "agg_biomass_t",
           "yield_npp", "cwp_bwp", "nir", "nbwp")
  if (requireNamespace("yaml", quietly = TRUE)) {
    spec_path <- system.file("spec", "indicators.yaml", package = "Rwapor")
    if (!nzchar(spec_path)) spec_path <- testthat::test_path("..", "..", "inst", "spec", "indicators.yaml")
    spec <- yaml::read_yaml(spec_path)
    ids <- vapply(spec$indicators, function(x) x$id, character(1))
  }
  expect_gt(length(paths), 10L)
  for (path in paths) {
    meta <- wapor_read_metadata(path)
    expect_true(meta$tagged, info = basename(path))
    expect_identical(meta$producer, "rwapor")
    expect_identical(meta$content, "indicator")
    expect_identical(meta$temporal_unit, "season")
    expect_true(meta$indicator %in% ids)
    expect_identical(meta$units,
                     wapor_normalise_units(terra::units(terra::rast(path)), "season")$units)
  }
  aeti <- file.path(season_dir, "seasonal_rasters", "S2022_seasonal_aeti.tif")
  expect_identical(terra::units(terra::rast(aeti)), "mm")
  untagged <- file.path(root, "untagged.tif")
  terra::writeRaster(res$seasonal_aeti$raster, untagged, datatype = "FLT4S")
  expect_equal(terra::values(terra::rast(aeti)), terra::values(terra::rast(untagged)))
  unknown <- file.path(season_dir, "dekadal_stacks", "S2022_dekadal_custom.tif")
  expect_false(wapor_read_metadata(unknown)$tagged)
  monthly <- list.files(file.path(season_dir, "monthly_rasters"), "[.]tif$",
                        recursive = TRUE, full.names = TRUE)
  expect_gt(length(monthly), 0L)
  for (path in monthly) expect_identical(wapor_read_metadata(path)$temporal_unit, "month")
  cog_dir <- file.path(root, "cog")
  wapor_export_analysis_outputs(res, cog_dir, indicators = req_indicators, cog = TRUE,
                                include_monthly = FALSE)
  cog <- file.path(cog_dir, "seasonal_rasters", "analysis_seasonal_aeti.tif")
  expect_true(wapor_read_metadata(cog)$tagged)
  expect_identical(wapor_read_metadata(cog)$indicator, "agg_aeti")
})

test_that("stamping failure warns and leaves a valid untagged raster", {
  r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
  out <- withr::local_tempdir()
  testthat::local_mocked_bindings(wapor_write_wois_tags = function(...) stop("forced"))
  expect_warning(wapor_export_analysis_outputs(list(seasonal_pcp = r), out,
                                               include_monthly = FALSE),
                 "seasonal_pcp.*forced")
  path <- file.path(out, "seasonal_rasters", "analysis_seasonal_pcp.tif")
  expect_false(wapor_read_metadata(path)$tagged)
  expect_equal(as.vector(terra::values(terra::rast(path))), 1:4)
})
