# Helpers ---------------------------------------------------------------------

# Every table schema.sql creates. Update this when the schema changes.
schema_tables <- c(
  "insertion_event", "insertion_event_file",
  "people",
  "object_type", "object_subtype", "edge_spec", "object_result_spec",
  "edge_result_spec", "object_file_type_spec", "workflow_file_type_spec",
  "external_db",
  "workflow", "object", "edge", "object_result", "edge_result",
  "object_file", "workflow_file", "external_id",
  "primer_set", "asv", "amplicon_asv", "asv_taxonomy", "asv_cluster"
)

# Every view schema.sql creates (rules add more in step 4).
schema_views <- c("gopher_event_summary")

spec_tables <- c(
  "object_type", "object_subtype", "edge_spec", "object_result_spec",
  "edge_result_spec", "object_file_type_spec", "workflow_file_type_spec",
  "external_db"
)

row_count <- function(con, table) {
  DBI::dbGetQuery(con, paste0("SELECT COUNT(*) AS n FROM ", table))$n
}

# Tests -----------------------------------------------------------------------

test_that("creates a den with every table and the schema version", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")

  create_den(path)

  expect_true(file.exists(path))
  con <- local_den_con(path)
  tables <- DBI::dbGetQuery(
    con,
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name <> 'sqlite_sequence'"
  )$name
  expect_setequal(tables, schema_tables)
  views <- DBI::dbGetQuery(con, "SELECT name FROM sqlite_master WHERE type = 'view'")$name
  expect_setequal(views, schema_views)
  expect_equal(DBI::dbGetQuery(con, "PRAGMA user_version")$user_version, 1)
})

test_that("returns the path invisibly", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")

  expect_invisible(out <- create_den(path))
  expect_equal(out, path)
})

test_that("without a template, the spec tables are empty", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")

  create_den(path)

  con <- local_den_con(path)
  for (t in spec_tables) {
    expect_equal(row_count(con, t), 0, info = t)
  }
})

test_that("a template fills the vocabulary without breaking foreign keys", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")

  create_den(path, template = "microbial")

  con <- local_den_con(path)
  expect_gt(row_count(con, "object_type"), 0)
  expect_gt(row_count(con, "edge_spec"), 0)
  expect_gt(row_count(con, "object_result_spec"), 0)
  expect_equal(nrow(DBI::dbGetQuery(con, "PRAGMA foreign_key_check")), 0)
  expect_equal(row_count(con, "object"), 0)
  expect_equal(row_count(con, "people"), 0)
})

test_that("every shipped template loads cleanly", {
  templates <- tools::file_path_sans_ext(
    list.files(system.file("sql", "templates", package = "gopherDen"), pattern = "\\.sql$")
  )
  expect_true("microbial" %in% templates)

  for (s in templates) {
    path <- file.path(withr::local_tempdir(), paste0(s, ".sqlite"))
    create_den(path, template = s)
    con <- local_den_con(path)
    expect_equal(nrow(DBI::dbGetQuery(con, "PRAGMA foreign_key_check")), 0, info = s)
  }
})

test_that("a template can be a .sql file path", {
  dir <- withr::local_tempdir()
  template <- file.path(dir, "tiny.sql")
  writeLines(c(
    "INSERT INTO object_type (object_type, description) VALUES ('widget', 'A test type');"
  ), template)
  path <- file.path(dir, "den.sqlite")

  create_den(path, template = template)

  con <- local_den_con(path)
  expect_equal(DBI::dbGetQuery(con, "SELECT object_type FROM object_type")$object_type, "widget")
})

test_that("a failing template leaves no file behind", {
  dir <- withr::local_tempdir()
  template <- file.path(dir, "broken.sql")
  # A subtype for an object type that doesn't exist: breaks a foreign key.
  writeLines("INSERT INTO object_subtype (object_type, object_subtype) VALUES ('ghost', 'x');", template)
  path <- file.path(dir, "den.sqlite")

  expect_error(create_den(path, template = template), "broken\\.sql")
  expect_false(file.exists(path))
})

test_that("never overwrites an existing file", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")
  writeLines("not a den", path)

  expect_error(create_den(path), "exists")
  expect_equal(readLines(path), "not a den")
})

test_that("errors if the folder doesn't exist", {
  path <- file.path(withr::local_tempdir(), "no_such_folder", "den.sqlite")

  expect_error(create_den(path))
  expect_false(file.exists(path))
})

test_that("a template file that doesn't exist errors and creates no file", {
  dir <- withr::local_tempdir()
  path <- file.path(dir, "den.sqlite")

  expect_error(create_den(path, template = file.path(dir, "missing.sql")), "missing\\.sql")
  expect_false(file.exists(path))
})

test_that("template must be a single string", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")

  expect_error(create_den(path, template = c("a", "b")), "single")
  expect_error(create_den(path, template = 5), "single")
  expect_false(file.exists(path))
})

test_that("an unknown template errors, names it, and creates no file", {
  path <- file.path(withr::local_tempdir(), "den.sqlite")

  err <- expect_error(create_den(path, template = "no_such_template"), "no_such_template")
  expect_equal(err$call, quote(create_den(path, template = "no_such_template")))
  expect_false(file.exists(path))
})
