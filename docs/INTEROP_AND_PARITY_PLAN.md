# Rwapor ⇄ waporbox: Parity and Interoperability Plan

**Status:** APPROVED 2026-11-23 (Rwapor hosts the spec; rlang approved; target 1.0.7) · **Target:** Rwapor 1.0.7 (+ a small matching waporbox 1.0.x release)
**Origin:** 2026-11-23 comparison review of Rwapor 1.0.6 vs waporbox 1.0.0rc1.

## 1. Goals

1. Add the waporbox capabilities that most improve Rwapor's robustness: classed errors,
   recipes with cost estimates, safe plugin seams, an agent (JSON/MCP) interface, a STAC source.
2. **Make every output of one library readable by the other with no loss of units, dates,
   provenance or scientific meaning**, and prove it in CI in both directions.

Non-goals: rewriting Rwapor's engine, dropping the Shiny dashboard, copying waporbox's
docs-ahead-of-code habit. Rwapor keeps its provenance, offline and scientific-breadth strengths.

## 2. Verified starting point (interop gap)

| Aspect | waporbox writes | Rwapor writes | Cross-read today |
|---|---|---|---|
| Raster metadata | GDAL dataset and band tags: `WAPORBOX_VERSION`, `CONTENT`, `VARIABLE`/`INDICATOR`, `UNITS`, `TEMPORAL_UNIT`, `BAND_START_DATES`, `BAND_NUMBER_OF_DAYS`, `SOURCE_*` (`io/metadata.py`) | `terra::units()` and `terra::time()` only | **No.** Rwapor reads none of the tags (grep of `R/`: 0 hits for `TEMPORAL_UNIT`, `WAPORBOX_VERSION`). |
| Run record | `catalog.json` (`waporboxCatalogVersion` 1.1) | `provenance.json` (`schema_version` 1, SHA-256 `dataset_id`) | **No.** Neither reads the other's file. |
| Indicator definitions | `INDICATOR_UNITS` dict in code | `inst/spec/indicators.yaml` (already names `py_function`) | Partial: the spec exists on the R side only. |
| Cube export | xarray bridge | CF-1.6 NetCDF with `time_bnds` | Untested. |
| Numeric parity | n/a | `test-crossval-waporbox.R` (6×6 golden) | Numbers only, not files. |

**Highest-risk consequence:** a waporbox "per-dekad total" stack read by Rwapor without
`TEMPORAL_UNIT` would have dekad day-counts applied a second time (about 10× error), the same
hazard waporbox's own metadata code warns about. Interop is a correctness requirement, not polish.

## 3. The interchange contract (WOIS v1: WaPOR Output Interchange Spec)

One spec, versioned, owned in `inst/spec/` (Rwapor) and mirrored byte-for-byte in waporbox;
a hash check in each CI fails if the mirrors drift.

### 3.1 Raster (GeoTIFF/COG) tags: dataset level
Keep waporbox's existing vocabulary as the base, since it is richer and already shipped, and add:

| Tag | Meaning |
|---|---|
| `WOIS_VERSION` | Spec version, `"1"`. |
| `PRODUCER` / `PRODUCER_VERSION` | `rwapor` or `waporbox`, plus version. Readers also accept legacy `WAPORBOX_VERSION`. |
| `CONTENT` | `variable` or `indicator`. |
| `VARIABLE` or `INDICATOR` | WaPOR code (`L2-AETI-D`) or indicator id from `indicators.yaml`. |
| `UNITS`, `TEMPORAL_UNIT` | Values as written. `TEMPORAL_UNIT` ∈ day, dekad, month, year, season, none. |
| `UNIT_CONVERSION`, `SCALE_APPLIED`, `SOURCE`, `SOURCE_UNITS`, `SOURCE_SCALE` | As in waporbox. |
| `START_DATE`, `END_DATE`, `BAND_START_DATES`, `BAND_END_DATES`, `BAND_NUMBER_OF_DAYS` | Comma-joined ISO dates, one per band. |
| `RUN_ID` | Links the raster to its run manifest. |

Rules:
- Unit strings come from one controlled vocabulary in the spec (`mm`, `mm/day`, `mm/dekad`,
  `t/ha`, `kg/m3`, `1`). No free text.
- Rwapor **also** keeps `terra::units()`/`terra::time()` set, so existing Rwapor users see no change.
- Untagged input is accepted with a warning (assume daily rates), exactly as waporbox does.

