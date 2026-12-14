#' Run a SQL file on a database
#'
#' Runs every statement in a `.sql` file, in order, on an open database
#' connection. This is how SQL files shipped with the package get into a den:
#' `create_den()` uses it to build the tables from `schema.sql` and then to add
#' a vocabulary template, and later steps will use it for rules and migrations.
#'
#' It doesn't open or close the connection, and doesn't start a transaction:
#' if a statement fails, the ones before it stay applied unless the caller
#' wrapped the call in a transaction.
#' 
#' Has some internal functions that deal with the passed .sql files, in particular
#' it splits them into separate statements since by default the R db code will only 
#' run the first statement in a file. 
#'
#' @param con An open connection to a SQLite database.
#' @param file Path to a `.sql` file.
#'
#' @returns The number of statements run, invisibly. Errors if the file doesn't
#'   exist or a statement fails; the message names the file and which
#'   statement failed.
#' @family sql functions
#' @keywords internal

run_sql_file <- function(con, file) {

  if (!file.exists(file)) {
    cli::cli_abort("SQL file not found: {.file {file}}")
  }

  statements <- readr::read_file(file) |>
    split_sql_statements()

  # This function's environment, for labelling errors raised inside the
  # tryCatch() handler below. There, cli_abort()'s default would name the
  # anonymous handler instead of run_sql_file().
  call <- rlang::current_env()

  # Statements run in order and the first failure stops the rest. A for loop
  # rather than purrr::iwalk(), which would wrap the error in an
  # "In index: i" message that repeats the statement number.
  for (i in seq_along(statements)) {
    tryCatch(
      DBI::dbExecute(con, statements[[i]]),
      error = \(e) {
        msg <- conditionMessage(e)
        line <- first_code_line(statements[[i]])
        cli::cli_abort(
          c(
            "{.file {basename(file)}}, statement {i} failed.",
            "x" = "{msg}",
            "i" = "{line}"
          ),
          call = call
        )
      }
    )
  }

  invisible(length(statements))
}


#' Split SQL text into statements
#'
#' Breaks the text of a `.sql` file into its separate statements, so they can
#' be run one at a time. Semicolons inside quotes, comments and trigger
#' bodies don't count as the end of a statement.
#'
#' @param sql The SQL, as a single string.
#'
#' @returns A character vector with one statement per element. Parts of the
#'   file that are only comments or blank lines are left out.
#' @family sql functions
#' @keywords internal

split_sql_statements <- function(sql) {
  # Three steps:
  # 1. Break the text into tokens with one regex: comments, quoted strings and
  #    identifiers ('' and "" are escaped quotes), words, semicolons,
  #    whitespace, and any other single character. Every character belongs to
  #    exactly one token, so quotes and comments are never searched for ;.
  # 2. Walk the words and semicolons (advance_statement_state()) to find which
  #    ; ends a statement. Inside a CREATE TRIGGER ... BEGIN ... END block,
  #    only the ; after the closing END does. Keywords are whole words, so
  #    begin_date isn't BEGIN.
  # 3. Glue each statement's tokens back together and drop the ones that are
  #    only whitespace, comments and semicolons.
  token_pattern <- stringr::str_c(
    "--[^\\n]*",                  # line comment
    "/\\*[\\s\\S]*?(?:\\*/|$)",   # block comment
    "'(?:[^']|'')*'",             # 'string'
    "\"(?:[^\"]|\"\")*\"",        # "identifier"
    "[A-Za-z_][A-Za-z0-9_]*",     # word
    ";",
    "\\s+",
    "[\\s\\S]",                   # anything else, one character
    sep = "|"
  )

  tokens <- dplyr::tibble(
    text = stringr::str_extract_all(sql, token_pattern)[[1]]
  ) |>
    dplyr::mutate(
      type = dplyr::case_when(
        stringr::str_starts(.data$text, "--|/\\*") ~ "comment",
        stringr::str_detect(.data$text, "^\\s+$") ~ "space",
        .data$text == ";" ~ "semicolon",
        stringr::str_detect(.data$text, "^[A-Za-z_]") ~ "word",
        .default = "other"
      ),
      is_key = .data$type %in% c("word", "semicolon")
    )

  if (nrow(tokens) == 0L) {
    return(character())
  }

  # Which key tokens (words and semicolons) end a statement.
  key_ends <- purrr::accumulate(
    tokens$text[tokens$is_key],
    advance_statement_state,
    .init = statement_state()
  )[-1] |>
    purrr::map_lgl("ends")

  tokens |>
    dplyr::mutate(
      ends = replace(rep(FALSE, dplyr::n()), .data$is_key, key_ends),
      statement = cumsum(dplyr::lag(.data$ends, default = FALSE))
    ) |>
    dplyr::summarise(
      text = stringr::str_c(.data$text, collapse = ""),
      has_code = any(.data$type %in% c("word", "other")),
      .by = "statement"
    ) |>
    dplyr::filter(.data$has_code) |>
    dplyr::pull("text") |>
    stringr::str_trim()
}

