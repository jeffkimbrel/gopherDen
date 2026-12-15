#' Read a stash file
#'
#' Reads a stash (a `.stash.json` file of new data for a den) exactly as it was
#' written, ready to be checked. Nothing is converted or checked here: a number
#' written where a string belongs stays a number, so the structure check can
#' point it out.
#'
#' @param path Path to the stash file.
#'
#' @returns The stash as a list (one element per top-level field of the JSON),
#'   with class `gopher_stash`. Errors only when there's nothing to check: the
#'   file doesn't exist, isn't valid JSON, or doesn't hold a JSON object.
#' @family stash functions
#' @export

read_stash <- function(path) {
  if (!rlang::is_string(path)) {
    cli::cli_abort("{.arg path} must be a single file path.")
  }
  if (!file.exists(path)) {
    cli::cli_abort("{.file {path}} doesn't exist.")
  }

  # The handler below runs inside tryCatch(), so it would name tryCatch() in
  # its error; capture read_stash()'s own environment to name it instead.
  call <- rlang::current_env()

  stash <- tryCatch(
    # simplifyVector = FALSE keeps the JSON's shape as it is: each table stays
    # a list of rows and each value keeps its own type, rather than jsonlite
    # turning tables into data frames and quietly converting values.
    # bigint_as_char = TRUE keeps an integer too long for R's numbers (more
    # than about 16 digits) as its exact digits instead of rounding it.
    jsonlite::read_json(path, simplifyVector = FALSE, bigint_as_char = TRUE),
    error = function(e) {
      # jsonlite's message shows where in the file parsing failed. It quotes
      # the broken text, which may contain { or }, so it's inserted through
      # a variable: cli would otherwise read those braces as code to run.
      reason <- conditionMessage(e)
      cli::cli_abort(c(
        "{.file {path}} isn't valid JSON.",
        "x" = "{reason}"
      ), call = call)
    }
  )

  # A stash is one JSON object ({...}), which jsonlite returns as a named
  # list. A top-level array or single value isn't one. `{}` is a named list
  # with no names, which is_named() accepts; the structure check then reports
  # its missing fields.
  if (!is.list(stash) || !rlang::is_named(stash)) {
    cli::cli_abort("{.file {path}} doesn't hold a stash: it must be a JSON object.")
  }

  # The class marks the list as a stash, so it can get its own print method.
  structure(stash, class = "gopher_stash")
}
