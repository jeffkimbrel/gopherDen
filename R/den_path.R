#' Find a den's database file
#'
#' Gives the path of the den's database, which is always `den.sqlite` at the
#' top of the den folder. Works from anywhere inside the den, and never picks
#' up the database backups kept in `archive/`.
#'
#' @param den The den folder, or any folder or file inside it. Defaults to the
#'   working directory.
#'
#' @returns The full path of `den.sqlite`. Errors if `den` isn't inside a den,
#'   or the den has no `den.sqlite`.
#' @family den access functions
#' @export

den_path <- function(den = ".") {
  # Walking up to den.yaml always lands on the den's top folder, so only the
  # den.sqlite there counts; copies further down, in archive/, are never seen.
  root <- find_den_root(den)
  path <- file.path(root, "den.sqlite")

  if (!file.exists(path)) {
    cli::cli_abort(c(
      "The den {.file {root}} has no database.",
      "i" = "Expected {.file den.sqlite} next to {.file den.yaml}."
    ))
  }

  path
}
