#' List the vocabulary templates that come with gopherDen
#'
#' A vocabulary template gives a new den its starting vocabulary: object types,
#' edge types, result keys and file roles. These are the names you can choose
#' from when creating a den.
#'
#' @returns A character vector of template names, such as `"microbial"`.
#' @family den setup functions
#' @export

den_templates <- function() {
  # Each template is a file inst/sql/templates/<name>.sql; the name is the
  # file name without ".sql".
  system.file("sql", "templates", package = "gopherDen") |>
    list.files(pattern = "\\.sql$") |>
    stringr::str_remove("\\.sql$")
}
