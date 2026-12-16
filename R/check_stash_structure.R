#' Check a stash's structure
#'
#' Checks that a stash read by `read_stash()` has the shape the stash format
#' (FORMAT.md) describes, before anything is tried against a den: the required
#' fields are there, there are no unknown fields, each value is a single
#' value, and the envelope's version and date make sense. Every problem is
#' found in one pass, so they can all be reported together.
#'
#' What the values mean (allowed types, keys that exist, ids that clash) isn't
#' checked here: that's for the den's own rules, at validation.
#'
#' @param stash A stash, as returned by `read_stash()`.
#'
#' @returns A tibble of problems, one row each, with the columns of the
#'   validation report: `code`, `severity` (`"error"` or `"warning"`), `table`
#'   (the part of the stash: `"envelope"`, `"files"`, `"object"`, ...), `row`
#'   (counting from 1, or `NA`), `column` (the field), `value` and `message`.
#'   No rows means the structure is fine.
#' @family stash functions
#' @keywords internal

check_stash_structure <- function(stash) {
  # read_stash() marks what it returns with the gopher_stash class, so a file
  # path or some other list is caught here with a clear message, instead of
  # failing somewhere inside the checks.
  if (!inherits(stash, "gopher_stash")) {
    cli::cli_abort(c(
      "{.arg stash} must be a stash read by {.fn read_stash}.",
      "i" = "For a file, use {.code check_stash_structure(read_stash(path))}."
    ))
  }

  fields <- stash_fields()

  dplyr::bind_rows(
    check_envelope(stash, fields),
    check_rows(stash[["files"]], "files", fields),
    check_spec(stash[["spec"]]),
    check_existing(stash[["existing"]]),
    # Each table in the stash's insertion order. A table that's left out (or
    # null) is simply empty, so check_rows() has nothing to check.
    purrr::map(stash_table_names(), \(part) check_rows(stash[[part]], part, fields))
  )
}

#' The fields each part of a stash may have
#'
#' The stash format as data: one row per field, saying which part of the
#' stash it belongs to and whether it's required. `check_stash_structure()`
#' checks against this; tests check it against the den's table columns and
#' FORMAT.md, so the three can't drift apart.
#'
#' @returns A tibble with columns `part`, `field` and `required`.
#' @family stash functions
#' @keywords internal

stash_fields <- function() {
  dplyr::tribble(
    ~part,           ~field,                ~required,
    # Top-level fields describing the stash (the insertion event's row)
    "envelope",      "gopher_stash",        TRUE,
    "envelope",      "created_by",          TRUE,
    "envelope",      "built_at",            TRUE,
    "envelope",      "source",              FALSE,
    "envelope",      "notes",               FALSE,
    # Files explaining the stash (the insertion event's linked files)
    "files",         "role",                TRUE,
    "files",         "path",                TRUE,
    # Tables, in insertion order
    "people",        "person_id",           TRUE,
    "people",        "full_name",           FALSE,
    "people",        "email",               FALSE,
    "people",        "successor_person_id", FALSE,
    "workflow",      "workflow_id",         TRUE,
    "workflow",      "description",         FALSE,
    "workflow",      "workflow_date",       FALSE,
    "workflow",      "created_by",          FALSE,
    "object",        "object_id",           TRUE,
    "object",        "object_type",         TRUE,
    "object",        "object_subtype",      FALSE,
    "object",        "label",               FALSE,
    "object",        "description",         FALSE,
    "object",        "created_by",          FALSE,
    "edge",          "parent_id",           TRUE,
    "edge",          "child_id",            TRUE,
    "edge",          "edge_type",           TRUE,
    "edge",          "workflow_id",         FALSE,
    "edge",          "description",         FALSE,
    "object_result", "object_id",           TRUE,
    "object_result", "workflow_id",         TRUE,
    "object_result", "key",                 TRUE,
    "object_result", "value",               TRUE,
    "object_result", "unit",                FALSE,
    # The edge is named by its three parts: it has no edge_id until inserted
    "edge_result",   "parent_id",           TRUE,
    "edge_result",   "child_id",            TRUE,
    "edge_result",   "edge_type",           TRUE,
    "edge_result",   "workflow_id",         TRUE,
    "edge_result",   "key",                 TRUE,
    "edge_result",   "value",               TRUE,
    "edge_result",   "unit",                FALSE,
    "object_file",   "object_id",           TRUE,
    "object_file",   "file_role",           TRUE,
    "object_file",   "file_path",           TRUE,
    "object_file",   "file_format",         FALSE,
    "object_file",   "workflow_id",         FALSE,
    "object_file",   "checksum",            FALSE,
    "workflow_file", "workflow_id",         TRUE,
    "workflow_file", "file_role",           TRUE,
    "workflow_file", "file_path",           TRUE,
    "workflow_file", "file_format",         FALSE,
    "workflow_file", "checksum",            FALSE,
    "external_id",   "object_id",           TRUE,
    "external_id",   "db_name",             TRUE,
    "external_id",   "accession_id",        TRUE
  )
}

