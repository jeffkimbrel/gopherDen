# Problems for the example stash after `change`: read_stash() on a broken copy
problems_after <- function(change, env = parent.frame()) {
  check_stash_structure(read_stash(local_stash(change, env = env)))
}

# The report's columns and their types
report_columns <- c(
  code = "character", severity = "character", table = "character", row = "integer",
  column = "character", value = "character", message = "character"
)

# The example ----------------------------------------------------------------

test_that("the example stash has no problems, and the result has the report's columns", {
  problems <- check_stash_structure(read_stash(example_stash_path()))

  expect_equal(nrow(problems), 0)
  expect_equal(purrr::map_chr(problems, class), report_columns)
})

test_that("anything but a stash from read_stash() errors clearly", {
  expect_error(check_stash_structure(example_stash_path()), "read by")
  expect_error(check_stash_structure(list(created_by = "jdoe")), "read by")
})

test_that("several problems are all reported together", {
  problems <- problems_after(\(s) {
    s$created_by <- NULL
    s$object[[1]]$colour <- "blue"
    s$edge[[2]]$edge_type <- NULL
    s
  })

  expect_setequal(problems$code, c("missing_field", "unknown_field", "missing_field"))
  expect_equal(nrow(problems), 3)
})

# Envelope -------------------------------------------------------------------

test_that("a missing required envelope field is reported", {
  problems <- problems_after(\(s) { s$created_by <- NULL; s })

  expect_equal(problems$code, "missing_field")
  expect_equal(problems$table, "envelope")
  expect_equal(problems$column, "created_by")
  expect_true(is.na(problems$row))
})

test_that("an empty stash reports only the required envelope fields", {
  problems <- check_stash_structure(read_stash(local_stash_text("{}")))

  expect_setequal(problems$column, c("gopher_stash", "created_by", "built_at"))
  expect_true(all(problems$code == "missing_field"))
})

test_that("an unknown top-level field is reported", {
  problems <- problems_after(\(s) { s$creted_by <- "jdoe"; s })

  expect_equal(problems$code, "unknown_field")
  expect_equal(problems$column, "creted_by")
})

test_that("left-out optional parts and tables are fine", {
  problems <- problems_after(\(s) {
    s[c("source", "notes", "files", "spec", "existing", "external_id", "edge_result")] <- NULL
    s
  })

  expect_equal(nrow(problems), 0)
})

test_that("an unsupported or non-numeric version is reported", {
  expect_equal(problems_after(\(s) { s$gopher_stash <- 2; s })$code, "unsupported_version")
  expect_equal(problems_after(\(s) { s$gopher_stash <- "1"; s })$code, "unsupported_version")
  expect_equal(problems_after(\(s) { s$gopher_stash <- list(1); s })$code, "unsupported_version")
})

test_that("built_at accepts a date, or a date and time with an optional zone", {
  ok <- c("2026-12-15", "2026-12-15T09:30", "2026-12-15T09:30:00Z",
          "2026-12-15T09:30:00.123Z", "2026-12-15T09:30:00-07:00")
  purrr::walk(ok, \(date) {
    expect_equal(nrow(problems_after(\(s) { s$built_at <- date; s })), 0, label = date)
  })
})

test_that("a built_at that isn't an ISO 8601 date is reported", {
  bad <- c("yesterday", "15/12/2026", "2026-13-45", "2026-12-15 09:30")
  purrr::walk(bad, \(date) {
    problems <- problems_after(\(s) { s$built_at <- date; s })
    expect_equal(problems$code, "invalid_date", label = date)
    expect_equal(problems$value, date)
  })
  # A number isn't a date either
  expect_equal(problems_after(\(s) { s$built_at <- 20261215; s })$code, "invalid_date")
  # A list is reported as not a single value
  expect_equal(problems_after(\(s) { s$built_at <- list("2026-12-15"); s })$code, "not_single_value")
})

test_that("an envelope value written as a number is a warning", {
  problems <- problems_after(\(s) { s$notes <- 42; s })

  expect_equal(problems$code, "number_as_text")
  expect_equal(problems$severity, "warning")
  expect_equal(problems$value, "42")
})

# Tables ---------------------------------------------------------------------

test_that("a missing required field in a row is reported with its row", {
  problems <- problems_after(\(s) { s$object[[3]]$object_type <- NULL; s })

  expect_equal(problems$code, "missing_field")
  expect_equal(problems$table, "object")
  expect_equal(problems$row, 3L)
  expect_equal(problems$column, "object_type")
})

test_that("a required field written as null counts as missing", {
  problems <- problems_after(\(s) { s$object[[3]]["object_type"] <- list(NULL); s })

  expect_equal(problems$code, "missing_field")
})

test_that("an optional field written as null is fine", {
  problems <- problems_after(\(s) { s$object[[3]]["label"] <- list(NULL); s })

  expect_equal(nrow(problems), 0)
})

test_that("an unknown field in a row is reported", {
  problems <- problems_after(\(s) { s$object[[2]]$colour <- "red"; s })

  expect_equal(problems$code, "unknown_field")
  expect_equal(problems$row, 2L)
  expect_equal(problems$column, "colour")
})

