# Layer time semantics, verified against the FAO catalog and real pixel values:
#   -E  daily value                         (mm/day)
#   -D  AVERAGE DAILY rate within a dekad   (mm/day)   <- WaPOR AND AgERA5
#   -M  monthly total                       (mm/month)
#   -A  annual total                        (mm/year)
# A dekad total is therefore rate x days in the dekad, and
# sum(dekad totals) == month total, sum(month totals) == year total.

all_vars <- function() c(WAPOR3_VARS, AGERA5_VARS)

test_that("every variable's unit time matches its layer suffix", {
  expected <- c(D = "day", E = "day", M = "month", A = "year")
  vars <- all_vars()
  checked <- 0L
  for (v in names(vars)) {
    unit_time <- extract_temporal_unit(vars[[v]]$units)
    if (is.null(unit_time)) next  # states/ratios/yields carry no time basis
    tres <- utils::tail(strsplit(v, "-", fixed = TRUE)[[1]], 1)
    expect_identical(unit_time, unname(expected[tres]), info = paste(v, vars[[v]]$units))
    checked <- checked + 1L
  }
  expect_gt(checked, 50L)
})

test_that("AgERA5 dekadal layers are daily rates exactly like WaPOR dekadal layers", {
  for (v in c("AGERA5-ET0-D", "AGERA5-PF-D", "L1-RET-D", "L1-PCP-D")) {
    expect_identical(wapor_variable_metadata(v)$units, "mm/day", info = v)
    expect_identical(resolve_output_unit_conversion(v), "dekad", info = v)
    expect_identical(get_seasonal_aggregation_rule(v), "weighted_sum", info = v)
    expect_identical(get_seasonal_output_units(v), "mm", info = v)
  }
})

# Seasonal totals for a constant true rate of 2.5 mm/day. Each layer carries the
# value its catalog unit implies: D/E = the rate, M/A = rate x days of that period.
seasonal_total <- function(variable, tres, start, end, rate = 2.5) {
  plan <- wapor_plan_time_slices(start, end, avail = tres)
  value <- switch(tres,
    D = rep(rate, nrow(plan)),
    E = rep(rate, nrow(plan)),
    M = rate * plan$slice_days,
    A = rate * plan$slice_days
  )
  sum(value * get_seasonal_multiplier_values(variable, plan))
}

test_that("seasonal totals are exact at daily, dekadal, monthly and annual level", {
  rate <- 2.5
  windows <- list(
    full_months = c("2023-01-01", "2023-02-28"),
    partial_both_ends = c("2023-01-03", "2023-02-12"),
    leap_february = c("2024-02-01", "2024-02-29"),
    third_dekad_31 = c("2023-01-21", "2023-01-31"),
    third_dekad_feb = c("2023-02-21", "2023-02-28")
  )
  families <- list(
    AGERA5 = c(D = "AGERA5-ET0-D", E = "AGERA5-ET0-E", M = "AGERA5-ET0-M"),
    AGERA5_PF = c(D = "AGERA5-PF-D", E = "AGERA5-PF-E", M = "AGERA5-PF-M"),
    WAPOR = c(D = "L1-RET-D", E = "L1-RET-E", M = "L1-RET-M")
  )
  for (w in names(windows)) {
    days <- as.numeric(as.Date(windows[[w]][2]) - as.Date(windows[[w]][1])) + 1
    for (f in names(families)) {
      for (tres in names(families[[f]])) {
        got <- seasonal_total(families[[f]][[tres]], tres, windows[[w]][1], windows[[w]][2], rate)
        expect_equal(got, rate * days, tolerance = 1e-9,
                     info = paste(w, f, tres, families[[f]][[tres]]))
      }
    }
  }
  # Annual layer: a partial-year window uses the overlap fraction of the year
  got_a <- seasonal_total("AGERA5-ET0-A", "A", "2023-01-01", "2023-02-28", rate)
  expect_equal(got_a, rate * 59, tolerance = 1e-9)
  got_a_leap <- seasonal_total("L1-RET-A", "A", "2024-03-01", "2024-03-31", rate)
  expect_equal(got_a_leap, rate * 31, tolerance = 1e-9)
})