#' The tables of a stash, in insertion order
#'
#' @returns A character vector of table names.
#' @noRd

stash_table_names <- function() {
  # Every part in stash_fields() except the envelope and files, in the order
  # they're listed there.
  setdiff(unique(stash_fields()$part), c("envelope", "files"))
}

#' Stash format versions this version of gopherDen reads
#'
#' @returns An integer vector.
#' @noRd

supported_stash_versions <- function() {
  1L
}

#' Turn a single JSON value into the text a den stores
#'
#' Used to say, in a warning, exactly what a number written where a string
#' belongs will be stored as.
#'
#' @param x A single string, number or `TRUE`/`FALSE`.
#'
#' @returns A string.
#' @family stash functions
#' @keywords internal

as_stash_text <- function(x) {
  # JSON spells booleans in lower case
  if (is.logical(x)) {
    return(tolower(as.character(x)))
  }
  # as.character() keeps 15 significant digits, so 96.4 stays "96.4"
  as.character(x)
}

# Checks for each part of a stash --------------------------------------------

#' Check a stash's top-level fields
#'
#' Unknown top-level fields, the envelope's required fields, its values, the
#' format version and the `built_at` date.
#'
#' @param stash A stash.
#' @param fields The result of `stash_fields()`.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_envelope <- function(stash, fields) {
  envelope <- dplyr::filter(fields, .data$part == "envelope")

  # Everything allowed at the top level: the envelope's fields, the other
  # parts of a stash, and the tables.
  allowed <- c(envelope$field, "files", "spec", "existing", stash_table_names())
  unknown <- purrr::map(setdiff(names(stash), allowed), \(field) {
    problem(
      "unknown_field", table = "envelope", column = field,
      message = paste0("`", field, "` isn't a stash field. Check its spelling against FORMAT.md.")
    )
  })

  # The version and the date need more than the single-value check, so
  # they're checked separately.
  values <- purrr::map(c("created_by", "source", "notes"), \(field) {
    check_value(stash[[field]], "envelope", NA, field)
  })

  dplyr::bind_rows(
    unknown,
    check_required(stash, envelope, "envelope", NA),
    values,
    check_version(stash[["gopher_stash"]]),
    check_built_at(stash[["built_at"]])
  )
}

#' Check the stash format version
#'
#' @param version The stash's `gopher_stash` value.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_version <- function(version) {
  # A missing version is already reported as a missing required field
  if (is.null(version)) {
    return(no_problems())
  }
  # A whole number this gopherDen reads. Checking is.numeric() first keeps
  # "1" (a string) from passing, and %in% compares 1 and 1L as equal.
  if (is.numeric(version) && version %in% supported_stash_versions()) {
    return(no_problems())
  }
  problem(
    "unsupported_version", table = "envelope", column = "gopher_stash",
    value = format_value(version),
    message = paste0(
      "`gopher_stash` must be a stash format version this gopherDen reads (",
      paste(supported_stash_versions(), collapse = ", "),
      "), written as a number. A newer version needs a newer gopherDen."
    )
  )
}

