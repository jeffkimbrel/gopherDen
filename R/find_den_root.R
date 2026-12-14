#' Find the den folder that contains a path
#'
#' Finds the top folder of the den that `path` is in, by looking for
#' `den.yaml` in `path` and then in each folder above it. This lets you work
#' from anywhere inside a den, such as its `archive/` folder, and still reach
#' the den itself.
#'
#' @param path A folder or file inside a den. Defaults to the working
#'   directory.
#'
#' @returns The full path of the den folder. Errors if `path` doesn't exist or
#'   isn't inside a den.
#' @family den access functions
#' @export

find_den_root <- function(path = ".") {
  if (!file.exists(path)) {
    cli::cli_abort("{.file {path}} doesn't exist.")
  }

  # Start from the folder itself, or the folder holding a file. normalizePath()
  # turns "." or a relative path into a full one, so dirname() can walk up it.
  start <- normalizePath(path)
  if (!dir.exists(start)) {
    start <- dirname(start)
  }

  # Walk up one folder at a time until a folder has den.yaml. At the top of the
  # file system, dirname() returns the folder itself, so there's nowhere left
  # to look.
  folder <- start
  repeat {
    if (file.exists(file.path(folder, "den.yaml"))) {
      return(folder)
    }
    parent <- dirname(folder)
    if (parent == folder) {
      cli::cli_abort(c(
        "{.file {path}} isn't inside a den.",
        "i" = "No {.file den.yaml} in {.file {start}} or any folder above it."
      ))
    }
    folder <- parent
  }
}
