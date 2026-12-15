test_that("runs the code on the den's database and returns its result", {
  den <- local_den()

  tables <- with_den(\(con) DBI::dbListTables(con), den)

  expect_true("object" %in% tables)
})

test_that("accepts a formula", {
  den <- local_den()

  expect_true("object" %in% with_den(~ DBI::dbListTables(.x), den))
})

test_that("the connection has foreign keys on", {
  den <- local_den()

  fk <- with_den(\(con) DBI::dbGetQuery(con, "PRAGMA foreign_keys")$foreign_keys, den)

  expect_equal(fk, 1)
})

test_that("works by default from the working directory", {
  den <- local_den()
  withr::local_dir(den)

  expect_true("object" %in% with_den(\(con) DBI::dbListTables(con)))
})

test_that("the connection is closed after the code finishes", {
  den <- local_den()
  seen <- NULL

  with_den(\(con) seen <<- con, den)

  expect_false(DBI::dbIsValid(seen))
})

test_that("the connection is closed even when the code errors", {
  den <- local_den()
  seen <- NULL

  expect_error(
    with_den(\(con) {
      seen <<- con
      stop("boom")
    }, den),
    "boom"
  )
  expect_false(DBI::dbIsValid(seen))
})

test_that("code that isn't a function errors before connecting", {
  den <- local_den()

  expect_error(with_den("not a function", den))
})
