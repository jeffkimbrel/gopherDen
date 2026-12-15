test_that("reads the example stash as written", {
  stash <- read_stash(example_stash_path())

  expect_s3_class(stash, "gopher_stash")
  expect_equal(stash$gopher_stash, 1L)
  expect_equal(stash$created_by, "jdoe")
  # Tables stay lists of rows, and string values stay strings
  expect_length(stash$object, 5)
  expect_equal(stash$object[[1]]$object_id, "POND_S01")
  expect_identical(stash$object_result[[3]]$value, "96.4")
  # Empty arrays and objects keep their shape
  expect_identical(stash$existing$people, list())
})

test_that("keeps values' JSON types, so the structure check can see them", {
  path <- local_stash(\(s) {
    s$object_result[[3]]$value <- 96.4
    s$object_result[[4]]$value <- NULL
    s$object_result[[4]]["unit"] <- list(NULL)
    s
  })

  stash <- read_stash(path)

  expect_identical(stash$object_result[[3]]$value, 96.4)
  expect_false("value" %in% names(stash$object_result[[4]]))
  # A JSON null is kept as a NULL element, not dropped
  expect_true("unit" %in% names(stash$object_result[[4]]))
  expect_null(stash$object_result[[4]]$unit)
})

test_that("keeps an integer too long for R's numbers as its exact digits", {
  # 2^53 + 1: R's numbers would round it to 9007199254740992
  path <- local_stash_text('{ "accession": 9007199254740993 }')

  expect_identical(read_stash(path)$accession, "9007199254740993")
})

test_that("an empty object is read, for the structure check to report", {
  stash <- read_stash(local_stash_text("{}"))

  expect_s3_class(stash, "gopher_stash")
  expect_length(stash, 0)
})

test_that("local_stash() with no change gives back the example", {
  expect_equal(
    unclass(read_stash(local_stash())),
    unclass(read_stash(example_stash_path()))
  )
})

test_that("a missing file errors", {
  expect_error(read_stash(file.path(withr::local_tempdir(), "none.stash.json")), "doesn't exist")
})

test_that("a file that isn't JSON errors, showing where", {
  path <- local_stash_text("{ not json")

  expect_error(read_stash(path), "isn't valid JSON")
  expect_error(read_stash(path), "right here")
})

test_that("JSON that isn't an object errors", {
  expect_error(read_stash(local_stash_text("[1, 2]")), "must be a JSON object")
  expect_error(read_stash(local_stash_text("3")), "must be a JSON object")
})

test_that("path must be a single string", {
  expect_error(read_stash(c("a.json", "b.json")), "single file path")
  expect_error(read_stash(NULL), "single file path")
})
