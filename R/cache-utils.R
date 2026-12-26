# Copyright 2020 Province of British Columbia
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and limitations under the License.



#' View and delete cached files
#'
#' @param files_to_delete An optional argument to specify which files or layers should be deleted
#'        from the cache. Defaults to deleting all files pausing for permission from user. If a subset
#'        of files are specified, the files are immediately deleted.
#'
#' @return `delete_cache()`: A logical of whether the file(s) were successful deleted
#'
#' @examples
#' \dontrun{
#' ## See which files you have
#' show_cached_files()
#'
#' ## Delete your whole cache
#' delete_cache()
#'
#' ## Specify which files are deleted
#' delete_cache(c('regional_districts.rds', 'bc_cities.rds'))
#' }
#'
#' @family cache
#'
#' @export
delete_cache <- function(files_to_delete = NULL) {
  files <- list_cached_files()

  if (is.null(files_to_delete)) {
    if (interactive()) {
      ans <- ask(paste0("These are all the files you currently have stored locally: \n",
                        paste0(files, collapse = "\n"),
                        "\n \nAre you sure you want to delete all these files: \n"))
      if (!ans) stop("Phewf! Glad you re-considered.", call. = FALSE)
    }
  } else {
    files <- file.path(data_dir(), files_to_delete)
    files <- add_rds_suffix(files)
  }

  unlink(files, recursive = TRUE)

  ## return FALSE if any file isn't deleted
  invisible(all(!file.exists(files)))


}

#' Show the files you have in your cache
#'
#' @rdname delete_cache
#'
#' @return `show_cached_files()`: a data.frame with the columns:
#'  - `file`, the name of the file,
#'  - `size_MB`, file size in MB,
#'  - `is_dir`, is it a directory? If you have cached tiles from the [cded()] functions,
#'  there will be a row in the data frame showing the total size
#'  of the cded tiles cache directory.
#'  - `modified`, date and time last modified
#'
#' @family cache
#'
#' @export
show_cached_files <- function() {
  files <- tidy_files(list_cached_files())
  if (any(grepl("cded", files$file))) {
    cded_files <- tidy_files(list_cded_files())
    total_cded_size <- sum(cded_files$size_MB, na.rm = TRUE)
    files$size_MB[grepl("cded", files$file)] <- total_cded_size
  }
  files
}

tidy_files <- function(files) {
  tbl <- file.info(files)
  tbl$file <- rownames(tbl)
  rownames(tbl) <- NULL
  tbl$size_MB <- tbl$size / 1e6
  tbl$modified <- tbl$mtime
  tbl$is_dir <- tbl$isdir
  tbl <- tbl[, c("file", "is_dir", "size_MB", "modified")]
  class(tbl) <-  c("tbl_df", "tbl", "data.frame")
  tbl
}

list_cached_files <- function() {
  list.files(data_dir(), full.names = TRUE)
}

list_cded_files <- function() {
  list.files(file.path(data_dir(), "cded"), full.names = TRUE, recursive = TRUE)
}

add_rds_suffix <- function(x) {
  exts <- tools::file_ext(x)
  ifelse(exts == "" & !dir.exists(x), paste0(x, ".rds"), x)
}

get_cached_catalogue_layer <- function(layer_name, record_id, download_fn,
                                       ask = interactive(), force = FALSE) {
  dir <- data_dir()
  fpath <- file.path(dir, paste0(layer_name, ".rds"))

  if (!file.exists(fpath) || force) {
    check_write_to_data_dir(dir, ask)
    return(download_and_cache(download_fn, fpath))
  }

  ret <- readRDS(fpath)
  time <- cached_time_downloaded(ret, fpath)

  if (record_needs_update(record_id, time)) {
    message("Updating cached ", layer_name, " layer...")
    check_write_to_data_dir(dir, ask = FALSE)
    return(download_and_cache(download_fn, fpath))
  }

  update_message_once(paste0(layer_name, " was updated on ", format(time, "%Y-%m-%d")))
  ret
}

download_and_cache <- function(download_fn, fpath) {
  ret <- download_fn()
  if (is.null(attr(ret, "time_downloaded"))) {
    attr(ret, "time_downloaded") <- Sys.time()
  }
  saveRDS(ret, fpath)
  ret
}

cached_time_downloaded <- function(ret, fpath) {
  time <- attr(ret, "time_downloaded")
  if (is.null(time) || (!inherits(time, "POSIXt") && !inherits(time, "Date"))) {
    time <- file.info(fpath)$mtime
  }
  time
}

record_needs_update <- function(record_id, time_downloaded) {
  if (length(record_id) != 1L || is.na(record_id) || !nzchar(record_id)) {
    return(FALSE)
  }
  if (is.null(time_downloaded) || is.na(time_downloaded)) {
    return(TRUE)
  }

  rec <- tryCatch(
    bcdata::bcdc_get_record(record_id),
    error = function(e) NULL
  )
  last_mod <- rec[["record_last_modified"]]
  if (is.null(last_mod) || length(last_mod) != 1L || is.na(last_mod) || !nzchar(last_mod)) {
    return(FALSE)
  }

  last_mod_date <- tryCatch(as.Date(last_mod), error = function(e) NA)
  cached_date <- tryCatch(as.Date(time_downloaded), error = function(e) NA)
  if (is.na(last_mod_date) || is.na(cached_date)) {
    return(FALSE)
  }

  isTRUE(last_mod_date > cached_date)
}

