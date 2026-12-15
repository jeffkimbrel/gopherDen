test_that("returns the query's results as a tibble", {
  den <- local_den(template = "microbial")

  types <- den_query("SELECT object_type FROM object_type ORDER BY object_type", den = den)

  expect_s3_class(types, "tbl_df")
  expect_true("sample" %in% types$object_type)
})

test_that("binds values to ? placeholders", {
  den <- local_den(template = "microbial")

  found <- den_query(
    "SELECT object_type FROM object_type WHERE object_type = ?",
    params = list("sample"),
    den = den
  )

  expect_equal(found$object_type, "sample")
})

test_that("a query with no matches gives an empty tibble with its columns", {
  den <- local_den()

  none <- den_query("SELECT object_id, label FROM object", den = den)

  expect_equal(nrow(none), 0)
  expect_named(none, c("object_id", "label"))
})

test_that("works by default from the working directory", {
  den <- local_den()
  withr::local_dir(den)

  expect_equal(den_query("SELECT 1 AS one")$one, 1)
})

test_that("sql must be a single string", {
  den <- local_den()

  expect_error(den_query(c("SELECT 1", "SELECT 2"), den = den), "single string")
  expect_error(den_query(NULL, den = den), "single string")
})

test_that("bad SQL errors", {
  den <- local_den()

  expect_error(den_query("SELECT * FROM no_such_table", den = den), "no_such_table")
})
