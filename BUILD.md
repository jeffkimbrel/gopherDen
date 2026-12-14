# gopherDen — Build plan

Every function gopherDen needs to keep gopheR's functionality (minus Excel), in the order to build and test them. It refines DESIGN.md section 9's phases into functions. Names are suggestions.

Like ROADMAP.md, this lists only open work: delete a row when its function is written and tested.

✱ = new, with no gopheR equivalent. *(internal)* = not exported.

## How we work

The user writes each function body. For each function, Claude:
1. writes the signature, roxygen header and testthat tests, which together say what "done" means;
2. leaves the body to the user;
3. reviews it once it's written.

The exception is the SQL in `inst/sql/` (schema, rules, templates, migrations): Claude drafts it, explains it, and we go through it together.

---

## 1. Foundation: make a den and talk to it

| Function | Replaces in gopheR | What it does |
|---|---|---|
| `den_path(den = ".")` | `gopher_db_path` | The den's database: `den.sqlite` in the folder `find_den_root()` finds. Errors if it's missing |
| `den_connect(den = ".")` | `gopher_con` | Opens a connection to the den's database with foreign keys turned on. Its internal helper opens any SQLite file that way, and `create_den()` uses the helper too, since it runs before the den folder exists |
| `with_den(code, den = ".")` | `with_gopher_con` | Connects, runs the code, always disconnects |
| `den_query(sql, den = ".")` | `gopher_query` | One-off query |

**Test:** with `local_den()` (a temp den folder): `den_path()` gives the top-level `den.sqlite` from any folder inside the den, ignores database backups under `archive/`, and errors if `den.sqlite` is missing; connections have foreign keys on and are always closed, even when the code errors.

## 2. Read a stash

| Function | Replaces | What it does |
|---|---|---|
| `read_stash(path)` | first half of `read_bundle` | Parses the JSON into a list of data frames, one per table, plus the envelope |
| `check_stash_structure(stash)` *(internal)* | `preflight_validate_bundle` | Required fields present, every value a string, no unknown fields, date formats (see inst/stash/FORMAT.md) |

**Test:** `inst/stash/example.stash.json` passes; broken copies of it fail with the right messages. Needs no den.

## 3. Write a starter stash

| Function | Replaces | What it does |
|---|---|---|
| `spec_snapshot(con)` *(internal)* | `get_spec_values`, `get_object_types`, `get_edge_types`, `get_result_types`, `get_edge_result_types`, `get_object_file_types`, `get_workflow_file_types` | Reads the spec tables into the stash's `spec` block |
| `new_stash(den, path, existing = FALSE)` | `write_bundle` | Writes the envelope, spec, existing people and empty tables |

**Test:** a round trip. Run `new_stash()`, then `read_stash()`, and check that it passes the structure check.

## 4. Rules inside the den (mostly SQL, one rule at a time)

| Function or file | Replaces | What it does |
|---|---|---|
| *(file)* `inst/sql/rules.sql` | the 8 `validate_*_with_con` functions | Every rule, one commented section each: a trigger and a `gopher_check_*` view over `gopher_stage_*` tables. Written as `DROP … IF EXISTS` then `CREATE`, so re-running the file replaces old rules with the current ones |
| `stage_stash(con, stash)` *(internal)* ✱ | — | Writes the stash tables into the staging tables |
| `clear_stage(con)` *(internal)* ✱ | — | Empties the staging tables |
| `run_checks(con)` *(internal)* ✱ | — | Unions every check view into one problems table |

**Test:** edge spec first. A bad stash gives the expected report row, and a direct `INSERT` of the bad edge is rejected by the trigger. Then the remaining rules one by one: object type and subtype, result keys, edge result keys, file roles, external databases, references, uniqueness. gopheR's tests are a source of cases: turn each into a fixture in `tests/testthat/fixtures/`.

## 5. Validate

| Function | Replaces | What it does |
|---|---|---|
| `check_files(stash)` *(internal)* | file checks in `validate_object_files_with_con` | Warns about unreachable paths and checksums that don't match |
| `validate_stash(den, path)` | the validate half of `read_bundle` | Structure check, then stage, check and clear, plus file checks and a warning if the spec changed since the snapshot. Returns a report |
| `print.gopher_report()` | `print_ingestion_summary` | Readable report output |

## 6. Ingest

| Function | Replaces | What it does |
|---|---|---|
| `backup_den(den)` | `backup_db` | Timestamped copy of `den.sqlite` in `archive/backups/` (`den_<timestamp>.sqlite`) |
| `record_event(con, stash)` *(internal)* ✱ | — | Writes the `insertion_event` and `insertion_event_file` rows and returns the `event_id`. Runs after the stash's new people are inserted, since the event's `created_by` may be one of them |
| `insert_from_stage(con, event_id)` *(internal)* | the 9 `insert_*_with_con` functions | `INSERT…SELECT` per table in a fixed order, filling in units from the spec |
| `archive_stash(den, path)` *(internal)* ✱ | bundle archiving in `read_bundle` | Copies the stash to `archive/stashes/` |
| `ingest_stash(den, path)` | `read_bundle` | Validates, stops on errors, backs up, then inserts everything in one transaction |

**Test:** ingest the example stash and check row counts and the event row. A stash that fails partway leaves the den byte-for-byte unchanged.

## 7. Den setup and upkeep

| Function | Replaces | What it does |
|---|---|---|
| `initialize_den(path, template = "microbial", demo = FALSE)` | `initialize_den` + `copy_den_spec` | Folder, `den.sqlite` (through `create_den()`), `den.yaml`, git, `.Rproj`, `archive/`, skills; the vocabulary from `template`: a shipped template's name, a template `.sql` file, or an existing den (its vocabulary is copied, through `export_template()`); optionally the demo data as event 0 (needs a vocabulary that covers it) |
| `export_template(den, path)` ✱ | `copy_den_spec` | Writes a den's vocabulary (its spec tables) as a template `.sql` file, in the same format as `microbial.sql`: a starting point for new dens, diffable in git, shareable with other labs |
| `install_den_skills(den)` | `update_den_skills` | Copies **every** skill in `inst/skills/` into the den's `.claude/commands/`, replacing older copies. Run after upgrading gopherDen or migrating a den |
| `archive_change(den, script)` | `archive_change` | Records direct SQL edits, including spec changes |
| `remove_demo_data(den)` ✱ | — | Deletes the event 0 rows, after a safety check |
| `den_version(den)` ✱ | — | Reports the schema version (`user_version`) |

Dropped on purpose, because stashes replace them:
- `auto_create_people`;
- `prompt_add_file_role_spec` and `prompt_add_result_key_spec` (stashes don't change the spec);
- `get_next_workflow_ids`;
- all of `workbook.R`.

## 8. Migrating existing dens

| Function | What it does |
|---|---|
| `check_den(den)` ✱ | Runs the rules against the den's real tables, not staging, to report existing violations |
| `migrate_den(old, new)` ✱ | Upgrades a gopheR den: removes `asv_batch`, adds the event tables, creates one legacy event, installs the triggers |

## 9. Amplicon port (close to unchanged)

`read_amplicon`, `read_taxonomy`, `read_clustering`, `trim_clustering`, `restore_clustering`, plus the internal `read_fasta` and `parse_uc` (dropping gopheR's leading dots). These only depend on steps 1 and 6.

## Later

The Excel converters (stash → workbook, workbook → stash), starting from the throwaway `convert_bundle.R` in the user's Dropbox `gopheR/refactor` folder (kept out of the repo because its output holds real data).
