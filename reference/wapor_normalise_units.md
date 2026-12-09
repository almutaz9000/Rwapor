# Normalise WOIS units and temporal basis

Resolve the WOIS v1 unit vocabulary and check explicit time bases for
conflicts.

## Usage

``` r
wapor_normalise_units(units, temporal_unit = NULL)
```

## Arguments

- units:

  A single unit string, canonical or a recognised alias.

- temporal_unit:

  Optional one of day, dekad, month, year, season or none.

## Value

A list with canonical `units` and `temporal_unit`.

## Examples

``` r
wapor_normalise_units("mm/season")
#> $units
#> [1] "mm"
#> 
#> $temporal_unit
#> [1] "season"
#> 
```
