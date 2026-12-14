test_that("finds the den from its own folder", {
  den <- local_den()

  expect_equal(find_den_root(den), normalizePath(den))
})

test_that("finds the den from a folder inside it", {
  den <- local_den()
  sub <- file.path(den, "archive", "backups")
  dir.create(sub, recursive = TRUE)

  expect_equal(find_den_root(sub), normalizePath(den))
})

test_that("finds the den from a file inside it", {
  den <- local_den()
  stash <- file.path(den, "pond.stash.json")
  writeLines("{}", stash)

  expect_equal(find_den_root(stash), normalizePath(den))
})

test_that("defaults to the working directory", {
  den <- local_den()
  sub <- file.path(den, "archive")
  dir.create(sub)
  withr::local_dir(sub)

  expect_equal(find_den_root(), normalizePath(den))
})

test_that("errors outside a den", {
  outside <- withr::local_tempdir()

  expect_error(find_den_root(outside), "isn't inside a den")
})

test_that("errors if the path doesn't exist", {
  expect_error(find_den_root(file.path(tempdir(), "no_such_folder")), "doesn't exist")
})
