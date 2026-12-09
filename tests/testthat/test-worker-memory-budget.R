# Parallel workers each carry an R + terra baseline (ISS-20261124-001).
# These tests pass `workers` directly, so no worker process is started.

mock_free_ram <- function(gb) {
  testthat::local_mocked_bindings(
    free_RAM = function(...) gb * 1024^2, # terra reports kilobytes
    .package = "terra", .env = parent.frame()
  )
}

test_that("a single worker keeps the plain half-of-free-RAM budget", {
  withr::local_options(Rwapor.memory_budget_mb = NULL)
  mock_free_ram(16)
  expect_equal(Rwapor:::.wapor_memory_budget_bytes(1), 16 * 1024^3 * 0.5)
})

test_that("extra workers pay their baseline before the allowance is split", {
  withr::local_options(Rwapor.memory_budget_mb = NULL, Rwapor.worker_baseline_mb = 450)
  mock_free_ram(16)
  total <- 16 * 1024^3 * 0.5
  expect_equal(Rwapor:::.wapor_memory_budget_bytes(4), total / 4 - 450 * 1024^2)
  # More workers never raise the per-worker data budget.
  expect_lt(Rwapor:::.wapor_memory_budget_bytes(8), Rwapor:::.wapor_memory_budget_bytes(4))
})

test_that("the per-worker budget never drops below the floor", {
  withr::local_options(Rwapor.memory_budget_mb = NULL, Rwapor.worker_baseline_mb = 450)
  mock_free_ram(2)
  expect_equal(Rwapor:::.wapor_memory_budget_bytes(16), 64 * 1024^2)
})

test_that("an explicit memory budget is still split evenly (unchanged)", {
  withr::local_options(Rwapor.memory_budget_mb = 1024)
  expect_equal(Rwapor:::.wapor_memory_budget_bytes(4), 1024 * 1024^2 / 4)
})

test_that("an invalid baseline option falls back to the default", {
  withr::local_options(Rwapor.worker_baseline_mb = -5)
  expect_equal(Rwapor:::.wapor_worker_baseline_bytes(), 450 * 1024^2)
})

test_that("too many workers for free RAM warn with a suggested count", {
  withr::local_options(Rwapor.worker_baseline_mb = 450)
  mock_free_ram(4)
  expect_warning(
    Rwapor:::.wapor_check_worker_memory(8, 128 * 1024^2),
    "8 workers are projected"
  )
  expect_silent(Rwapor:::.wapor_check_worker_memory(1, 128 * 1024^2))
  expect_silent(Rwapor:::.wapor_check_worker_memory(2, 128 * 1024^2))
})

test_that("the planner carries the worker count and a shrunken budget into the plan", {
  withr::local_options(Rwapor.memory_budget_mb = NULL, Rwapor.worker_baseline_mb = 450)
  mock_free_ram(8)
  n <- 20000
  plan <- Rwapor:::.wapor_plan_core(n, n, n * n, 18, workers = 4, processing = "tiled")
  expect_equal(plan$workers, 4L)
  expect_equal(plan$budget_bytes, 8 * 1024^3 * 0.5 / 4 - 450 * 1024^2)
  serial <- Rwapor:::.wapor_plan_core(n, n, n * n, 18, workers = 1, processing = "tiled")
  expect_lt(plan$tile_size, serial$tile_size)
})
