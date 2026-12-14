#' Create a new, empty den database
#'
#' Makes a den's database file (`den.sqlite`) with all of its tables, and optionally a
#' starting vocabulary from a template file. It's the database part of setting up a den:
#' `initialize_den()` builds the project folder around it.
#'
#' The den is created whole or not at all: if anything fails, no file is left
#' behind.
#'
#' @param path Path of the database file to create, normally
#'   `<den folder>/den.sqlite`. Its folder must exist and the file must not:
#'   an existing file is never overwritten.
#' @param template The starting vocabulary: the name of a template shipped with
#'   the package (e.g. `"microbial"`) or the path to a template `.sql` file.
#'   The default, `NULL`, adds no vocabulary: the spec tables (object types,
#'   edge types, result keys, ...) are left empty. `initialize_den()` is the
#'   one that defaults to `"microbial"`.
#'
#' @returns `path`, invisibly. Errors if `path` already exists, its folder
#'   doesn't, or `template` can't be found.
#' @family den setup functions
#' @keywords internal

create_den <- function(path, template = NULL) {
  # Check everything before touching the disk: opening a connection creates
  # the file, so a problem found afterwards would leave a stray file behind.
  if (file.exists(path)) {
    cli::cli_abort("{.file {path}} already exists. A den is never overwritten.")
  }
  if (!dir.exists(dirname(path))) {
    cli::cli_abort("The folder {.file {dirname(path)}} doesn't exist.")
  }
  template_file <- find_template(template)

  schema_file <- system.file("sql", "schema.sql", package = "gopherDen")

  # Opening the connection creates the empty database file.
  con <- DBI::dbConnect(RSQLite::SQLite(), path)

  # Runs when the function exits, whether it finished or failed: always close
  # the connection, and if the den wasn't finished, delete the partial file.
  finished <- FALSE
  on.exit({
    DBI::dbDisconnect(con)
    if (!finished) unlink(path)
  })

  # Enforce foreign keys, so a template that names an unknown object type (for
  # example) fails here instead of producing a broken den. Must be set before
  # the transaction starts: SQLite ignores it inside one.
  DBI::dbExecute(con, "PRAGMA foreign_keys = ON")

  # One transaction: if any statement fails, everything is rolled back.
  DBI::dbWithTransaction(con, {
    run_sql_file(con, schema_file)
    if (!is.null(template_file)) {
      run_sql_file(con, template_file)
    }
  })

  finished <- TRUE
  invisible(path)
}

#' Find the file for a template vocabulary
#'
#' Turns `create_den()`'s `template` argument into the path of a `.sql` file:
#' a path ending in `.sql` is used as given, and anything else is looked up
#' among the templates shipped with the package.
#'
#' @param template A template's name, a path to a `.sql` file, or `NULL`.
#' @param call The function to name in error messages: by default the one that
#'   called this (`create_den()`), since that's what the user ran.
#'
#' @returns The path of the template file, or `NULL` if `template` is `NULL`.
#'   Errors if the template can't be found, listing the shipped templates.
#' @family den setup functions
#' @keywords internal

find_template <- function(template, call = rlang::caller_env()) {
  if (is.null(template)) {
    return(NULL)
  }
  if (!rlang::is_string(template)) {
    cli::cli_abort("{.arg template} must be a single name or file path, or {.code NULL}.", call = call)
  }

  # A path to a template file
  if (stringr::str_ends(template, "\\.sql")) {
    if (!file.exists(template)) {
      cli::cli_abort("Template file {.file {template}} doesn't exist.", call = call)
    }
    return(template)
  }

  # The name of a shipped template: inst/sql/templates/<name>.sql
  # (system.file() returns "" when the file doesn't exist)
  shipped <- system.file("sql", "templates", paste0(template, ".sql"), package = "gopherDen")
  if (shipped == "") {
    available <- list.files(system.file("sql", "templates", package = "gopherDen"), pattern = "\\.sql$") |>
      stringr::str_remove("\\.sql$")
    cli::cli_abort(c(
      "No template called {.val {template}}.",
      "i" = "Shipped templates: {.val {available}}."
    ), call = call)
  }
  shipped
}
