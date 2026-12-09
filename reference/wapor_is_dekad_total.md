# Test whether metadata describes dekad totals

Test whether metadata describes dekad totals

## Usage

``` r
wapor_is_dekad_total(meta)
```

## Arguments

- meta:

  A `wapor_metadata` object.

## Value

`TRUE` if its temporal unit is dekad, otherwise `FALSE`.

## Examples

``` r
wapor_is_dekad_total(wapor_read_metadata(terra::rast(nrows = 2, ncols = 2)))
#> [1] FALSE
```