test_that("the old mm/dekad label would have under-counted AgERA5 dekads ~10x", {
  plan <- wapor_plan_time_slices("2023-01-01", "2023-01-31", avail = "D")
  correct <- sum(2.5 * get_seasonal_multiplier_values("AGERA5-ET0-D", plan))
  weight_only <- sum(2.5 * plan$weight)  # what a dekad-total label implied
  expect_equal(correct, 2.5 * 31)
  expect_equal(weight_only, 2.5 * 3)
  expect_gt(correct / weight_only, 10)
})

test_that("analysis layer multipliers treat AgERA5 and WaPOR dekads identically", {
  periods <- data.frame(
    dekad_key = c("2023-01-01", "2023-01-11", "2023-01-21"),
    n_days = c(10L, 10L, 11L)
  )
  expect_equal(get_analysis_layer_multipliers("AGERA5-ET0-D", periods), c(10, 10, 11))
  expect_equal(get_analysis_layer_multipliers("AGERA5-PF-D", periods), c(10, 10, 11))
  expect_equal(get_analysis_layer_multipliers("L1-RET-D", periods), c(10, 10, 11))
  # Daily, monthly and annual layers are already one value per slice
  one_day <- data.frame(dekad_key = "2023-01-05", n_days = 1L)
  expect_equal(get_analysis_layer_multipliers("AGERA5-ET0-E", one_day), 1)
  expect_equal(get_analysis_layer_multipliers("L1-AETI-M", periods[1, ]), 1)
  expect_equal(get_analysis_layer_multipliers("L1-AETI-A", periods[1, ]), 1)
})

make_df <- function(mean, start, days, units) {
  df <- data.frame(mean = mean, min = mean, max = mean, median = mean,
                   start_date = start, number_of_days = days)
  attr(df, "units") <- units
  df
}

test_that("wapor_convert_units is correct end to end for every source level", {
  # -D (mm/day) January 2023: dekads of 10, 10 and 11 days
  d <- make_df(rep(2, 3), c("2023-01-01", "2023-01-11", "2023-01-21"), c(10, 10, 11), "mm/day")
  expect_equal(wapor_convert_units(d, "dekad")$mean, c(20, 20, 22))
  expect_equal(sum(wapor_convert_units(d, "dekad")$mean), 2 * 31)        # dekads sum to month
  expect_equal(wapor_convert_units(d, "month")$mean, rep(62, 3))
  expect_equal(wapor_convert_units(d, "year")$mean, rep(730, 3))
  expect_equal(attr(wapor_convert_units(d, "dekad"), "units"), "mm/dekad")

  # -E (mm/day) a single day in a 28-day February
  e <- make_df(2, "2023-02-05", 1, "mm/day")
  expect_equal(wapor_convert_units(e, "month")$mean, 2 * 28)

  # -M (mm/month, a total): daily rate recovered exactly, mean dekad = 1/3
  m <- make_df(56, "2023-02-01", 28, "mm/month")
  expect_equal(wapor_convert_units(m, "day")$mean, 2)
  expect_equal(wapor_convert_units(m, "dekad")$mean, 56 / 3)
  expect_equal(wapor_convert_units(m, "year")$mean, 56 * 12)
  m31 <- make_df(62, "2023-01-01", 31, "mm/month")
  expect_equal(wapor_convert_units(m31, "day")$mean, 2)
  expect_equal(wapor_convert_units(m31, "dekad")$mean, 62 / 3)

  # -A (mm/year, a total): never collapses to a single dekad (factor 1)
  a <- make_df(730, "2023-01-01", 365, "mm/year")
  expect_equal(wapor_convert_units(a, "day")$mean, 2)
  expect_equal(wapor_convert_units(a, "dekad")$mean, 730 / 36)
  expect_equal(wapor_convert_units(a, "month")$mean, 730 / 12)
  a_leap <- make_df(732, "2024-01-01", 366, "mm/year")
  expect_equal(wapor_convert_units(a_leap, "day")$mean, 2)
})
