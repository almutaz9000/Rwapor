# Add WOIS tags to a raster

Adds dataset and band metadata in memory. Write the returned raster
using
[`terra::writeRaster()`](https://rspatial.github.io/terra/reference/writeRaster.html)
to persist it. Values and scale are not modified.

## Usage

``` r
wapor_write_wois_tags(
  x,
  content = c("variable", "indicator"),
  variable = NULL,
  indicator = NULL,
  units,
  temporal_unit,
  unit_conversion = NULL,
  source = NULL,
  source_units = NULL,
  source_scale = NULL,
  start_date = NULL,
  end_date = NULL,
  band_start_dates = NULL,
  band_end_dates = NULL,
  band_number_of_days = NULL,
  run_id = NULL,
  scale_applied = TRUE
)
```

## Arguments

- x:

  A
  [`terra::SpatRaster`](https://rspatial.github.io/terra/reference/SpatRaster-class.html).

- content:

  Either `"variable"` or `"indicator"`.

- variable, indicator:

  Identifier appropriate to `content`.

- units:

  Canonical WOIS unit string.

- temporal_unit:

  Canonical temporal basis.

- unit_conversion:

  Optional description of a time-basis conversion.

- source, source_units, source_scale:

  Optional source and original units and scale.

- start_date, end_date:

  Optional ISO dates covering the raster.

- band_start_dates, band_end_dates:

  Optional ISO dates, one per layer.

- band_number_of_days:

  Optional integer day counts, one per layer.

- run_id:

  Optional run identifier.

- scale_applied:

  Whether the scale factor has already been applied.

## Value

The modified `SpatRaster`.

## Examples

``` r
r <- terra::rast(nrows = 2, ncols = 2, vals = 1:4)
r <- wapor_write_wois_tags(r, variable = "AETI", units = "mm/day",
                           temporal_unit = "day")
```
