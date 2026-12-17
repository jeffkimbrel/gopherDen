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

**Versions follow the steps:** finishing step N makes the version `0.N.0` (step 1 was 0.1.0). Work toward the next step uses development versions (`0.1.0.9000`, `0.1.0.9001`, ...; `usethis::use_version("dev")`), under a "development version" heading in NEWS.md that becomes `0.N.0` when the step is done. Once step 10 is done, gopherDen replaces gopheR and becomes 1.0.0.

---

## 1. Foundation: make a den and talk to it

## 2. Read a stash

## 3. Write a starter stash

| Function | Replaces | What it does |
|---|---|---|
| `spec_snapshot(con)` *(internal)* | `get_spec_values`, `get_object_types`, `get_edge_types`, `get_result_types`, `get_edge_result_types`, `get_object_file_types`, `get_workflow_file_types` | Reads the spec tables into the stash's `spec` block |
| `new_stash(den, path, existing = FALSE)` | `write_bundle` | Writes the envelope, spec, existing people and empty tables |

**Test:** a round trip. Run `new_stash()`, then `read_stash()`, and check that it passes the structure check.

## 4. Rules in the den, reported through a trial insert (one rule at a time)

| Function or file | Replaces | What it does |
|---|---|---|
| *(file)* `inst/sql/rules.sql` | the 8 `validate_*_with_con` functions | Every rule as a trigger, one commented section each, with a message that starts with a stable code and names the values (`edge_type_not_allowed: asm binned_from genome`). Includes reference triggers (`object_not_found: G9 (child_id)`), since SQLite's foreign key errors don't name the column, and retired-entry triggers (`inactive_spec: edge_type mapped_to (assembly → readset) is retired`) for every spec table. Written as `DROP … IF EXISTS` then `CREATE`, so re-running the file replaces old triggers with the current ones |
| `stash_tables(stash)` *(internal)* ✱ | — | Turns the stash's tables into tibbles, every value text (once the structure check has passed), filling in `created_by` from the envelope |
| `try_insert(con, stash, tables)` *(internal)* ✱ | the 9 `insert_*_with_con` functions | Inside the caller's transaction, inserts the people, the insertion event and every table row by row in dependency order, catching each failure. Returns the problems (code, table, row, message), with knock-on failures grouped under the row that caused them. The caller rolls back or commits |

**Test:** edge spec first: a bad edge in a stash gives the expected problem (code, table, row) from the trial insert, and the den is unchanged afterwards. Then the remaining rules one by one: object type and subtype, result keys, values that suit their key's `value_type`, edge result keys, file roles, external databases, retired spec entries (one case per spec table), references, uniqueness. gopheR's tests are a source of cases: turn each into a fixture in `tests/testthat/fixtures/`. Rules about records already in the den (references to them, ids that clash with them) need a den with data: a test helper, `local_den(template, stashes = ...)`, makes a temp den and loads fixture stashes into it first (with SQL until `ingest_stash()` exists, then through it), e.g. a `pond_reads` stash, then a second stash that builds on it.

## 5. Validate

| Function | Replaces | What it does |
|---|---|---|
| `check_files(stash)` *(internal)* | file checks in `validate_object_files_with_con` | Warns about unreachable paths and checksums that don't match |
| `validate_stash(den, path)` | the validate half of `read_bundle` | Structure check, then the trial insert (always rolled back), plus file checks (including that the files the stash lists exist) and the comparison of the spec snapshot with the den. Returns a report |
| `print.gopher_report()` | `print_ingestion_summary` | Readable report output |

## 6. Ingest

| Function | Replaces | What it does |
|---|---|---|
| `backup_den(den)` | `backup_db` | Timestamped copy of `den.sqlite` in `archive/backups/` (`den_<timestamp>.sqlite`), checked against the original's MD5 so a bad copy is caught before anything is inserted |
| `record_event(con, stash)` *(internal)* ✱ | — | Writes the `insertion_event` row and returns the `event_id`; `try_insert()` calls it after the stash's new people, since the event's `created_by` may be one of them. The `insertion_event_file` rows come after archiving, with the archived paths |
| `archive_stash(den, path)` *(internal)* ✱ | bundle archiving in `read_bundle` | Makes the ingest's folder, `archive/stashes/<YYYY-MM-DD_HHMM>_<stash name>/`, and copies the stash and every file its `files` list names into it. Returns the copies' paths, relative to the den root, for `insertion_event_file` |
| `ingest_stash(den, path)` | `read_bundle` | Validates (the trial insert, rolled back), stops on errors, backs up, then runs the same insert and commits, archives the stash folder and records its files |

**Test:** ingest the example stash and check row counts and the event row. A stash that fails partway leaves the den byte-for-byte unchanged.

## 7. Den setup and upkeep

| Function | Replaces | What it does |
|---|---|---|
| `initialize_den(path, template = "microbial", demo = FALSE)` | `initialize_den` + `copy_den_spec` | Folder, `den.sqlite` (through `create_den()`), `den.yaml`, git (with a `.gitignore` excluding `archive/backups/`), `.Rproj`, `archive/`, skills; the vocabulary from `template`: a shipped template's name, a template `.sql` file, or an existing den (its vocabulary is copied, through `export_template()`); optionally the demo data as event 0 (needs a vocabulary that covers it). `den.yaml` gets an `agent_context` block (the den's naming conventions, pipeline steps and ID formats, read by the agents): copied from the template den when `template` is a den, otherwise a commented-out example to fill in |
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
| `check_den(den)` ✱ | Trial-inserts the den's own rows into a new, empty den with the current rules (rolled back), to report rows that break them |
| `migrate_den(old, new)` ✱ | Upgrades a gopheR den: removes `asv_batch`, adds the event tables and `is_active` on every spec table, creates one legacy event, installs the triggers |

## 9. Amplicon port (close to unchanged)

`read_amplicon`, `read_taxonomy`, `read_clustering`, `trim_clustering`, `restore_clustering`, plus the internal `read_fasta` and `parse_uc` (dropping gopheR's leading dots). These only depend on steps 1 and 6.

## 10. Agents

| Skill | Replaces | What it does |
|---|---|---|
| `inst/skills/` stash-filling skill | `/fill-bundle` | Turns a folder of tool outputs into a stash: proposes objects, edges, results and files, explains its decisions, writes JSON with `new_stash()`, and fixes problems from `validate_stash()`'s report. After writing, it reads the stash back and compares values with the source files, so conversions (`2.50` stored as `2.5`, ids losing leading zeros) are caught before validation. Reads `agent_context` from `den.yaml`. Name to settle (ROADMAP.md: `/burrow`) |

gopheR's `fill-bundle.md` (~730 lines) is the reference for what the agent should infer. Much of its R and openxlsx handling goes away with JSON.

**Test:** in a development den, the skill fills a stash from a sample folder that passes `validate_stash()` and ingests.
