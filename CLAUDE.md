# gopherDen

R package for creating gopher dens and validating/ingesting data into them. It's the rebuild of gopheR's data input and validation, started December 2026. The data model is unchanged and locked; what's being rebuilt is how data gets in and how it's checked.

## The ecosystem

| Layer | What | Where |
|---|---|---|
| gopherDen | This package: create dens, validate and ingest stashes | `~/repos/gopherDen` |
| Den | A project git repo holding a `.den` SQLite file, `den.yaml` and `archive/` | One per project |
| GopherScout | Tauri desktop app (Rust + vanilla JS) that browses dens; shares this repo's ROADMAP.md | `~/repos/gopherscout` |
| gopheR | The predecessor, **frozen at v0.9**. Reference only: old code, tests (a source of fixture cases), the starter den, `/fill-bundle`, AMPLICON_PLANNING.md. Don't reuse its code wholesale | `~/repos/gopheR` |

## What a den holds (summary; details in DATA_MODEL.md)

- **Objects** (`object`): anything tracked (study, site, sample, readset, assembly, genome, set), with `object_type` + `object_subtype`.
- **Edges** (`edge`): directed, read as **"child IS edge_type OF parent"** ("MAG is binned_from assembly"). Allowed combinations are in `edge_spec` (parent_type, child_type, edge_type).
- **Workflows** (`workflow`): the processes that produced things. Results always name one; edges and files may.
- **Results** (`object_result`, `edge_result`): append-only key/value measurements. Never updated in place; re-analysis adds new rows under a new workflow. No units in key names.
- **Files** (`object_file`, `workflow_file`): paths with a role and optional checksum; heavy data stays on disk, often on remote systems.
- **People** (`people`), **external ids** (`external_db`, `external_id`), **amplicon tables** (`primer_set`, `asv`, `amplicon_asv`, `asv_taxonomy`, `asv_cluster`; carried over unchanged).
- **Spec tables** (`object_type`, `object_subtype`, `edge_spec`, `object_result_spec`, `edge_result_spec`, `object_file_type_spec`, `workflow_file_type_spec`): the den's vocabulary. **Same table structure in every den; the vocabulary differs per den.**

## The rebuild in brief (details and decisions in DESIGN.md)

- **The `.den` is self-contained.** Structure, vocabulary and rules all live in the database, so any language or tool can read and check a den without R.
- **Each spec rule exists twice in SQL, both inside the den:** a trigger (the guard that's always on) and a `gopher_check_*` view over `gopher_stage_*` staging tables (the full report people see). Keep each pair in agreement, with test fixtures covering both. Staging tables are ordinary tables, empty except during an ingest (views stored in the den can't use TEMP tables).
- **Stashes are JSON.** Excel exists only as converters (JSON → review workbook, workbook → JSON). No Excel ingest code.
- **Ingest:** read stash → staging tables → check views (+ path/checksum checks in R) → report; stop on errors → backup → insert from staging in one transaction → record the import.
- **Stashes only insert data** (no spec changes, no corrections in v1). Unknown types, keys or roles fail validation; spec changes are edits to the den itself.
- **Every ingest is an insertion event**: an `insertion_event` row (from the stash's envelope), linked files (stash, agent session log, scripts) and an `event_id` on every inserted data row (people, being reference information, have none). Stashes stay on disk in the den folder, not inside the `.den`.
- **R is the outer code** (reading files, staging, backups, path/checksum checks, reports). Python is deferred.
- **Schema as text:** `inst/sql/schema.sql` plus numbered migrations, with `PRAGMA user_version` as the schema version. Dens from gopheR are upgraded by a migration that first reports existing rule violations.
- **Phases** are in DESIGN.md section 9; the function-by-function build order is in BUILD.md. Check BUILD.md for what's next.

## Key documents

- **DATA_MODEL.md**: tables, columns, conventions, modeling guidance. The locked part.
- **inst/stash/FORMAT.md**: the stash format (the JSON file of new data a den ingests), with `example.stash.json`. Ships with the package so den agents can read it.
- **DESIGN.md**: the rebuild's design and decisions (marked **Decided** with a date). Read before changing how validation or ingest works.
- **BUILD.md**: every function to write, what it replaces in gopheR, and the order to build and test them.
- **ROADMAP.md**: open work for gopherDen and GopherScout.

## Working rules

- **Never commit, push or tag.** The user does all git writes. When changes are ready, say so and stop. A general "go ahead" is not permission to commit or push.
- **No Claude attribution.** Never add a Co-Authored-By line or any other Claude authorship to commits, PRs or files.
- ROADMAP.md lists only open work. When an item is finished, or turns out to already exist, delete it entirely: no strikethrough, no "done" notes. Git history is the record of what was done.
- When a design question gets decided, record it in DESIGN.md (**Decided**, with the date) rather than leaving it only in a conversation.
- Default to putting rules in the den, not in R.
- **The user writes the function bodies.** For each function, Claude writes the signature, roxygen header and tests, then reviews the user's body. Don't write function bodies unless asked. `schema.sql` is the exception (Claude drafts it). Details in BUILD.md.
- BUILD.md, like ROADMAP.md, lists only open work: delete a row once its function is written and tested.
- Den skills live in `inst/.claude/commands/` and are copied into dens; they aren't skills for developing this package.

## Coding conventions (carried from gopheR)

- Native pipe `|>`; explicit namespacing (`dplyr::`, `DBI::`, ...); `.data$column` inside dplyr verbs.
- Prefer joins or `purrr::map_*()` over loops.
- Pass an explicit den/connection handle; avoid hidden global state.
- Internal functions get no name prefix (no leading dot); they're marked `@keywords internal` in roxygen instead of `@export`, so they still get a help page (`?name` after `load_all()`) that's left out of the index. Amplicon helpers ported from gopheR drop their dots (`.read_fasta` → `read_fasta`).
- One file per main function, named after it (`R/create_den.R`). Small helpers used only by that function stay in its file.
- Every function gets an `@family` tag naming its group as a phrase (`sql functions`, `den setup functions`, ...). It links related help pages ("Other sql functions:") and gives pkgdown its reference sections (`has_concept("den setup functions")` in `_pkgdown.yml`).
- SQL lives in `inst/sql/`; test fixtures (known-good and known-bad stashes with expected reports) in `tests/testthat/fixtures/`.
