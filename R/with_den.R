#' Run code with a connection to a den
#'
#' Opens a connection to the den's database, hands it to your code, and closes
#' it again when the code finishes, even if the code fails. Use it instead of
#' `den_connect()` when you don't want to remember to disconnect.
#'
#' @param code A function that takes the connection as its one argument, such
#'   as `\(con) DBI::dbListTables(con)`. A formula like
#'   `~ DBI::dbListTables(.x)` works too.
#' @param den The den folder, or any folder or file inside it. Defaults to the
#'   working directory.
#'
#' @returns Whatever `code` returns.
#' @family den access functions
#' @export

with_den <- function(code, den = ".") {
  # Turns a formula into a function (and leaves a function as it is), so both
  # styles work. Done before connecting, so a bad `code` never opens anything.
  code <- rlang::as_function(code)

  con <- den_connect(den)

  # Runs when with_den() exits, whether `code` finished or failed, so the
  # connection is never left open.
  on.exit(DBI::dbDisconnect(con))

  code(con)
}
