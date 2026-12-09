test_that("inst/spec/units.yaml is in sync with .wois_units", {
  skip_if_not_installed("yaml")

  spec_path <- system.file("spec", "units.yaml", package = "Rwapor")
  if (!nzchar(spec_path)) {
    spec_path <- testthat::test_path("..", "..", "inst", "spec", "units.yaml")
  }
  skip_if_not(file.exists(spec_path), "units.yaml not found")

  spec <- yaml::read_yaml(spec_path)
  yaml_ids <- vapply(spec$canonical_units, function(x) as.character(x$id), character(1))

  expect_setequal(yaml_ids, names(.wois_units))

  for (u in spec$canonical_units) {
    id <- as.character(u$id)
    yaml_aliases <- as.character(unlist(u$aliases))
    expect_setequal(yaml_aliases, .wois_units[[id]])
  }
})

test_that("every canonical unit and alias normalises to its canonical form", {
  for (id in names(.wois_units)) {
    expect_identical(wapor_normalise_units(id)$units, id)
    for (alias in .wois_units[[id]]) {
      expect_identical(wapor_normalise_units(alias)$units, id, info = alias)
    }
  }
})
