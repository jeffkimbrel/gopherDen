# Stash helpers for tests (testthat loads helper-*.R before the tests)

# The example stash shipped with the package.
example_stash_path <- function() {
  system.file("stash", "example.stash.json", package = "gopherDen")
}

# Reads the example stash, applies `change` (a function that takes the parsed
# stash and returns it changed) and writes the result to a temporary
# .stash.json file, deleted when the calling test ends. Returns the file's path.
# With no `change`, the file holds the example unchanged.
local_stash <- function(change = identity, env = parent.frame()) {
  stash <- jsonlite::read_json(example_stash_path(), simplifyVector = FALSE)
  stash <- change(stash)

  path <- withr::local_tempfile(fileext = ".stash.json", .local_envir = env)
  # digits = NA writes numbers in full (the default rounds to 4 digits);
  # null = "null" writes NULL inside a list as JSON null.
  jsonlite::write_json(stash, path, auto_unbox = TRUE, digits = NA, null = "null", pretty = TRUE)
  path
}

# Writes `text` as-is to a temporary .stash.json file, for files that can't be
# made from the example (not JSON, not an object). Returns the file's path.
local_stash_text <- function(text, env = parent.frame()) {
  path <- withr::local_tempfile(fileext = ".stash.json", .local_envir = env)
  writeLines(text, path)
  path
}
