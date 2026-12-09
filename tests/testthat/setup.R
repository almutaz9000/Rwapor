# Ensure terra's bundled PROJ/GDAL data is used, not a conflicting system install
# (e.g. PostgreSQL sets PROJ_LIB/GDAL_DATA to its own paths, which segfaults terra)
terra_proj <- system.file("proj", package = "terra")
terra_gdal <- system.file("gdal", package = "terra")

if (nzchar(terra_proj)) Sys.setenv(PROJ_LIB = terra_proj, PROJ_DATA = terra_proj)
if (nzchar(terra_gdal)) Sys.setenv(GDAL_DATA = terra_gdal)

# Many synthetic fixtures carry no units. The package default is to ERROR on a
# unitless raster; the suite opts in to the silent daily-rate assumption, and tests
# that check the policy override it explicitly (see test-interchange-seasonal.R).
options(rwapor.unitless_policy = "assume_daily")
