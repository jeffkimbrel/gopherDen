# gopherDen

R package for creating gopher dens and validating/ingesting data into them. It's the rebuild of gopheR's data input and validation, started December 2026. The data model is unchanged and locked; what's being rebuilt is how data gets in and how it's checked.

## The ecosystem

| Layer | What | Where |
|---|---|---|
| gopherDen | This package: create dens, validate and ingest changesets | `~/repos/gopherDen` |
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
- **Changesets are JSON.** Excel exists only as converters (JSON → review workbook, workbook → JSON). No Excel ingest code.
- **Ingest:** read changeset → staging tables → check views (+ path/checksum checks in R) → report; stop on errors → backup → insert from staging in one transaction → record the import.
- **No spec changes during ingest.** Unknown types, keys or roles fail validation; spec changes are a separate step.
- **R is the outer code** (reading files, staging, backups, path/checksum checks, reports). Python is deferred.
- **Schema as text:** `inst/sql/schema.sql` plus numbered migrations, with `PRAGMA user_version` as the schema version. Dens from gopheR are upgraded by a migration that first reports existing rule violations.
- **Phases** are in DESIGN.md section 9; check there for what's next.

## Key documents

- **DATA_MODEL.md**: tables, columns, conventions, modeling guidance. The locked part.
- **DESIGN.md**: the rebuild's design and decisions (marked **Decided** with a date). Read before changing how validation or ingest works.
- **ROADMAP.md**: open work for gopherDen and GopherScout.

## Working rules

- ROADMAP.md lists only open work. When an item is finished, or turns out to already exist, delete it entirely: no strikethrough, no "done" notes. Git history is the record of what was done.
- When a design question gets decided, record it in DESIGN.md (**Decided**, with the date) rather than leaving it only in a conversation.
- Default to putting rules in the den, not in R.
- Den skills live in `inst/.claude/commands/` and are copied into dens; they aren't skills for developing this package.

## Coding conventions (carried from gopheR)

- Native pipe `|>`; explicit namespacing (`dplyr::`, `DBI::`, ...); `.data$column` inside dplyr verbs.
- Prefer joins or `purrr::map_*()` over loops.
- Pass an explicit den/connection handle; avoid hidden global state.
- SQL lives in `inst/sql/`; test fixtures (known-good and known-bad changesets with expected reports) in `tests/testthat/fixtures/`.
