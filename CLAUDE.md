# gopherDen

R package for creating gopher dens and validating/ingesting data into them. It's the rebuild of gopheR's data input and validation, started December 2026. The data model is unchanged and locked; what's being rebuilt is how data gets in and how it's checked.

## The ecosystem

| Layer | What | Where |
|---|---|---|
| gopherDen | This package: create dens, validate and ingest stashes | This repo |
| Den | A project folder (a git repo and RStudio project) holding the database `den.sqlite`, `den.yaml` and `archive/` | One per project |
| GopherScout | Tauri desktop app (Rust + vanilla JS) that browses dens; shares this repo's ROADMAP.md | `../gopherscout` |
| gopheR | The predecessor, **frozen at v0.9**. Reference only: old code, tests (a source of fixture cases), the starter den, `/fill-bundle`, AMPLICON_PLANNING.md. Don't reuse its code wholesale | `../gopheR` |

The sister repos sit next to this one, wherever the repos folder is on a given machine; paths above are relative to this repo.

**Reference dens** (real data; open read-only, never modify), in `~/Library/CloudStorage/Dropbox/working/gopheR/`:
- `scout/gopher_demo_den/gopher.den`: the newest gopheR den, the model for `schema.sql`
- `scout/gopher/gopher.den`: an older den, the only one with archived bundles (`scout/gopher/archive/bundles/`)
- `refactor/`: scratch space for rebuild experiments (`convert_bundle.R`, its `json/` output). Kept out of this repo because it holds real data

## What a den holds (summary; details in DATA_MODEL.md)

- **Objects** (`object`): anything tracked (study, site, sample, readset, assembly, genome, set), with `object_type` + `object_subtype`.
- **Edges** (`edge`): directed, read as **"child IS edge_type OF parent"** ("MAG is binned_from assembly"). Allowed combinations are in `edge_spec` (parent_type, child_type, edge_type).
- **Workflows** (`workflow`): the processes that produced things. Results always name one; edges and files may.
- **Results** (`object_result`, `edge_result`): append-only key/value measurements. Never updated in place; re-analysis adds new rows under a new workflow. No units in key names.
- **Files** (`object_file`, `workflow_file`): paths with a role and optional checksum; heavy data stays on disk, often on remote systems.
- **People** (`people`), **external ids** (`external_db`, `external_id`), **amplicon tables** (`primer_set`, `asv`, `amplicon_asv`, `asv_taxonomy`, `asv_cluster`; carried over unchanged).
- **Spec tables** (`object_type`, `object_subtype`, `edge_spec`, `object_result_spec`, `edge_result_spec`, `object_file_type_spec`, `workflow_file_type_spec`): the den's vocabulary. **Same table structure in every den; the vocabulary differs per den.**

## The rebuild in brief (details and decisions in DESIGN.md)

- **A den is the folder; its database is always `den.sqlite`** at the top of it. Functions take `den`, the den folder (default `"."`), and walk up to the folder holding `den.yaml`, so database backups in `archive/` are never mistaken for the current one.
- **The database is self-contained.** Structure, vocabulary and rules (as triggers) all live in `den.sqlite`, so any language or tool can read a den, and is held to its rules, without R.
- **Each rule is defined once, in the den,** as a trigger, key or constraint, with a message that starts with a stable code and names the values. Validation is a **trial insert**: R inserts the stash row by row in one transaction, collects every failing row's message, then rolls back. No R copy of the rules, no staging tables.
- **Stashes are JSON,** written by agents and scripts, not edited by hand. Mistakes found after ingest are corrected in the den (mostly in GopherScout). No Excel code.
- **Ingest:** read stash → structure check (R) → trial insert, rolled back (+ path/checksum checks) → report; stop on errors → backup → the same insert, committed → archive the stash folder.
- **Stashes only insert data** (no spec changes, no corrections in v1). Unknown types, keys or roles fail validation; spec changes are edits to the den itself.
- **Every ingest is an insertion event**: an `insertion_event` row (from the stash's envelope), linked files (stash, agent session log, scripts) and an `event_id` on every inserted data row (people, being reference information, have none). Stashes stay on disk in the den folder, not inside the `.den`.
- **R is the outer code** (reading files, the structure check, the trial insert, backups, path/checksum checks, reports). Python is deferred.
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
- **Every `.md` file describes the present and the future, not the past.** Keep them current with the code: when something is implemented, update the docs that describe it, and delete plans, roadmap items and open questions that are now done or settled. No strikethrough, no "done" notes, no "was considered" asides. Git history is the record of what was done.
- ROADMAP.md lists only open work. When an item is finished, or turns out to already exist, delete it entirely.
- **NEWS.md** has a short entry for each version, written when the version is bumped: a few user-facing bullets on what it adds or changes. pkgdown shows it as the Changelog.
- When a design question gets decided, record it in DESIGN.md (**Decided**, with the date) rather than leaving it only in a conversation. Record the decision and the reason for it, not the alternatives that were turned down.
- Default to putting rules in the den, not in R.
- **The user must understand every function.** By default Claude writes the signature, roxygen header and tests, and the user writes the body. When the user asks Claude to write a body, deliver **one `.R` file at a time** (the main function with its own helpers), so the user can go through it line by line before the next file. Comment the reasoning inline. Don't write function bodies unless asked. The SQL in `inst/sql/` (schema, rules, templates, migrations) is the exception: Claude drafts it. Details in BUILD.md.
- BUILD.md, like ROADMAP.md, lists only open work: delete a row once its function is written and tested.
- Den skills live in `inst/skills/` (a visible folder, so `R CMD check` doesn't flag it). `initialize_den()` and `install_den_skills()` copy them into a den's `.claude/commands/`, so each den has the skills of the gopherDen version that installed them. They aren't skills for developing this package and aren't linked into this repo's `.claude/`. To try them while developing, launch `claude` in a development den (outside the repo) whose `.claude/commands/` holds symlinks to `inst/skills/*.md`, so edits here take effect there at once.

## Coding conventions (carried from gopheR)

- Native pipe `|>`; explicit namespacing (`dplyr::`, `DBI::`, ...); `.data$column` inside dplyr verbs.
- Prefer joins or `purrr::map_*()` over loops.
- Pass an explicit den/connection handle; avoid hidden global state.
- Internal functions get no name prefix (no leading dot); they're marked `@keywords internal` in roxygen instead of `@export`, so they still get a help page (`?name` after `load_all()`) that's left out of the index. Trivial helpers (a constant, a one-line wrapper, a row builder) use `@noRd` instead: their roxygen comment stays in the code, but they get no help page. Amplicon helpers ported from gopheR drop their dots (`.read_fasta` → `read_fasta`).
- One file per main function, named after it (`R/create_den.R`). Small helpers used only by that function stay in its file.
- Every function gets an `@family` tag naming its group as a phrase (`sql functions`, `den setup functions`, ...). It links related help pages ("Other sql functions:") and gives pkgdown its reference sections (`has_concept("den setup functions")` in `_pkgdown.yml`).
- SQL lives in `inst/sql/`; test fixtures (known-good and known-bad stashes with expected reports) in `tests/testthat/fixtures/`.
