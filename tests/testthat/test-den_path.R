test_that("gives den.sqlite at the top of the den", {
  den <- local_den()

  expect_equal(den_path(den), file.path(normalizePath(den), "den.sqlite"))
})

test_that("works from a folder inside the den", {
  den <- local_den()
  sub <- file.path(den, "archive", "stashes")
  dir.create(sub, recursive = TRUE)

  expect_equal(den_path(sub), file.path(normalizePath(den), "den.sqlite"))
})

test_that("defaults to the working directory", {
  den <- local_den()
  withr::local_dir(den)

  expect_equal(den_path(), file.path(normalizePath(den), "den.sqlite"))
})

test_that("ignores database copies in archive/", {
  den <- local_den()
  backups <- file.path(den, "archive", "backups")
  dir.create(backups, recursive = TRUE)
  file.copy(file.path(den, "den.sqlite"), file.path(backups, "den.sqlite"))
  file.copy(file.path(den, "den.sqlite"), file.path(backups, "den_20261214_1530.sqlite"))

  expect_equal(den_path(backups), file.path(normalizePath(den), "den.sqlite"))
})

test_that("errors if the den has no den.sqlite", {
  den <- local_den()
  file.remove(file.path(den, "den.sqlite"))

  expect_error(den_path(den), "has no database")
})

test_that("errors outside a den", {
  expect_error(den_path(withr::local_tempdir()), "isn't inside a den")
})
