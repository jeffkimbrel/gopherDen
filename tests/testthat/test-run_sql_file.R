# Tests -----------------------------------------------------------------------

test_that("runs every statement, not just the first", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "CREATE TABLE a (x);",
    "CREATE TABLE b (y);",
    "INSERT INTO a VALUES (1);"
  ))

  n <- run_sql_file(con, f)

  expect_equal(n, 3)
  expect_setequal(DBI::dbListTables(con), c("a", "b"))
  expect_equal(DBI::dbGetQuery(con, "SELECT x FROM a")$x, 1)
})

test_that("returns the count invisibly", {
  con <- local_memory_db()
  f <- local_sql_file("CREATE TABLE a (x);")

  expect_invisible(run_sql_file(con, f))
})

test_that("statements can span lines and share a line", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "CREATE TABLE a (",
    "  x INTEGER,",
    "  y TEXT",
    "); CREATE TABLE b (z);"
  ))

  expect_equal(run_sql_file(con, f), 2)
  expect_setequal(DBI::dbListTables(con), c("a", "b"))
})

test_that("comment-only chunks and blank lines are skipped", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "-- a header comment",
    "",
    "CREATE TABLE a (x); -- trailing comment",
    "-- a comment between statements; with a semicolon",
    "",
    "CREATE TABLE b (y);",
    "-- a closing comment"
  ))

  expect_equal(run_sql_file(con, f), 2)
})

test_that("a file with no statements runs nothing", {
  con <- local_memory_db()
  f <- local_sql_file(c("-- nothing here", ""))

  expect_equal(run_sql_file(con, f), 0)
})

test_that("semicolons and -- inside quoted strings don't split statements", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "CREATE TABLE a (x TEXT);",
    "INSERT INTO a VALUES ('one; two'), ('it''s -- not a comment');"
  ))

  expect_equal(run_sql_file(con, f), 2)
  expect_equal(
    DBI::dbGetQuery(con, "SELECT x FROM a ORDER BY rowid")$x,
    c("one; two", "it's -- not a comment")
  )
})

test_that("a CREATE TRIGGER block is one statement", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "CREATE TABLE a (x);",
    "CREATE TABLE log (msg);",
    "CREATE TRIGGER a_guard BEFORE INSERT ON a",
    "WHEN NEW.x < 0",
    "BEGIN",
    "  INSERT INTO log VALUES ('rejected');",
    "  SELECT RAISE(ABORT, 'x_negative');",
    "END;",
    "CREATE TABLE b (y);"
  ))

  expect_equal(run_sql_file(con, f), 4)
  expect_true("b" %in% DBI::dbListTables(con))
  expect_error(DBI::dbExecute(con, "INSERT INTO a VALUES (-1)"), "x_negative")
  expect_equal(DBI::dbExecute(con, "INSERT INTO a VALUES (1)"), 1)
})

test_that("an empty file runs nothing", {
  con <- local_memory_db()
  f <- local_sql_file(character())

  expect_equal(run_sql_file(con, f), 0)
})

test_that("CASE ... END inside a trigger body doesn't end the trigger", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "CREATE TABLE a (x);",
    "CREATE TABLE log (msg);",
    "CREATE TRIGGER a_log AFTER INSERT ON a",
    "BEGIN",
    "  INSERT INTO log VALUES (CASE WHEN NEW.x > 0 THEN 'positive' ELSE 'not positive' END);",
    "  INSERT INTO log VALUES ('done');",
    "END;",
    "CREATE TABLE b (y);"
  ))

  expect_equal(run_sql_file(con, f), 4)
  DBI::dbExecute(con, "INSERT INTO a VALUES (5)")
  expect_equal(
    DBI::dbGetQuery(con, "SELECT msg FROM log ORDER BY rowid")$msg,
    c("positive", "done")
  )
})

test_that("trigger keywords are case-insensitive", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "create table a (x);",
    "create trigger a_guard before insert on a",
    "begin",
    "  select raise(abort, 'no_inserts');",
    "end;"
  ))

  expect_equal(run_sql_file(con, f), 2)
  expect_error(DBI::dbExecute(con, "INSERT INTO a VALUES (1)"), "no_inserts")
})

test_that("columns or values named like keywords don't start a trigger block", {
  con <- local_memory_db()
  f <- local_sql_file(c(
    "CREATE TABLE period (begin_date TEXT, end_date TEXT);",
    "INSERT INTO period VALUES ('begin', 'end');",
    "CREATE TABLE b (y);"
  ))

  expect_equal(run_sql_file(con, f), 3)
})

test_that("a failing statement errors with the file and its position", {
  con <- local_memory_db()
  f <- local_sql_file(
    c(
      "CREATE TABLE a (x);",
      "INSERT INTO no_such_table VALUES (1);"
    ),
    name = "broken.sql"
  )

  err <- expect_error(run_sql_file(con, f))
  expect_match(conditionMessage(err), "broken\\.sql")
  expect_match(conditionMessage(err), "statement 2")
})

test_that("a missing file errors", {
  con <- local_memory_db()

  expect_error(run_sql_file(con, file.path(tempdir(), "no_such_file.sql")))
})

test_that("runs the package's schema.sql and templates", {
  con <- local_memory_db()

  expect_gt(run_sql_file(con, system.file("sql", "schema.sql", package = "gopherDen")), 0)
  templates <- list.files(system.file("sql", "templates", package = "gopherDen"), full.names = TRUE)
  for (s in templates) {
    expect_gt(run_sql_file(con, s), 0)
  }
})
