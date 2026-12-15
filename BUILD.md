# gopherDen — Build plan

Every function gopherDen needs to keep gopheR's functionality (minus Excel), in the order to build and test them. It refines DESIGN.md section 9's phases into functions. Names are suggestions.

Like ROADMAP.md, this lists only open work: delete a row when its function is written and tested.

✱ = new, with no gopheR equivalent. *(internal)* = not exported.

## How we work

The user writes each function body. For each function, Claude:
1. writes the signature, roxygen header and testthat tests, which together say what "done" means;
2. leaves the body to the user;
3. reviews it once it's written.

When the user asks Claude to write a body, Claude delivers one `.R` file at a time (the main function with its own helpers), and the user goes through it before the next file.

The exception is the SQL in `inst/sql/` (schema, rules, templates, migrations): Claude drafts it, explains it, and we go through it together.

**Versions follow the steps:** finishing step N makes the version `0.N.0` (step 1 was 0.1.0). Work toward the next step uses development versions (`0.1.0.9000`, `0.1.0.9001`, ...; `usethis::use_version("dev")`), under a "development version" heading in NEWS.md that becomes `0.N.0` when the step is done. Once step 11 is done, gopherDen replaces gopheR and becomes 1.0.0.

---

## 1. Foundation: make a den and talk to it

## 2. Read a stash

| Function | Replaces | What it does |
|---|---|---|
| `read_stash(path)` | first half of `read_bundle` | Parses the JSON, keeping every value as written (a number stays a number, so the structure check can see it). Errors only when there's nothing to check: no file, or not JSON |
| `check_stash_structure(stash)` *(internal)* | `preflight_validate_bundle` | Returns a tibble of problems in the report's shape (DESIGN.md 3.3), all found in one pass: required fields, single values (numbers are a warning, lists an error), no unknown fields or tables, date formats, supported version, the shape of `spec`, `existing` and `files` (see inst/stash/FORMAT.md) |

**Test:** `inst/stash/example.stash.json` passes; broken copies of it give the right problems. A `local_stash(change)` helper reads the example, applies `change` and writes it to a temp file, so each test shows the one thing it breaks. Needs no den.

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
| `stage_stash(con, stash)` *(internal)* ✱ | — | Turns the stash's tables into tibbles (every value text, once the structure check has passed) and writes them into the staging tables |
| `clear_stage(con)` *(internal)* ✱ | — | Empties the staging tables |
| `run_checks(con)` *(internal)* ✱ | — | Unions every check view into one problems table |

**Test:** edge spec first. A bad stash gives the expected report row, and a direct `INSERT` of the bad edge is rejected by the trigger. Then the remaining rules one by one: object type and subtype, result keys, values that suit their key's `value_type`, edge result keys, file roles, external databases, references, uniqueness. gopheR's tests are a source of cases: turn each into a fixture in `tests/testthat/fixtures/`. Rules about records already in the den (references to them, ids that clash with them) need a den with data: a test helper, `local_den(template, stashes = ...)`, makes a temp den and loads fixture stashes into it first (with SQL until `ingest_stash()` exists, then through it), e.g. a `pond_reads` stash, then a second stash that builds on it.

## 5. Validate

| Function | Replaces | What it does |
|---|---|---|
| `check_files(stash)` *(internal)* | file checks in `validate_object_files_with_con` | Warns about unreachable paths and checksums that don't match |
| `validate_stash(den, path)` | the validate half of `read_bundle` | Structure check, then stage, check and clear, plus file checks (including that the files the stash lists exist) and the comparison of the spec snapshot with the den. Returns a report |
| `print.gopher_report()` | `print_ingestion_summary` | Readable report output |

## 6. Ingest

| Function | Replaces | What it does |
|---|---|---|
| `backup_den(den)` | `backup_db` | Timestamped copy of `den.sqlite` in `archive/backups/` (`den_<timestamp>.sqlite`) |
| `record_event(con, stash)` *(internal)* ✱ | — | Writes the `insertion_event` and `insertion_event_file` rows and returns the `event_id`. Runs after the stash's new people are inserted, since the event's `created_by` may be one of them |
| `insert_from_stage(con, event_id)` *(internal)* | the 9 `insert_*_with_con` functions | `INSERT…SELECT` per table in a fixed order, filling in units from the spec |
| `archive_stash(den, path)` *(internal)* ✱ | bundle archiving in `read_bundle` | Makes the ingest's folder, `archive/stashes/<YYYY-MM-DD_HHMM>_<stash name>/`, and copies the stash and every file its `files` list names into it. Returns the copies' paths, relative to the den root, for `insertion_event_file` |
| `ingest_stash(den, path)` | `read_bundle` | Validates, stops on errors, backs up, then inserts everything in one transaction |

**Test:** ingest the example stash and check row counts and the event row. A stash that fails partway leaves the den byte-for-byte unchanged.

## 7. Den setup and upkeep

| Function | Replaces | What it does |
|---|---|---|
| `initialize_den(path, template = "microbial", demo = FALSE)` | `initialize_den` + `copy_den_spec` | Folder, `den.sqlite` (through `create_den()`), `den.yaml`, git, `.Rproj`, `archive/`, skills; the vocabulary from `template`: a shipped template's name, a template `.sql` file, or an existing den (its vocabulary is copied, through `export_template()`); optionally the demo data as event 0 (needs a vocabulary that covers it). `den.yaml` gets an `agent_context` block (the den's naming conventions, pipeline steps and ID formats, read by the agents): copied from the template den when `template` is a den, otherwise a commented-out example to fill in |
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

## 10. Excel converters

For people who fill in or review data by hand. Excel is only a view of a stash: there's no Excel ingest code.

| Function | Replaces | What it does |
|---|---|---|
| `render_review_workbook(stash, path)` | `write_bundle` + `workbook.R` | Writes a stash as a workbook, one sheet per table, with dropdowns from the stash's `spec` block |
| `stash_from_workbook(path, stash)` | the Excel half of `read_bundle` | Reads an edited workbook back into a stash, every value as text |

Start from the throwaway `convert_bundle.R` in the user's Dropbox `gopheR/refactor` folder (kept out of the repo because its output holds real data).

**Test:** a round trip. `example.stash.json` → workbook → stash gives back the same stash, and ids like `001` stay text.

## 11. Agents

| Skill | Replaces | What it does |
|---|---|---|
| `inst/skills/` stash-filling skill | `/fill-bundle` | Turns a folder of tool outputs into a stash: proposes objects, edges, results and files, explains its decisions, writes JSON with `new_stash()`, and fixes problems from `validate_stash()`'s report. After writing, it reads the stash back and compares values with the source files, so conversions (`2.50` stored as `2.5`, ids losing leading zeros) are caught before validation. Reads `agent_context` from `den.yaml`. Name to settle (ROADMAP.md: `/burrow`) |

gopheR's `fill-bundle.md` (~730 lines) is the reference for what the agent should infer. Much of its R and openxlsx handling goes away with JSON.

**Test:** in a development den, the skill fills a stash from a sample folder that passes `validate_stash()` and ingests.