test_that("a number where a string belongs is a warning showing what's stored", {
  problems <- problems_after(\(s) { s$object_result[[3]]$value <- 96.4; s })

  expect_equal(problems$code, "number_as_text")
  expect_equal(problems$severity, "warning")
  expect_equal(problems$table, "object_result")
  expect_equal(problems$row, 3L)
  expect_equal(problems$value, "96.4")
})

test_that("true or false where a string belongs is a warning, stored as JSON spells it", {
  problems <- problems_after(\(s) { s$object[[1]]$label <- TRUE; s })

  expect_equal(problems$code, "number_as_text")
  expect_equal(problems$value, "true")
})

test_that("a list or object where a value belongs is an error", {
  problems <- problems_after(\(s) { s$object[[1]]$label <- list("a", "b"); s })

  expect_equal(problems$code, "not_single_value")
  expect_equal(problems$severity, "error")
})

test_that("a table that isn't a list of rows is reported", {
  problems <- problems_after(\(s) { s$object <- list(object_id = "X"); s })

  expect_equal(problems$code, "wrong_shape")
  expect_equal(problems$table, "object")
})

test_that("a row that isn't an object is reported", {
  problems <- problems_after(\(s) { s$object[[1]] <- "POND_S01"; s })

  expect_equal(problems$code, "wrong_shape")
  expect_equal(problems$row, 1L)
})

test_that("files rows are checked like a table", {
  problems <- problems_after(\(s) { s$files[[1]]$path <- NULL; s })

  expect_equal(problems$code, "missing_field")
  expect_equal(problems$table, "files")
  expect_equal(problems$column, "path")
})

# spec and existing ----------------------------------------------------------

test_that("spec must be an object, but its contents aren't checked", {
  expect_equal(problems_after(\(s) { s$spec <- list(1, 2); s })$code, "wrong_shape")
  expect_equal(nrow(problems_after(\(s) { s$spec <- list(anything = "goes"); s })), 0)
})

test_that("existing must be an object of row lists", {
  expect_equal(problems_after(\(s) { s$existing <- list(1, 2); s })$code, "wrong_shape")
  expect_equal(problems_after(\(s) { s$existing$samples <- list(); s })$code, "unknown_field")
  expect_equal(problems_after(\(s) { s$existing$people <- list(person_id = "jdoe"); s })$code, "wrong_shape")
  expect_equal(problems_after(\(s) { s$existing$people <- list("jdoe"); s })$code, "wrong_shape")
})

# The field list matches the den and FORMAT.md --------------------------------

test_that("each table's fields match the den's columns", {
  con <- local_den_con(file.path(local_den(), "den.sqlite"))

  purrr::walk(stash_table_names(), \(table) {
    info <- DBI::dbGetQuery(con, paste0("PRAGMA table_info(", table, ")"))
    den <- info |>
      # Columns the database fills in never appear in a stash: event_id,
      # columns with a default (created_at, is_active) and integer ids
      # (edge_id, result_id, ...)
      dplyr::filter(
        .data$name != "event_id",
        is.na(.data$dflt_value),
        !(.data$pk > 0 & .data$type == "INTEGER")
      ) |>
      dplyr::transmute(field = .data$name, required = .data$notnull == 1 | .data$pk > 0)

    # An edge result names its edge by its three parts instead of edge_id
    if (table == "edge_result") {
      den <- den |>
        dplyr::filter(.data$field != "edge_id") |>
        dplyr::bind_rows(dplyr::tibble(field = c("parent_id", "child_id", "edge_type"), required = TRUE))
    }

    stash <- stash_fields() |>
      dplyr::filter(.data$part == table) |>
      dplyr::select("field", "required")
    expect_setequal(paste(stash$field, stash$required), paste(den$field, den$required))
  })
})

test_that("FORMAT.md's field tables match the field list", {
  format_md <- readLines(system.file("stash", "FORMAT.md", package = "gopherDen"))

  # The rows of the first table under a heading: each row's field names
  # (several, as in edge_result's first row) and whether they're required
  documented <- function(heading) {
    start <- which(format_md == heading)
    following <- format_md[(start + 1):length(format_md)]
    section <- following[seq_len(match(TRUE, stringr::str_starts(following, "#"), nomatch = length(following) + 1) - 1)]
    rows <- section[stringr::str_starts(section, "\\| `")]
    cells <- stringr::str_split(rows, "\\s*\\|\\s*")
    purrr::map(cells, \(cell) {
      dplyr::tibble(
        field = stringr::str_match_all(cell[2], "`([^`]+)`")[[1]][, 2],
        required = cell[3] == "yes"
      )
    }) |>
      dplyr::bind_rows()
  }

  headings <- c(
    envelope = "## Top level", files = "## `files`",
    purrr::set_names(paste0("### `", stash_table_names(), "`"), stash_table_names())
  )
  purrr::iwalk(headings, \(heading, part) {
    doc <- documented(heading)
    # The top-level table also lists the other parts of a stash
    doc <- dplyr::filter(doc, !.data$field %in% c("files", "spec", "existing"))
    stash <- dplyr::filter(stash_fields(), .data$part == .env$part)
    expect_setequal(paste(doc$field, doc$required), paste(stash$field, stash$required))
  })
})
