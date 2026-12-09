# Read WOIS raster metadata

Reads dataset tags, with band tags as a fallback for missing band
vectors. Legacy `WAPORBOX_VERSION` identifies waporbox as the producer.
Untagged rasters are accepted silently. WOIS tags take precedence over
terra metadata. Units outside the WOIS vocabulary (for example from a
third-party producer) do not abort the read: a warning is issued and the
raw string is kept in `units` alongside the declared `temporal_unit`. A
recognised unit that contradicts the temporal unit is still an error.

## Usage

``` r
wapor_read_metadata(x)
```

## Arguments

- x:

  A GeoTIFF path or a
  [`terra::SpatRaster`](https://rspatial.github.io/terra/reference/SpatRaster-class.html).

## Value

A `wapor_metadata` list containing canonical fields and raw `tags`.

## Examples

``` r
r <- terra::rast(nrows = 2, ncols = 2)
wapor_read_metadata(r)
#> WOIS raster metadata: untagged 
```
