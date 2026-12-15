#' Connect to a den's database
#'
#' Opens a connection to the den's database (`den.sqlite`) with foreign keys
#' turned on, so the den's links between tables are enforced. Close it with
#' `DBI::dbDisconnect()` when you're done, or use `with_den()`, which closes it
#' for you.
#'
#' @param den The den folder, or any folder or file inside it. Defaults to the
#'   working directory.
#'
#' @returns A DBI connection to the den's database. Errors if `den` isn't
#'   inside a den or the den has no database; a missing database is never
#'   created.
#' @family den access functions
#' @export

den_connect <- function(den = ".") {
  # den_path() errors before anything is opened if there's no den.sqlite, so
  # connecting never creates an empty database by accident.
  connect_sqlite(den_path(den))
}

#' Open a SQLite file with foreign keys turned on
#'
#' The one place connections are opened. `den_connect()` uses it once it has
#' found the den's database; `create_den()` uses it directly, since it runs
#' before there's a den to find.
#'
#' @param path Path of a SQLite file. A file that doesn't exist yet is created.
#'
#' @returns A DBI connection with foreign keys turned on.
#' @family den access functions
#' @keywords internal

connect_sqlite <- function(path) {
  con <- DBI::dbConnect(RSQLite::SQLite(), path)

  # SQLite only checks foreign keys (e.g. that a result's object exists) on
  # connections that ask for it, and the setting lasts only as long as the
  # connection.
  DBI::dbExecute(con, "PRAGMA foreign_keys = ON")

  con
}
