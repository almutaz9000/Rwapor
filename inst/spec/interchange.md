# WaPOR Output Interchange Spec (WOIS) v1

Canonical home: Rwapor `inst/spec/`. waporbox mirrors these files byte-for-byte; CI in both
repos compares file hashes and fails on drift. Companion files: `units.yaml` (unit vocabulary),
`run_manifest.schema.json` (manifest schema), `indicators.yaml` (indicator definitions).

Purpose: any raster or run folder written by Rwapor or waporbox can be read by the other with
no loss of units, time basis, dates, provenance or scientific meaning.

## 1. Raster tags (GeoTIFF / COG, GDAL metadata)

Dataset-level tags. Tag names are upper case; values are strings.

| Tag | Required | Meaning |
|---|---|---|
| `WOIS_VERSION` | yes | Spec version, `"1"`. |
| `PRODUCER` | yes | `rwapor` or `waporbox`. |
| `PRODUCER_VERSION` | yes | Library version. Legacy waporbox files carry `WAPORBOX_VERSION` instead; readers treat it as `PRODUCER=waporbox`. |
| `CONTENT` | yes | `variable` (downloaded or converted source layers) or `indicator` (derived result). |
| `VARIABLE` | if `CONTENT=variable` | WaPOR/AgERA5 code such as `L2-AETI-D`. |
| `INDICATOR` | if `CONTENT=indicator` | Canonical id from `indicators.yaml`. |
| `UNITS` | yes | Canonical string from `units.yaml`, describing the values as written. |
| `TEMPORAL_UNIT` | yes | `day`, `dekad`, `month`, `year`, `season`, or `none`. Decides whether dekad day-counts still have to be applied. |
| `UNIT_CONVERSION` | variables | What was done to the time basis, e.g. `none`, `day->dekad`. |
| `SCALE_APPLIED` | yes | `YES` when the WaPOR scale factor is already applied. Readers must not apply it again. |
| `SOURCE`, `SOURCE_UNITS`, `SOURCE_SCALE` | variables | Origin (`gismgr`, `stac`, `local`, ...), source units, source scale factor. |
| `START_DATE`, `END_DATE` | yes | ISO dates covering the whole file. |
| `BAND_START_DATES`, `BAND_END_DATES`, `BAND_NUMBER_OF_DAYS` | multi-band variables | Comma-joined, one entry per band, in band order. |
| `RUN_ID` | recommended | Links to `run_manifest.json`. |
| `CREATED` | recommended | UTC timestamp `YYYY-MM-DDTHH:MM:SSZ`. |

Band-level tags (optional, same meaning): `START_DATE`, `END_DATE`, `NUMBER_OF_DAYS`, `UNITS`.

Reader rules:
1. Normalise `UNITS` through `units.yaml` aliases (e.g. `dimensionless` becomes `1`; `mm/season` becomes `UNITS=mm`, `TEMPORAL_UNIT=season`).
2. A metadata reader returns `tagged = FALSE` for untagged input and stays silent. The seasonal
   engines (the consumers) warn that daily rates are assumed, the same behaviour waporbox ships.
3. Conflicting `UNITS`/`TEMPORAL_UNIT` (for example `mm/day` with `dekad`) is an error, not a warning.
4. Rwapor additionally sets `terra::units()` and `terra::time()`; WOIS tags take precedence if they disagree.

## 2. Run manifest

`run_manifest.json` in the run output directory, validated by `run_manifest.schema.json`.
Written by both libraries. Paths are relative to the manifest. `sha256` of each output is
verified on read when present.

Legacy records stay in place and stay readable:

| Legacy file | Writer | Reader obligation |
|---|---|---|
| `provenance.json` (`schema_version` 1) | Rwapor | waporbox `read_run()` maps it to the manifest shape. |
| `catalog.json` (`waporboxCatalogVersion` 1.0/1.1) | waporbox | Rwapor `wapor_read_run()` maps it to the manifest shape. |

Field correspondence:

| Manifest field | Rwapor `provenance.json` | waporbox `catalog.json` |
|---|---|---|
| `producer_version` | package version | `environment.waporbox` |
| `created_utc` | file time (no field today) | `created` |
| `inputs[]` | `parents`, `source.identifier` | `inputs{}` (keyed by layer name) |
| `outputs[].indicator` | `outputs[key]` | `items[].indicator` |
| `outputs[].path` | relative raster paths | `items[].href` |
| `outputs[].units` | `outputs[key].units` | `items[].units` (uses `dimensionless`; normalise to `1`) |
| `grid` | `grid` | not recorded today; read from the raster |
| `config.period` | `period` | `run.period` |
| `config.indicators` | per-run indicators | `run.indicators` |
| `environment` | session info | `environment` |
| `legacy` | whole record | whole record |

## 3. Indicator ids

Canonical ids are those in `indicators.yaml`. Readers resolve these aliases:

| waporbox id | Canonical id | Status |
|---|---|---|
| `agg_aeti`, `agg_ret`, `agg_t`, `agg_pcp`, `etc`, `adequacy_etc`, `adequacy_p95`, `beneficial_fraction`, `green_water`, `blue_water`, `nir`, `nbwp` | same | identical |
| `biomass` | `agg_biomass_t` | verify against fixtures (t/ha) |
| `yield` | `yield_npp` | verify against fixtures (t/ha) |
| `cwp`, `bwp` | `cwp_bwp` (two outputs) | verify; Rwapor currently emits one id for both |
| `peff` | `agg_peff` | verify |
| `variability_aeti` | `cv_aeti` | verify; waporbox unit is `mm`, Rwapor `%` |
| `rwd`, `uniformity`, `equity`, `reliability` | not in `indicators.yaml` yet | add as ids in Phase 1 (functions already exist in Rwapor) |

Rows marked "verify" are resolved in Phase 0 by comparing the two libraries' outputs on the shared
golden fixture. If the definitions differ, the alias is not created and the difference is
documented instead of hidden.

## 4. NetCDF

Reference layout is Rwapor's `wapor_export_netcdf()`: CF-1.6, `time` as days since 1970-01-01,
`time_bnds` carrying true dekad start/end, per-variable `units` from `units.yaml`, global
attributes `PRODUCER`, `PRODUCER_VERSION`, `WOIS_VERSION`.

## 5. Out of scope

Tiled-run `manifest.json` and waporbox `TileCheckpoint` files are private resume state. They are
neither written for interchange nor read across libraries.

## 6. Versioning

`WOIS_VERSION` increases only for breaking changes. Adding tags or manifest fields is allowed
within v1; readers ignore unknown fields.