### 3.2 Run manifest: `run_manifest.json`
A common superset written by **both** libraries into the output directory. Required fields:
`wois_version`, `producer`, `producer_version`, `run_id`, `created_utc`, `inputs[]`
(source, variable, period, checksum), `outputs[]` (relative path, indicator id, units, sha256),
`grid` (crs, extent, resolution), `config` (indicators, crop params, season definition),
`environment` (language, runtime, GDAL version).
- Rwapor's `provenance.json` and waporbox's `catalog.json` keep being written (no breaking
  change). Each library gains a reader for the other's legacy file, and a mapping table in the
  spec shows field-by-field correspondence.
- A JSON Schema (`inst/spec/run_manifest.schema.json`) validates both producers.

### 3.3 Indicators
`inst/spec/indicators.yaml` becomes the single source for indicator id, `units_out`,
`temporal_unit_out` and the tag value. waporbox's `INDICATOR_UNITS` is generated from, or
tested against, it.

### 3.4 NetCDF
Rwapor's CF-1.6 layout (`time` days since 1970-01-01, `time_bnds`, `units`) is the reference.
waporbox must read it through xarray and write the same layout.

### 3.5 Out of scope
Tiled-run manifests/checkpoints (`manifest.json` / `TileCheckpoint`) stay private to each
engine. They are resume state, not interchange.

## 4. Phases

Order is by risk reduction. Each phase ends with passing tests and a `NEWS.md` entry.

### Phase 0: Spec and fixtures (foundation) · ~3 days
- Write `inst/spec/interchange.md`, `run_manifest.schema.json`, unit vocabulary.
- Build `tests/testthat/fixtures/interchange/` with files **produced by each library**:
  one variable stack (daily-rate and per-dekad-total), one indicator set, one manifest, one NetCDF.
  Generate waporbox ones with a small script committed beside the fixtures.
- **Done when:** spec reviewed; fixtures committed with their generating command and a checksum list.

### Phase 1: Metadata read/write in Rwapor · ~5 days
- New `wapor_write_wois_tags()` / `wapor_read_metadata()` (S3 class `wapor_metadata`) in `R/metadata_interchange.R`.
  Per-band dates: first check whether the installed `terra` supports layer-level `metags()`; if
  not, store band dates in the dataset tag and the manifest (decision to record in `issues-log`).
- Wire into every writer: `wapor_map`, `wapor_download`, `wapor_export_analysis_outputs`,
  `wapor_write_cog`, tiled publish.
- Wire the **reader** into seasonal analysis so `TEMPORAL_UNIT` decides whether dekad day-counts
  are applied (the 10× guard), including `data_source = "local"`.
- **Acceptance:** (a) a waporbox per-dekad-total fixture and its daily-rate twin give identical
  seasonal AETI in Rwapor; (b) every Rwapor GeoTIFF carries the required tags; (c) old untagged
  files still run with a warning.

### Phase 2: Run manifest + cross-readers · ~4 days
- `wapor_write_run_manifest()` and `wapor_read_run()` (accepts `run_manifest.json`,
  `provenance.json`, or waporbox `catalog.json`). Validate against the schema.
- waporbox side: `read_run()` for `provenance.json`; write `run_manifest.json` from
  `write_run_catalog`.
- **Acceptance:** loading either library's fixture directory from the other returns the same
  indicator list, units, period and grid; SHA-256 of listed outputs verified.

### Phase 3: Conformance tests in CI (both repos) · ~2 days
- Rwapor tests read the waporbox fixtures; waporbox tests read the Rwapor fixtures.
- Extend `test-crossval-waporbox.R` from in-memory numbers to **file round trips**: Rwapor
  writes → waporbox reads → waporbox recomputes → compare, and the reverse, within tolerance.
- Fixture hash check and spec-mirror hash check fail the build on drift.
- **Acceptance:** `devtools::test()` and waporbox `pytest` both include the interchange suite, green.

### Phase 4: Classed conditions · ~3 days
- `R/conditions.R`: `rwapor_error()` built on `rlang::abort()` with classes that mirror
  waporbox: `rwapor_api_error`, `rwapor_no_data`, `rwapor_invalid_variable`, `rwapor_invalid_region`,
  `rwapor_invalid_period`, plus a `details` field (status code, url, variable, period).
- Convert the highest-traffic `stop()` calls first (`api_client.R`, `wapor_map.R`, `wapor_ts.R`,
  validation). Convert the rest opportunistically; keep message text stable.
- Use the classes in Shiny error handling and in retry logic.
- Adds `rlang` to Imports (check it is already transitive; declare it).
- **Acceptance:** `expect_error(class = ...)` tests for each class; no existing message-matching
  test breaks.

