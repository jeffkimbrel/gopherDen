#' Query a den
#'
#' Runs one SQL query against the den's database and returns the result as a
#' tibble. The connection is opened and closed for you, so it suits quick
#' looks at a den; for several queries in a row, `with_den()` reuses one
#' connection.
#'
#' @param sql A SQL query, as a single string.
#' @param params Values for `?` placeholders in `sql`, as a list, in order.
#'   Passing values this way, rather than pasting them into `sql`, means quotes
#'   or other odd characters in them can't break the query.
#' @param den The den folder, or any folder or file inside it. Defaults to the
#'   working directory.
#'
#' @returns A tibble of the query's results.
#' @family den access functions
#' @export

den_query <- function(sql, params = NULL, den = ".") {
  if (!rlang::is_string(sql)) {
    cli::cli_abort("{.arg sql} must be a single string.")
  }

  with_den(\(con) DBI::dbGetQuery(con, sql, params = params), den) |>
    dplyr::as_tibble()
}
