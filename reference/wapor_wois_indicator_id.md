# Resolve WOIS indicator identifiers

Unverified waporbox identifiers are returned unchanged with an
attribute.

## Usage

``` r
wapor_wois_indicator_id(id)
```

## Arguments

- id:

  A single indicator identifier.

## Value

The identifier, with `wois_alias = "unverified"` when applicable.

## Examples

``` r
wapor_wois_indicator_id("agg_aeti")
#> [1] "agg_aeti"
```
