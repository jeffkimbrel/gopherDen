test_that("lists the shipped templates by name", {
  templates <- den_templates()

  expect_type(templates, "character")
  expect_true("microbial" %in% templates)
  expect_false(any(stringr::str_detect(templates, "\\.sql$")))
})

test_that("every listed template can be used to create a den", {
  for (t in den_templates()) {
    path <- file.path(withr::local_tempdir(), "den.sqlite")
    expect_no_error(create_den(path, template = t))
  }
})
