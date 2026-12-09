# wapor_date_info() was rewritten from lubridate to base dates (about 40x faster).
# Values below are checked by hand, including leap years and the variable-length D3.

info <- function(name, tres) wapor_date_info(paste0("https://x/", name), tres)

test_that("dekads: D1/D2 are 10 days and D3 runs to the end of the month", {
  d1 <- info("WAPOR-3.L1-AETI-D.2023-01-D1.tif", "D")
  expect_equal(c(d1$start_date, d1$end_date), c("2023-01-01", "2023-01-10"))
  expect_equal(d1$number_of_days, 10)
  d2 <- info("WAPOR-3.L1-AETI-D.2023-01-D2.tif", "D")
  expect_equal(c(d2$start_date, d2$end_date), c("2023-01-11", "2023-01-20"))
  expect_equal(d2$number_of_days, 10)
  expected_d3 <- c("2023-01" = 11, "2023-02" = 8, "2024-02" = 9, "2023-04" = 10,
                   "2100-02" = 8, "2000-02" = 9)
  for (ym in names(expected_d3)) {
    d3 <- info(sprintf("WAPOR-3.L1-AETI-D.%s-D3.tif", ym), "D")
    expect_equal(d3$number_of_days, unname(expected_d3[ym]), info = ym)
    expect_equal(d3$start_date, paste0(ym, "-21"), info = ym)
  }
})

test_that("dekad numbering without the D prefix and compact YYYYMMDD names parse the same", {
  expect_equal(info("layer.2023-02-3.tif", "D")$end_date, "2023-02-28")
  c8 <- info("layer.20240221.tif", "D")
  expect_equal(c8$start_date, "2024-02-21")
  expect_equal(c8$end_date, "2024-02-29")
  expect_equal(c8$number_of_days, 9)
})

test_that("monthly, annual and daily names", {
  m <- info("WAPOR-3.L1-AETI-M.2024-02.tif", "M")
  expect_equal(c(m$start_date, m$end_date), c("2024-02-01", "2024-02-29"))
  expect_equal(m$number_of_days, 29)
  a <- info("WAPOR-3.L1-AETI-A.2023.tif", "A")
  expect_equal(c(a$start_date, a$end_date), c("2023-01-01", "2023-12-31"))
  expect_equal(a$number_of_days, 365)
  e <- info("AGERA5-ET0-E.2023-07-15.tif", "E")
  expect_equal(c(e$start_date, e$end_date), c("2023-07-15", "2023-07-15"))
  expect_equal(e$number_of_days, 1)
})

test_that("the three dekads of every month in 2000-2031 add up to the days in that month", {
  months <- seq(as.Date("2000-01-01"), as.Date("2031-12-01"), by = "month")
  ym <- format(months, "%Y-%m")
  total <- vapply(ym, function(x) {
    sum(vapply(1:3, function(k) info(sprintf("f.%s-D%d.tif", x, k), "D")$number_of_days, numeric(1)))
  }, numeric(1))
  expected <- vapply(months, function(m) {
    as.numeric(format(seq(m, by = "month", length.out = 2)[2] - 1, "%d"))
  }, numeric(1))
  expect_equal(unname(total), expected)
})

test_that("unparseable names keep their classic error messages", {
  expect_error(info("f.2023-01-D9.tif", "D"), "Unknown dekad format: D9")
  expect_error(info("f.2023.tif", "D"), "Cannot parse date from URL for Dekadal data")
  expect_error(info("f.2023.tif", "M"), "Cannot parse date from URL for Monthly data")
  expect_error(wapor_date_info("x.tif", "Q"), "Invalid temporal resolution")
})
