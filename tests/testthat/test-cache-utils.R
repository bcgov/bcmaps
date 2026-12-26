context("test-cache-utils")

test_that("show_cached_files works", {
  skip_on_cran()
  skip_if_offline()
  skip_if_catalogue_function_tests_skipped()

  datadir <- file.path(tempdir(), "bcmaps")
  withr::local_options(list("bcmaps.data_dir" = datadir))
  cded_dir <- file.path(data_dir(), "cded")
  dir.create(cded_dir, recursive = TRUE, showWarnings = FALSE)

  expect_is(airzones(ask = FALSE, force = TRUE), "sf")
  get_mapsheet_tiles("82o", cded_dir)
  cache_info <- show_cached_files()
  expect_s3_class(cache_info, "data.frame")
  expect_equal(names(cache_info), c("file", "is_dir", "size_MB", "modified"))
  expect_true(sum(cache_info$size_MB) > 10)
  expect_equal(cache_info$is_dir, c(FALSE, TRUE))
})

test_that("the cache is deleted", {
  skip_on_cran()
  skip_if_offline()
  skip_if_catalogue_function_tests_skipped()

  expect_is(airzones(ask = FALSE, force = TRUE), "sf")
  expect_true(delete_cache("airzones"))
  expect_is(airzones(ask = FALSE, force = TRUE), "sf")
  expect_true(delete_cache("airzones.rds"))
  delete_cache()
  expect_equal(list.files(data_dir(), pattern = "\\.rds"), character(0))
})

test_that("cached catalogue layers update when record_last_modified is newer", {
  skip_if_not_installed("testthat", "3.2.0")

  datadir <- tempfile("bcmaps_cache_")
  dir.create(datadir, recursive = TRUE)
  withr::defer(unlink(datadir, recursive = TRUE, force = TRUE))
  withr::local_options(list("bcmaps.data_dir" = datadir))

  stale_sf <- structure(
    sf::st_sf(
      marker = "stale",
      geometry = sf::st_sfc(sf::st_point(c(1000000, 1000000)), crs = 3005)
    ),
    time_downloaded = as.POSIXct("2021-01-22 06:32:22", tz = "UTC")
  )
  saveRDS(stale_sf, file.path(datadir, "nr_districts.rds"))
  saveRDS(stale_sf, file.path(datadir, "bc_bound.rds"))

  download_calls <- 0L
  testthat::local_mocked_bindings(
    bcdc_get_record = function(id) {
      list(id = id, record_last_modified = "2022-01-07")
    },
    bcdc_get_data = function(record, ...) {
      download_calls <<- download_calls + 1L
      structure(
        sf::st_sf(
          ENGLISH_NAME = "British Columbia",
          ISLAND = "N",
          marker = "fresh",
          geometry = sf::st_sfc(sf::st_point(c(1000000, 1000000)), crs = 3005)
        ),
        time_downloaded = as.POSIXct("2022-01-08 12:00:00", tz = "UTC")
      )
    },
    .package = "bcdata"
  )

  expect_message(
    nd <- nr_districts(ask = FALSE),
    "Updating cached nr_districts layer"
  )
  expect_equal(nd$marker, "fresh")
  expect_equal(download_calls, 1L)
  expect_equal(readRDS(file.path(datadir, "nr_districts.rds"))$marker, "fresh")

  # Subsequent call with cached time_downloaded >= record_last_modified uses cache
  nd_cached <- nr_districts(ask = FALSE)
  expect_equal(nd_cached$marker, "fresh")
  expect_equal(download_calls, 1L)

  # Non-shortcut catalogue layer (bc_bound) also updates when stale
  bcb <- bc_bound(ask = FALSE)
  expect_equal(download_calls, 2L)
  expect_true("island" %in% names(bcb))
})

test_that("cached layers fall back to cache when offline or missing time_downloaded", {
  skip_if_not_installed("testthat", "3.2.0")

  datadir <- tempfile("bcmaps_cache_")
  dir.create(datadir, recursive = TRUE)
  withr::defer(unlink(datadir, recursive = TRUE, force = TRUE))
  withr::local_options(list("bcmaps.data_dir" = datadir))

  cached_sf <- sf::st_sf(
    marker = "cached",
    geometry = sf::st_sfc(sf::st_point(c(1000000, 1000000)), crs = 3005)
  )
  fpath <- file.path(datadir, "nr_districts.rds")
  saveRDS(cached_sf, fpath)

  # Missing time_downloaded falls back to file mtime and does not re-download when older record
  download_calls <- 0L
  testthat::local_mocked_bindings(
    bcdc_get_record = function(id) {
      list(id = id, record_last_modified = "2020-01-01")
    },
    bcdc_get_data = function(...) {
      download_calls <<- download_calls + 1L
      cached_sf
    },
    .package = "bcdata"
  )
  res <- nr_districts(ask = FALSE)
  expect_equal(res$marker, "cached")
  expect_equal(download_calls, 0L)

  # Record lookup error (e.g. offline) still returns cached layer without error
  testthat::local_mocked_bindings(
    bcdc_get_record = function(id) stop("No access to internet"),
    .package = "bcdata"
  )
  res_offline <- nr_districts(ask = FALSE)
  expect_equal(res_offline$marker, "cached")
  expect_equal(download_calls, 0L)
})