#' Check the `built_at` date
#'
#' Accepts a date, or a date and time with an optional time zone, in ISO 8601
#' form: `2026-12-15`, `2026-12-15T09:30`, `2026-12-15T09:30:00Z`,
#' `2026-12-15T09:30:00-07:00`.
#'
#' @param built_at The stash's `built_at` value.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_built_at <- function(built_at) {
  # Missing: already reported as a missing required field
  if (is.null(built_at)) {
    return(no_problems())
  }
  # A list or object: reported as not a single value
  if (is.list(built_at)) {
    return(check_value(built_at, "envelope", NA, "built_at"))
  }
  # A number (e.g. 20261215) isn't a date either: check its text, which fails
  built_at <- as_stash_text(built_at)

  # The shape: date, then optionally T and a time (seconds and fractions
  # optional), then optionally Z or an offset.
  iso <- "^\\d{4}-\\d{2}-\\d{2}(T\\d{2}:\\d{2}(:\\d{2}(\\.\\d+)?)?(Z|[+-]\\d{2}:\\d{2})?)?$"
  # And a real calendar date: the shape alone allows 2026-13-45.
  # as.Date() returns NA for an impossible date, given an explicit format.
  real_date <- !is.na(as.Date(substr(built_at, 1, 10), format = "%Y-%m-%d"))

  if (stringr::str_detect(built_at, iso) && real_date) {
    return(no_problems())
  }
  problem(
    "invalid_date", table = "envelope", column = "built_at", value = built_at,
    message = "`built_at` must be an ISO 8601 date, or date and time: e.g. 2026-12-15 or 2026-12-15T09:30:00Z."
  )
}

#' Check the `spec` snapshot
#'
#' Only its shape: it's never used to check anything, so its contents are
#' left alone. Validation compares it with the den's spec.
#'
#' @param spec The stash's `spec` value.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_spec <- function(spec) {
  if (is.null(spec) || is_json_object(spec)) {
    return(no_problems())
  }
  problem(
    "wrong_shape", table = "spec",
    message = "`spec` must be an object ({ ... }) holding the den's vocabulary, as `new_stash()` writes it."
  )
}

#' Check the `existing` block
#'
#' Its shape only: an object whose parts (`people`, `workflow`, `object`) are
#' each a list of rows. It's reference information, never inserted, so the
#' rows' fields aren't checked.
#'
#' @param existing The stash's `existing` value.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_existing <- function(existing) {
  if (is.null(existing)) {
    return(no_problems())
  }
  if (!is_json_object(existing)) {
    return(problem(
      "wrong_shape", table = "existing",
      message = "`existing` must be an object ({ ... }) with `people`, `workflow` and `object` lists."
    ))
  }

  parts <- c("people", "workflow", "object")
  unknown <- purrr::map(setdiff(names(existing), parts), \(part) {
    problem(
      "unknown_field", table = "existing", column = part,
      message = paste0("`existing` can only hold ", paste0("`", parts, "`", collapse = ", "), ", not `", part, "`.")
    )
  })
  # Each part must be a list of rows (JSON objects)
  shapes <- purrr::map(intersect(names(existing), parts), \(part) {
    rows <- existing[[part]]
    if (is.null(rows) || (is_json_array(rows) && all(purrr::map_lgl(rows, is_json_object)))) {
      return(no_problems())
    }
    problem(
      "wrong_shape", table = "existing", column = part,
      message = paste0("`existing.", part, "` must be a list of rows ([ { ... }, ... ]).")
    )
  })

  dplyr::bind_rows(unknown, shapes)
}

#' Check one list of rows: a table, or `files`
#'
#' The list must be a JSON array, each row a JSON object with its required
#' fields, no unknown fields, and single values.
#'
#' @param rows The part's value from the stash.
#' @param part The part's name, e.g. `"object"`.
#' @param fields The result of `stash_fields()`.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_rows <- function(rows, part, fields) {
  # A part that's left out, or null, is empty: nothing to check
  if (is.null(rows)) {
    return(no_problems())
  }
  if (!is_json_array(rows)) {
    return(problem(
      "wrong_shape", table = part,
      message = paste0("`", part, "` must be a list of rows ([ { ... }, ... ]).")
    ))
  }

  part_fields <- fields[fields$part == part, ]

  # imap() hands each row its position, which becomes the report's row number
  purrr::imap(rows, \(row, i) check_row(row, i, part, part_fields)) |>
    dplyr::bind_rows()
}

#' Check one row of a table, or of `files`
#'
#' @param row One row (should be a JSON object).
#' @param i The row's position in its list, counting from 1.
#' @param part The part's name.
#' @param part_fields The part's rows of `stash_fields()`.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_row <- function(row, i, part, part_fields) {
  if (!is_json_object(row)) {
    return(problem(
      "wrong_shape", table = part, row = i,
      message = paste0("Row ", i, " of `", part, "` must be an object ({ \"field\": \"value\", ... }).")
    ))
  }

  unknown <- purrr::map(setdiff(names(row), part_fields$field), \(field) {
    problem(
      "unknown_field", table = part, row = i, column = field,
      message = paste0("Row ", i, " of `", part, "` has `", field, "`, which isn't a field of `", part, "`.")
    )
  })
  # Values of the known fields only: an unknown field is already reported
  known <- intersect(names(row), part_fields$field)
  values <- purrr::map(known, \(field) check_value(row[[field]], part, i, field))

  dplyr::bind_rows(unknown, check_required(row, part_fields, part, i), values)
}