### Phase 5: Recipes and cost estimator · ~5 days
- `wapor_estimate_job()`: pixel count, RAM, download MB, timesteps, recommended mode
  (memory / stream / tiled). Build on `wapor_plan_processing()` and `wapor_suggest_tile_size()`
  rather than duplicating them.
- `wapor_recipe()` / `wapor_run_recipe()`: JSON or YAML in, validated against a schema, `dry_run`
  returns the estimate only. Field names match waporbox's `WaporboxRecipe` so one recipe file
  runs in either library (add a `producer_hint`, ignored by the other).
- **Acceptance:** one shared recipe fixture dry-runs in both libraries with estimates agreeing
  within 10%.

### Phase 6: Extension seams with failure isolation · ~4 days
- Registries for **sources** and **writers**, modelled on the existing indicator-step registry.
  Discovery through a documented option or hook (R has no entry points; use
  `wapor_register_source()` plus an `.onLoad` scan of packages declaring a `Rwapor-plugin`
  field in DESCRIPTION).
- Every plugin load wrapped so one broken plugin warns and is skipped, never breaks `library(Rwapor)`.
- **Acceptance:** a deliberately broken test plugin leaves package load and core tests unaffected.

### Phase 7: Agent interface · ~6 days
- `inst/cli/rwapor-cli.R`: JSON-in / JSON-out commands (`list-variables`, `plan`, `estimate`,
  `download`, `timeseries`, `run-recipe`, `inspect-output`, `read-run`). This is also the
  easiest bridge for waporbox or any Python caller.
- Thin MCP server over that CLI (optional Python package or `mcptools`), tools typed with schemas.
- Path guard copied from waporbox's `validation.py`: reject `/vsicurl/`, `http(s)://`, `s3://`
  and `..` on every path field; add a configurable allowed root, which waporbox itself lacks.
- **Acceptance:** an MCP smoke test lists the tools and runs `estimate` and `inspect-output`
  offline; traversal and remote-path inputs are rejected.

### Phase 8: STAC source · ~5 days
- `wapor_source_stac()` implementing the same source interface as Phase 6, with an optional
  signer hook for Planetary Computer SAS tokens. Output flows through the normal writers, so it
  carries WOIS tags with `SOURCE = "stac"`.
- **Acceptance:** an offline mocked STAC collection produces a tagged raster that waporbox reads.

### Phase 9: Release hardening · ~2 days
- Nightly network smoke job on a schedule; `R CMD check` clean; pkgdown page for the interchange spec.
- Bump to 1.0.7; update `inst/agent_skills/RWAPOR_AGENT_SKILLS.md` and `agent-workflow` records.

## 5. waporbox-side changes (separate repo, small)

| Change | Why |
|---|---|
| Read Rwapor `provenance.json`; write `run_manifest.json` | Phase 2 |
| Accept `PRODUCER=rwapor` tags and Rwapor NetCDF | Phases 1 and 3 |
| Generate `INDICATOR_UNITS` from or test against `indicators.yaml` | §3.3 |
| Add the interchange fixtures and mirror-hash test | Phase 3 |
| Fix the unwired `GeospatialCache` (call it from download, or stop documenting it as shipped) | Avoid copying its drift |

## 6. Risks and decisions to confirm

| Risk | Mitigation |
|---|---|
| `terra` may not expose per-band GDAL tags on every platform | Phase 1 spike first; fall back to dataset tags plus manifest. |
| Two live JSON formats confuse users | Keep legacy files, document the mapping, make `run_manifest.json` the one recommended file. |
| Spec mirrors drift between repos | Hash check in both CIs; the Rwapor copy is canonical. |
| `rlang` and YAML parsing (`yaml`) add dependencies | Put YAML in Suggests; recipes accept JSON by default. |
| Large scope | Phases 0–3 deliver the interoperability goal alone; 4–8 are independent and can ship separately. |

**Decisions needed from you:** (1) confirm Rwapor hosts the canonical spec; (2) confirm adding
`rlang` to Imports; (3) confirm the 1.0.7 target and that waporbox gets a matching release.

## 7. Execution model

Follow the repo's Claude-plans / Codex-implements flow: claim each phase on
`agent-workflow/agents-board.json`, write a plan from `agent-workflow/templates/codex-plan.md`,
delegate with `codex_task.ps1`, verify diffs and rerun tests myself, then
`agent_closeout.ps1 -WorkPerformed`. Phases 0 and 3 need both repos writable, so run them as
one session with explicit scopes per repo.
