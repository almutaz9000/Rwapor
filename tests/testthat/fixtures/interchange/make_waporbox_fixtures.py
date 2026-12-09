"""Generate waporbox-written interchange fixtures for Rwapor's WOIS tests.

Run with the waporbox virtualenv (waporbox 1.0.0rc1+):

    <waporbox>/.venv/Scripts/python.exe make_waporbox_fixtures.py <out_dir>

Writes three tiny 4x4 EPSG:4326 GeoTIFFs using waporbox's own tag writers:
  wb_aeti_daily_rate.tif   3 dekads of Jan 2023, mm/day  (TEMPORAL_UNIT=day)
  wb_aeti_dekad_total.tif  same data x days per dekad     (TEMPORAL_UNIT=dekad)
  wb_agg_aeti.tif          seasonal indicator, mm         (TEMPORAL_UNIT=season)
All values are synthetic.
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
import rasterio
from rasterio.transform import from_origin

from waporbox.core.temporal import dekad_table
from waporbox.io.metadata import apply_tags, band_tags, indicator_tags, variable_tags

out = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
out.mkdir(parents=True, exist_ok=True)

dekads = dekad_table("2023-01-01", "2023-01-31")
assert [d.n_days for d in dekads] == [10, 10, 11], [d.n_days for d in dekads]

rng = np.random.default_rng(42)
rates = (rng.uniform(1.0, 5.0, size=(3, 4, 4))).astype("float32")  # mm/day
days = np.array([d.n_days for d in dekads], dtype="float32")[:, None, None]
totals = (rates * days).astype("float32")                           # mm/dekad

profile = dict(
    driver="GTiff", height=4, width=4, dtype="float32", crs="EPSG:4326",
    transform=from_origin(30.0, 31.0, 0.25, 0.25), nodata=-9999.0,
)


def write_stack(name: str, data, units: str, temporal_unit: str, conversion: str):
    tags = variable_tags(
        "L2-AETI-D", dekads, units=units, temporal_unit=temporal_unit,
        unit_conversion=conversion, source_units="mm/day", source_scale=0.1,
        long_name="Actual evapotranspiration and interception",
    )
    per_band = {i + 1: band_tags(d, units) for i, d in enumerate(dekads)}
    with rasterio.open(out / name, "w", count=3, **profile) as ds:
        ds.write(data)
        apply_tags(ds, tags, units=units, per_band=per_band)


write_stack("wb_aeti_daily_rate.tif", rates, "mm/day", "day", "none")
write_stack("wb_aeti_dekad_total.tif", totals, "mm/dekad", "dekad", "day->dekad")

seasonal = totals.sum(axis=0).astype("float32")
with rasterio.open(out / "wb_agg_aeti.tif", "w", count=1, **profile) as ds:
    ds.write(seasonal, 1)
    apply_tags(ds, indicator_tags("agg_aeti", ("2023-01-01", "2023-01-31")), units="mm")

print("wrote", sorted(p.name for p in out.glob("wb_*.tif")))
