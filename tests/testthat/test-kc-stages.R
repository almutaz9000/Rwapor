test_that(".wapor_kc_stage_lengths keeps standard stages when the season is long enough", {
  st <- .wapor_kc_stage_lengths(150, 30, 50, 30)
  expect_false(st$scaled)
  expect_identical(st$l_ini, 30L)
  expect_identical(st$l_mid, 50L)
  expect_identical(st$l_late, 30L)
  expect_identical(st$l_dev, 40L)

  # Exactly the standard length: no development days left over
  st <- .wapor_kc_stage_lengths(110, 30, 50, 30)
  expect_false(st$scaled)
  expect_identical(st$l_dev, 0L)
})

test_that(".wapor_kc_stage_lengths scales stages with the documented 10-day reserve", {
  # 60 / (110 + 10) = 0.5 -> 15 / 25 / 15 = 55, leaving 5 development days
  st <- .wapor_kc_stage_lengths(60, 30, 50, 30)
  expect_true(st$scaled)
  expect_identical(c(st$l_ini, st$l_mid, st$l_late, st$l_dev), c(15L, 25L, 15L, 5L))
  expect_identical(.WAPOR_KC_DEV_RESERVE_DAYS, 10L)
})

test_that(".wapor_kc_stage_lengths never exceeds the season and never goes negative", {
  grid <- expand.grid(
    td = c(5, 15, 30, 60, 90, 109, 110, 111, 150),
    l_ini = c(20, 30), l_mid = c(40, 50), l_late = c(20, 30),
    KEEP.OUT.ATTRS = FALSE
  )
  for (i in seq_len(nrow(grid))) {
    g <- grid[i, ]
    st <- .wapor_kc_stage_lengths(g$td, g$l_ini, g$l_mid, g$l_late)
    total <- st$l_ini + st$l_dev + st$l_mid + st$l_late
    info <- paste(g, collapse = "/")
    expect_gte(st$l_dev, 0L)
    expect_gte(st$l_ini, 1L)
    expect_gte(st$l_mid, 1L)
    expect_gte(st$l_late, 0L)
    expect_identical(total, as.integer(g$td), info = info)
  }
})

test_that("the overflow fallback gives a proportional split with no development stage", {
  # 2-day season: the 1-day floors on all three stages (sum 3) overshoot, so the
  # helper falls back to a proportional split with no development stage.
  st <- .wapor_kc_stage_lengths(2, 20, 40, 20)
  expect_true(st$scaled)
  expect_identical(st$l_dev, 0L)
  expect_identical(st$l_ini + st$l_mid + st$l_late, 2L)

  # 5-day season stays on the normal scaled path and keeps a development day
  st <- .wapor_kc_stage_lengths(5, 20, 40, 20)
  expect_true(st$scaled)
  expect_identical(c(st$l_ini, st$l_mid, st$l_late, st$l_dev), c(1L, 2L, 1L, 1L))
})

test_that("wapor_build_kc_by_class matches the shared stage helper", {
  ca <- data.frame(class_value = 1L, kc_ini = 0.4, kc_mid = 1.15, kc_end = 0.5,
                   l_ini_days = 30, l_mid_days = 50, l_late_days = 30)
  kc <- suppressWarnings(wapor_build_kc_by_class(ca, 60))[["1"]]
  st <- .wapor_kc_stage_lengths(60, 30, 50, 30)
  expected <- wapor_build_kc(kc_ini = 0.4, kc_mid = 1.15, kc_end = 0.5,
                             l_ini = st$l_ini, l_dev = st$l_dev,
                             l_mid = st$l_mid, l_late = st$l_late)
  expect_equal(kc, expected)
  expect_warning(wapor_build_kc_by_class(ca, 60), "shorter than sum of standard stages")
})
