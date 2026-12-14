# Shared test helpers (testthat loads helper-*.R before the tests)

# An in-memory database, disconnected when the calling test ends.
local_memory_db <- function(env = parent.frame()) {
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  withr::defer(DBI::dbDisconnect(con), envir = env)
  con
}

# Writes `lines` to a temporary .sql file, deleted when the calling test ends.
local_sql_file <- function(lines, name = "test.sql", env = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = env)
  path <- file.path(dir, name)
  writeLines(lines, path)
  path
}

# Opens a den read-only, disconnected when the calling test ends.
local_den_con <- function(path, env = parent.frame()) {
  con <- DBI::dbConnect(RSQLite::SQLite(), path, flags = RSQLite::SQLITE_RO)
  withr::defer(DBI::dbDisconnect(con), envir = env)
  con
}

# Makes a den folder in a temporary folder: den.yaml plus a den.sqlite from
# create_den(). Deleted when the calling test ends. Returns the folder's path.
local_den <- function(template = NULL, env = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = env)
  writeLines("name: Test den", file.path(dir, "den.yaml"))
  create_den(file.path(dir, "den.sqlite"), template = template)
  dir
}