#' Start tracking a new statement
#'
#' A blank record of what `split_sql_statements()` has seen so far in the
#' statement it's reading, such as whether it's a trigger. Used with
#' `advance_statement_state()`.
#'
#' @returns A list describing an empty statement.
#' @family sql functions
#' @keywords internal
statement_state <- function() {
  list(
    # lead_words: first few keywords, to spot CREATE TRIGGER
    # in_body / body_ended: past the trigger's BEGIN / its closing END
    # case_depth: CASE expressions open inside the body
    # ends: the current token is the ; that ends the statement
    lead_words = character(),
    in_trigger = FALSE,
    in_body = FALSE,
    case_depth = 0L,
    body_ended = FALSE,
    ends = FALSE
  )
}

#' Move the statement tracker on by one word
#'
#' Updates the record from `statement_state()` with the next word or semicolon
#' of the SQL, and notes whether that semicolon ends the statement.
#'
#' @param state The record so far.
#' @param token The next word, or `";"`.
#'
#' @returns The updated record.
#' @family sql functions
#' @keywords internal

advance_statement_state <- function(state, token) {
  # The previous token ended a statement, so this one starts a new one.
  if (state$ends) {
    state <- statement_state()
  }

  if (token == ";") {
    state$ends <- !state$in_trigger || state$body_ended
    return(state)
  }

  word <- toupper(token)

  # The first three words say whether this is CREATE [TEMP] TRIGGER.
  if (length(state$lead_words) < 3L) {
    state$lead_words <- c(state$lead_words, word)
    state$in_trigger <- state$lead_words[[1]] == "CREATE" &&
      "TRIGGER" %in% state$lead_words
  }

  # Inside a trigger body, count CASE ... END pairs so that only the END
  # closing the body itself counts.
  if (state$in_trigger) {
    if (!state$in_body && word == "BEGIN") {
      state$in_body <- TRUE
    } else if (state$in_body && word == "CASE") {
      state$case_depth <- state$case_depth + 1L
    } else if (state$in_body && word == "END") {
      if (state$case_depth > 0L) {
        state$case_depth <- state$case_depth - 1L
      } else {
        state$body_ended <- TRUE
      }
    }
  }

  state
}

#' Show which statement failed
#'
#' Picks the first line of actual SQL from a statement, skipping comments and
#' blank lines, so an error message can show which statement went wrong.
#'
#' @param statement One SQL statement.
#'
#' @returns The line, cut to 100 characters.
#' @family sql functions
#' @keywords internal

first_code_line <- function(statement) {
  code <- stringr::str_split_1(statement, "\n") |>
    purrr::discard(\(line) stringr::str_detect(line, "^\\s*(--|$)"))

  # A safety net that never fires: split_sql_statements() drops chunks with no
  # SQL in them. nocov tells the coverage report to skip it.
  if (length(code) == 0L) {
    return("") # nocov
  }

  stringr::str_trunc(stringr::str_trim(code[[1]]), 100)
}
