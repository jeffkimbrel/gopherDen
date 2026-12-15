test_that("connects to the den's database", {
  den <- local_den()

  con <- den_connect(den)
  withr::defer(DBI::dbDisconnect(con))

  expect_s4_class(con, "SQLiteConnection")
  expect_equal(normalizePath(DBI::dbGetInfo(con)$dbname), den_path(den))
  expect_true("object" %in% DBI::dbListTables(con))
})

test_that("works from a folder inside the den, and by default from the working directory", {
  den <- local_den()
  sub <- file.path(den, "archive")
  dir.create(sub)

  con <- den_connect(sub)
  withr::defer(DBI::dbDisconnect(con))
  expect_equal(normalizePath(DBI::dbGetInfo(con)$dbname), den_path(den))

  withr::local_dir(sub)
  con2 <- den_connect()
  withr::defer(DBI::dbDisconnect(con2))
  expect_equal(normalizePath(DBI::dbGetInfo(con2)$dbname), den_path(den))
})

test_that("foreign keys are enforced", {
  den <- local_den()
  con <- den_connect(den)
  withr::defer(DBI::dbDisconnect(con))

  expect_equal(DBI::dbGetQuery(con, "PRAGMA foreign_keys")$foreign_keys, 1)
  # An event naming a person who isn't in the den breaks a foreign key.
  expect_error(
    DBI::dbExecute(con, "INSERT INTO insertion_event (created_by) VALUES ('nobody')"),
    "FOREIGN KEY"
  )
})

test_that("a missing database errors and isn't created", {
  den <- local_den()
  file.remove(file.path(den, "den.sqlite"))

  expect_error(den_connect(den), "has no database")
  expect_false(file.exists(file.path(den, "den.sqlite")))
})

test_that("connect_sqlite() opens any SQLite file with foreign keys on", {
  path <- file.path(withr::local_tempdir(), "any.sqlite")

  con <- connect_sqlite(path)
  withr::defer(DBI::dbDisconnect(con))

  expect_true(file.exists(path))
  expect_equal(DBI::dbGetQuery(con, "PRAGMA foreign_keys")$foreign_keys, 1)
})