#' Report required fields that are missing or null
#'
#' @param x A row, or the whole stash for the envelope.
#' @param part_fields The part's rows of `stash_fields()`.
#' @param part The part's name.
#' @param i The row number, or `NA` for the envelope.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_required <- function(x, part_fields, part, i) {
  required <- part_fields$field[part_fields$required]
  # compact() drops null values, so a field written as null counts as missing
  missing <- setdiff(required, names(purrr::compact(x)))

  where <- if (is.na(i)) "The stash" else paste0("Row ", i, " of `", part, "`")
  purrr::map(missing, \(field) {
    problem(
      "missing_field", table = part, row = i, column = field,
      message = paste0(where, " has no `", field, "`, which is required.")
    )
  }) |>
    dplyr::bind_rows()
}

#' Check that a value is a single value
#'
#' Strings are what a stash should hold. A number or `true`/`false` is
#' accepted with a warning saying what it will be stored as; a list or object
#' where a value belongs is an error.
#'
#' @param value The value. `NULL` (left out, or null) is fine.
#' @param part,i,field Where the value is, for the report.
#'
#' @returns A problems tibble.
#' @family stash functions
#' @keywords internal

check_value <- function(value, part, i, field) {
  if (is.null(value) || rlang::is_string(value)) {
    return(no_problems())
  }
  where <- if (is.na(i)) paste0("`", field, "`") else paste0("`", field, "` in row ", i, " of `", part, "`")

  if (is.list(value)) {
    return(problem(
      "not_single_value", table = part, row = i, column = field,
      message = paste0(where, " must be a single value, not a list or object.")
    ))
  }
  # A number or true/false: jsonlite gives each as a length-one vector
  text <- as_stash_text(value)
  problem(
    "number_as_text", severity = "warning", table = part, row = i, column = field,
    value = text,
    message = paste0(
      where, " was written as a number, not a string; it will be stored as \"", text,
      "\". Quote it in the stash if the exact form matters (e.g. \"2.50\")."
    )
  )
}

# Small helpers --------------------------------------------------------------

#' Build one problem, as a one-row tibble
#'
#' @param code A stable code, e.g. `"missing_field"`.
#' @param severity `"error"` or `"warning"`.
#' @param table,row,column,value Where the problem is, and the value involved.
#' @param message What's wrong, for people.
#'
#' @returns A one-row tibble with the report's columns.
#' @noRd

problem <- function(code, severity = "error", table = NA_character_, row = NA_integer_,
                    column = NA_character_, value = NA_character_, message) {
  dplyr::tibble(
    code = code, severity = severity, table = table, row = as.integer(row),
    column = column, value = value, message = message
  )
}

#' An empty problems tibble
#'
#' The same columns and types as `problem()`, with no rows, so it binds
#' cleanly with other problems and an all-clear result still has the right
#' columns.
#'
#' @returns A zero-row tibble.
#' @noRd

no_problems <- function() {
  dplyr::tibble(
    code = character(), severity = character(), table = character(), row = integer(),
    column = character(), value = character(), message = character()
  )
}

#' Is it a JSON object (`{ ... }`) or a JSON array (`[ ... ]`)?
#'
#' jsonlite (with `simplifyVector = FALSE`) reads an object as a named list,
#' `{}` included (its names are an empty vector), and an array as a list
#' with no names.
#'
#' @param x A parsed JSON value.
#'
#' @returns `TRUE` or `FALSE`.
#' @noRd

is_json_object <- function(x) {
  is.list(x) && !is.null(names(x))
}

#' @noRd

is_json_array <- function(x) {
  is.list(x) && is.null(names(x))
}

#' Show a value in a problem's `value` column
#'
#' @param x A parsed JSON value.
#'
#' @returns A string.
#' @noRd

format_value <- function(x) {
  if (is.list(x)) "(a list or object)" else as_stash_text(x)
}
