# gopherDen (development version)

* Every spec table has an `is_active` flag. A retired entry (`is_active = 0`)
  stays for the data that already uses it, but new data can't use it, and
  stash snapshots leave it out.
* A stash's `spec` block no longer has `den_name`.
* New dens will get a `.gitignore` that keeps `archive/backups/` out of git.

# gopherDen 0.2.0

gopherDen can read a stash and check its structure.

* `read_stash()` reads a stash file exactly as written, ready for the
  structure check.
* `check_stash_structure()` (internal) finds every structural problem in a
  stash in one pass (missing or unknown fields, lists where a value belongs,
  the version and `built_at` date) and returns them in the validation report's
  shape. Numbers written where strings belong are warnings.
* The example stash is self-contained (it ingests into a fresh `microbial`
  den) and uses every table.
* Stash format: `spec` and `existing` are optional, `built_at` accepts a date
  or a date and time, and numbers where strings belong are accepted with a
  warning.
* Each ingest will get its own folder in `archive/stashes/`, holding the stash
  and the files it lists.
* The `microbial` template's `NCBI` external database is now `BioSample`.
* Plan changes: rules are defined once, in the den, and validation will be a
  trial insert that's rolled back (no staging tables, no R copy of the rules).
  Stashes aren't edited by hand, so the Excel converters are dropped; agents
  are now step 10.

# gopherDen 0.1.0

The foundation is done: gopherDen can make a den and talk to it.

* `den_path()` gives the path of a den's database, `den.sqlite`.
* `den_connect()` opens a connection to a den with foreign keys turned on.
* `with_den()` runs code with a connection and always closes it, even when the
  code fails.
* `den_query()` runs one query against a den and returns a tibble, with `?`
  placeholders for values.
* `create_den()` opens its database the same way as `den_connect()`.

# gopherDen 0.0.6

* `den_templates()` lists the vocabulary templates that come with gopherDen.
* `find_den_root()` finds the den folder containing a path, by walking up to
  the folder holding `den.yaml`.
* Den skills (`/query-den`, `/fetch`, `/gather`) moved to `inst/skills/`;
  they're copied into a den's `.claude/commands/`.
* `R CMD check` is clean: `.data` is imported from rlang, and the package has
  a help page (`?gopherDen`).

# gopherDen 0.0.5

* `create_den()` (internal) builds a den from `schema.sql` and an optional
  vocabulary template, all or nothing.
* Starter vocabularies are now called vocabulary templates, in
  `inst/sql/templates/`.
* A den is the project folder, and its database is always `den.sqlite`.
  Functions will take the den folder, defaulting to the working directory.

# gopherDen 0.0.4

* `run_sql_file()` (internal) runs every statement in a `.sql` file on an open
  connection; dens are built from the package's SQL files with it.
* Insertion events settled in the schema: event kinds `amplicon` and `manual`
  added, people no longer tied to an event, and a `gopher_event_summary` view
  that counts each event's rows.
* Edges get a `description` for free-text notes, like objects.

# gopherDen 0.0.3

* `inst/sql/schema.sql`: the den's full structure as text, at schema version 1,
  with insertion events and an `event_id` on every data table.
* `inst/sql/starters/microbial.sql`: a starting vocabulary for microbial
  ecology dens.

# gopherDen 0.0.2

* Design, data model, stash format and build plan for the rebuild of gopheR's
  data input and validation.
