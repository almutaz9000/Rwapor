# Convert DataFrame Values Between Temporal Units

Converts statistical values (mean, min, max, median) in a data frame
from one temporal unit to another. Commonly used to convert dekadal
values to monthly or annual totals.

## Usage

``` r
wapor_convert_units(df, unit_conversion)
```

## Arguments

- df:

  A data.frame containing columns to convert. Must have:

  - At least one of: `mean`, `min`, `max`, `median`

  - `start_date`: Date string for calculating conversion factors

  - `number_of_days`: Number of days in the source period

  Must also have a `units` attribute specifying the source unit (e.g.,
  "mm/day", "mm/dekad").

- unit_conversion:

  Character. Target temporal unit. One of:

  - "none": No conversion (returns input unchanged)

  - "day": Convert to daily rate

  - "dekad": Convert to 10-day total

  - "month": Convert to monthly total

  - "year": Convert to annual total

## Value

The input data.frame with converted values. The following attributes are
updated:

- `units`: New unit string (e.g., "mm/month")

- `original_units`: Original unit string before conversion

## Details

**Layer time semantics.** WaPOR and AgERA5 `-E` (daily) and `-D`
(dekadal) layers are daily rates in `mm/day` (a `-D` pixel is the
*average daily* value within the dekad), `-M` layers are monthly totals
in `mm/month` and `-A` layers are annual totals in `mm/year`. A dekad
total is therefore `rate x number_of_days`, the dekads of a month sum to
the monthly total, and the months of a year sum to the annual total.

Conversion factors (`number_of_days` is the length of the *source*
period):

- day -\> dekad: multiply by `number_of_days` (8-11 days)

- day -\> month: multiply by the days in the month

- day -\> year: multiply by 365 (366 in a leap year)

- dekad -\> day: divide by `number_of_days`

- dekad -\> month: multiply by `days_in_month / number_of_days`, i.e.
  the dekad's rate extrapolated over the real month length (this equals
  3 only for a 10-day dekad in a 30-day month)

- dekad -\> year: multiply by `days_in_year / number_of_days`

- month -\> day: divide by the days in the month

- month -\> dekad: multiply by 1/3 (a month always has three dekads)

- month -\> year: multiply by 12 (nominal twelve equal months)

- year -\> day: divide by 365 (366 in a leap year)

- year -\> month: multiply by 1/12; year -\> dekad: multiply by 1/36

`dekad -> month` extrapolates one dekad's rate, whereas `month -> dekad`
gives the mean dekad of the month, so the two are not inverses of each
other.

## Examples

``` r
# Create sample data
df <- data.frame(
  mean = c(2.5, 3.0, 2.8),
  min = c(1.0, 1.5, 1.2),
  max = c(4.0, 4.5, 4.2),
  start_date = c("2023-01-01", "2023-01-11", "2023-01-21"),
  number_of_days = c(10, 10, 11)
)
attr(df, "units") <- "mm/day"

# Convert to monthly totals
df_monthly <- wapor_convert_units(df, "month")
attr(df_monthly, "units")
#> [1] "mm/month"
# [1] "mm/month"
```
