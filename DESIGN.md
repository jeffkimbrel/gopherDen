# gopherDen — Design

The design for gopherDen, the rebuild of gopheR's data input and validation. It started as a refactor note in gopheR (December 2026), asking: after about a year of use, and with wider adoption by people with different expertise likely, what would we build if we scrapped data input and validation and started again? Decisions are marked **Decided** with a date; everything else is still open for discussion.

gopheR (v0.9, frozen) lives at [jeffkimbrel/gopheR](https://github.com/jeffkimbrel/gopheR); file references to `R/...`, `inst/...` and `tests/...` below are to that repo unless noted.

**In scope:** how data gets into a den, and how it's validated (stashes, formerly bundles; ingestion, validation, the APIs around them, how agents and other languages use them).
**Locked:** the gopheR data model (objects, edges, results, workflows, files, people, spec tables, dens). This note keeps those concepts as they are.
**Lesser scope:** GopherScout, where it shares the same rules or would benefit from them.
**Amplicon: carried over, not redesigned.** The amplicon tables (`primer_set`, `asv`, `amplicon_asv`, `asv_taxonomy`, `asv_cluster`) are effectively fixed in the schema and in GopherScout, so they go into `gopherDen`'s `schema.sql` unchanged and migrated dens keep their data. Only the leftover `asv_batch` object type and its `edge_spec` row are dropped. The ingest functions (`read_amplicon()`, `read_taxonomy()`, `read_clustering()`, `trim_clustering()`, `restore_clustering()`) are ported more or less as is: apart from DBI/SQL they only use `gopher_con()`, `gopher_db_path()`, `backup_db()` and `find_den_root()`, which `gopherDen` replaces. They keep running after the amplicon/readset objects and workflow are created through a normal stash. Bringing the ASV tables under triggers and check views, or giving them their own stash type, is deferred.

**Decided (2026-12-03):** this is a rebuild, not a conversion. It happens in a **new repo and R package, `gopherDen`**: everything about building and validating a den. gopheR is frozen, not converted.

---

## 1. What stays

These ideas have held up and carry over unchanged:

- **Schema with fixed structure and per-project values in spec tables.** Domain-agnostic, and it works.
- **The den** as a git repo holding the database and `den.yaml`.
- **Append-only results** with a workflow attached to each.
- **"Child IS edge_type OF parent"** edge direction.
- **Staged, propose-then-confirm agents** (`/fill-bundle`, `/gather`, `/fetch`, `/query-den`).
- **Backup before every write, ingest inside one transaction.**

---

## 2. Where the baggage is

Findings from gopheR's code as of v0.9.0. File references are to the gopheR repo unless noted.

**Excel runs through ingestion end to end.**
Every sheet handler takes the openxlsx workbook directly: `ingest_objects_with_con(wb, con, ...)`, `ingest_edges_with_con(wb, ...)` and so on (`R/read_bundle.R`). Parsing, validation and insertion are interleaved per sheet. Bundle I/O (`read_bundle.R` 2,369 lines, `write_bundle.R` 762, `workbook.R` 434) is about 3,500 of the package's ~4,850 lines of R, and a large share of that is Excel layout, styling and dropdowns.

**Excel guesses at types.**
Sheets are read with `openxlsx::read.xlsx()` without forcing text, so an id like `001` can arrive as `1` and dates as Excel serial numbers.

**The rules live only in R.**
The database has no triggers. Foreign keys are enforced only on connections that turn them on (`gopher_con()` does, `R/db.R:173`; GopherScout does too, `gopherscout/src-tauri/src/db.rs:15`). The spec rules themselves (edge type allowed for these parent/child types, result key allowed for this object type, file role allowed, subtype active) exist only in `validate_*_with_con()` functions. Any write that doesn't go through `read_bundle()` skips them:
- corrections done with direct SQL and recorded with `archive_change()`
- an agent running `sqlite3`
- GopherScout's inline edits (narrow today: labels, descriptions, `created_by`, people, all FK-checked; but *Write mode* on the roadmap would widen this)

**The schema exists only inside a binary file.**
The DDL lives in `inst/extdata/starter_db.den`; there's no `.sql` text in the repo. `PRAGMA user_version` is 0, so there's no schema version. Migrations are one-off scripts (`inst/extdata/migrate_amplicon.R`), and GopherScout's `validate_gopher_schema` can only check table names.

**Errors are plain text printed with cli.**
Preflight collects strings (`errors <- c(errors, sprintf(...))`) and sheet validators abort or print. Nothing returns a structured report that an agent, Python or GopherScout could read reliably.

**Corrections have no validated path.**
Relabelling, retiring a bad object or superseding a wrong result means hand-written SQL. That's exactly the kind of change that most needs validation and provenance.

**Interactive prompts during ingest.**
Unknown result keys and file roles trigger an interactive add-to-spec prompt (`R/read_bundle.R` ~1011, ~1728, ~1948), which can't work for agents or scripts. (Already decided: remove. See ROADMAP *No spec changes during ingest*.)

**Global connection state.**
`use_db()` / `use_den()` set a package-wide database. That's convenient in RStudio, but it gets in the way of wrappers, tests and working with two dens at once.

**Agent instructions compensate for the tooling.**
`fill-bundle.md` is ~730 lines. A good part is about getting R and openxlsx right: template header verification, `NA_character_` vs `""`, `type:subtype` encoding in one column, reading the `spec` sheet back to learn valid values. A cleaner interface would let much of that go.

---

## 3. Principle: the contract is data, not code

**The `.den` is self-contained.** The database carries its own structure and rules: tables, spec tables, constraints, triggers and the validation checks themselves. Anyone can work with a den in any language and get the rules from the file, without relying on R (or any package) to know what's allowed. Everything below follows from that; where a choice comes up, the default is "put it in the den".

**Same rules, different vocabulary.** Every den has the same table structure (that's the locked part of the data model) and, at a given schema version, the same triggers and check views. What differs between dens is the contents of the spec tables: which object types, edge types, result keys and file roles exist. The rules are written generically ("an edge must match a row in `edge_spec`"), so the spec rows make them specific: the same trigger allows `genome binned_from assembly` in one den and something entirely different in a proteomics den. A den therefore describes itself completely:

- **Structure:** the same tables everywhere, with `PRAGMA user_version` saying which version of that structure the den is on
- **Vocabulary:** the spec tables, different per den
- **Rules:** generic triggers and check views, made specific by the vocabulary

This is also how GopherScout already shows two dens differently: it reads the spec tables rather than having anything built in. The package's `.sql` files are only the recipe that creates these objects in a den; once applied, the den needs neither the `.sql` files nor R to be understood, checked or constrained. They're needed again only to upgrade a den to a newer schema version.

`den.yaml` sits outside the `.den` and holds preferences (GopherScout display settings, agent context), not rules, so it doesn't break the principle. If the `.den` alone should ever carry everything, those could move into a settings table.

The core change is to define what a den accepts as **language-neutral artifacts**. Each implementation (R, Python, GopherScout, agents) then follows the same contract instead of re-implementing rules from R source.

Three artifacts:

### 3.1 `schema.sql` + migrations

- The full DDL as text in the repo, the single source for new dens (the starter den is then built from it, not the other way round).
- `PRAGMA user_version` set to a schema version.
- Numbered migration files (`migrations/0004_import_table.sql`), applied in order by any implementation.
- GopherScout checks `user_version` and refuses, or opens read-only, when it doesn't recognize a version.

**Decided (2026-12-11): the starting vocabulary is kept apart from the schema, as named starters.** `schema.sql` holds structure only and creates the spec tables empty. A **starter** is a separate file, `inst/sql/starters/<name>.sql`, holding only `INSERT`s into the spec tables, run once right after `schema.sql` when a den is created. A starter shows what's possible and gives a project a useful vocabulary to begin with; each den then edits its own vocabulary as the project needs. There can be several starters for different kinds of project; the first, `microbial`, is gopheR's starter vocabulary minus `asv_batch` and with the reversed `edge_spec` rows corrected. A den can also start with no vocabulary, or with a copy of another den's (`spec_from`). Starters aren't versioned with the schema: a den keeps whatever vocabulary it started with, and later changes to a starter file don't touch existing dens.

### 3.2 Stash format (JSON)

**Decided (2026-12-03).** The full specification is [`inst/stash/FORMAT.md`](inst/stash/FORMAT.md), with a complete example in `inst/stash/example.stash.json`; this section is the shape and the reasoning. Where they differ, FORMAT.md wins.

A **stash** is one JSON file holding everything to insert in one go: the replacement for one or more Excel bundles. (**Named 2026-12-03**: the spiritual successor to the bundle; data prepared outside the den before it's taken in. A distinct name keeps legacy Excel bundles and new stashes unambiguous in migrated dens' archives and in agent prompts.) gopheR's `/fill-bundle` worked in stages (one bundle per object type), but there's no need to keep that: an agent may still *work* in stages, adding to the same file, but the result is one stash, one validation report and one **insertion event** (3.4).

**Stashes only insert data.** No spec changes (those are edits to the den itself) and, in version 1, no corrections to existing rows.

**Tables mirror the Excel sheets, which already mirrored the database tables**, minus database-generated columns (`edge_id`, `result_id`, `created_at`). Each table is an array of records. Two deliberate differences from the Excel bundle:
- `object_type` and `object_subtype` are separate fields (Excel combined them as `type:subtype` so one dropdown worked; nothing to split here).
- `edge_result` keeps Excel's natural key (`parent_id`, `child_id`, `edge_type`), since the edge has no `edge_id` until it's inserted.

Missing optional fields are left out or `null`; there's no empty-string vs. `NA` distinction to get wrong.

```json
{
  "gopher_stash": 1,
  "created_by": "kimbrel1",
  "built_at": "2026-12-03T15:20:00Z",
  "source": "burrow",
  "notes": "ARW sites, samples, readsets, assemblies and MAGs",
  "files": [
    { "role": "session_log", "path": "archive/agent/2026-12-03_1520/session_log.md" },
    { "role": "script",      "path": "archive/agent/2026-12-03_1520/build_stash.R" }
  ],

  "spec": {
    "den_name": "ARW metagenomics",
    "schema_version": 1,
    "taken_at": "2026-12-03T15:19:00Z",
    "object_type":             [ { "object_type": "site", "subtypes": ["raceway"] } ],
    "edge_spec":               [ { "parent_type": "assembly", "child_type": "genome", "edge_type": "binned_from" } ],
    "object_result_spec":      [ { "object_type": "genome", "key": "completeness", "value_type": "real", "unit": "%" } ],
    "edge_result_spec":        [ { "edge_type": "mapped_to", "key": "mean_coverage", "value_type": "real", "unit": null } ],
    "object_file_type_spec":   [ { "object_type": "readset", "file_role": "fastq_interleaved" } ],
    "workflow_file_type_spec": [ { "file_role": "checkm_output" } ],
    "external_db":             [ { "db_name": "NCBI" } ]
  },

  "existing": {
    "people":   [ { "person_id": "kimbrel1", "full_name": "..." } ],
    "workflow": [ { "workflow_id": "illumina_arw_2015-10", "description": "..." } ],
    "object":   [ { "object_id": "ARW1", "object_type": "site", "object_subtype": "raceway" } ]
  },

  "people":        [],
  "workflow":      [ { "workflow_id": "metaspades_ARW1_2020-02", "description": "MetaWRAP assembly (metaSPAdes v3.13.0) of ARW1 co-assembly", "workflow_date": "2020-02-28" } ],
  "object":        [ { "object_id": "ARW1", "object_type": "site", "object_subtype": "raceway", "label": "ARW raceway pond 1" } ],
  "edge":          [ { "child_id": "mARW1_001", "edge_type": "binned_from", "parent_id": "ARW1_coassembly", "workflow_id": "metawrap_ARW1" } ],
  "object_result": [ { "object_id": "mARW1_001", "workflow_id": "checkm2_ARW1", "key": "completeness", "value": "94.2" } ],
  "edge_result":   [],
  "object_file":   [ { "object_id": "ARW1_20151027_reads", "file_role": "fastq_interleaved", "file_path": "/data/ARW/ARW1_20151027.fastq.gz", "workflow_id": "illumina_arw_2015-10" } ],
  "workflow_file": [],
  "external_id":   []
}
```

The parts:

- **Envelope** (top-level fields): format version, who built it (`created_by`), when (`built_at`), what built it (`source`), notes, and `files`: paths to the things that explain how the stash came about (agent session log, decision notes, scripts). It becomes the insertion event's row (3.4). `created_by` is also the default for rows that don't set their own (the replacement for gopheR's `default_user`); rows may still name a different person, since not everything in one event is always one person's.
- **`spec`**: a snapshot of the den's vocabulary when the stash was started, *with* its structure (which keys go with which object types, which edge types go between which types), unlike the flat lists on gopheR's hidden spec sheet. Always included. Used by the Excel converter for dropdowns without needing the den, by agents and reviewers to see allowed values, and by ingest to warn if the den's spec has changed since. **Never enforced:** validation always uses the den's own spec tables and triggers.
- **`existing`**: read-only context about records already in the den. **`people` is always filled**, so that an agent writing "jeff" can see that the den only has "jeffk" and ask, instead of creating a near-duplicate person. Existing workflows and objects are included only on request (they can be thousands of rows). Ingest never inserts from `existing`; it may check that those records are still there.
- **Tables** (`people`, `workflow`, `object`, `edge`, `object_result`, `edge_result`, `object_file`, `workflow_file`, `external_id`): rows to insert, always new. Insertion order is fixed by gopherDen (people → the insertion event → workflows → objects → edges → results → files → external ids), not by the file.

**How a stash is made:** an R function (e.g. `new_stash(den, existing = FALSE)`) writes a starter file with the envelope, `spec` and `existing$people` filled and every table empty. The agent (or a script) fills the tables and runs `validate_stash()`; the user reviews (optionally as an Excel workbook, converted back to JSON if edited); then `ingest_stash()`.

**Other notes:**
- A JSON Schema can be generated on demand from the den's spec tables, so agents and editors can check a stash's structure before validating it.
- Excel remains a **view**: render a stash as a workbook for review, and read an edited workbook back into a stash. It's never the format the system is built around.
- No prefilled rows: a starter file's tables are empty. (gopheR's `write_bundle()` prefilled ten suggested workflow ids, which nearly every archived bundle carried as unused rows.)
- Corrections to existing rows (update, retire, supersede a result) are deferred; if added later, they'd be a new `kind` of stash, still recorded as an insertion event.

**Tested against real data (2026-12-03).** All 12 archived bundles from a gopheR den were converted to stashes, with the spec snapshot and people taken from the newest gopheR den (`gopher_demo_den`). Every bundle mapped onto the format without structural problems (largest: 3,449 results, 575 KB). What the test changed or surfaced:

- **`created_by` is required in the envelope.** Results-only bundles have no `created_by` column anywhere, so it can't be inferred from rows; `new_stash()` fills it.
- **The spec snapshot must identify the den properly.** Both test dens' files are named `gopher.den`, so a file name says nothing. Record the den's project name (from `den.yaml`) and schema version (`user_version`).
- **Real dens are on different schema versions with nothing recording which.** The older den has no `external_db`/`external_id` tables (added in gopheR v0.9.0). Confirms the need for `user_version` and migrations that cope with missing optional tables.
- **Real dens still have the `asv_batch` object type** (the demo den, with six subtypes), so the gopheR → gopherDen migration must remove it from existing dens, not just leave it out of `schema.sql`.
- **Float noise is already in the dens:** 96 results like `0.152000000000001` and `22.0555555555556` (unit conversions and averages computed upstream). A stash stores values as given, so it neither causes nor fixes this. Candidates: the agent rounds computed values to sensible precision before writing a stash, and validation warns on implausibly many decimal places.
- **No subtype is stored as `NULL`** and is currently allowed for every type, even types that define subtypes (the composite foreign key is skipped when the subtype is `NULL`). Whether some types should require a subtype is a validation-rule question for phase 2.

The throwaway converter and its output live outside the repo (`Dropbox/working/gopheR/refactor/`), since the bundles contain real paths and usernames.

### 3.3 Validation report (JSON)

Every validator returns the same structure, with all problems collected in one pass:

```json
{
  "ok": false,
  "stash": "pond_mags.stash.json",
  "schema_version": 4,
  "problems": [
    { "code": "edge_type_not_allowed", "severity": "error", "table": "edge", "row": 12,
      "column": "edge_type", "value": "binned_from",
      "message": "binned_from is not allowed from genome to readset (edge_spec)" },
    { "code": "missing_checksum", "severity": "warning", "table": "object_file", "row": 3,
      "column": "checksum", "value": null, "message": "No checksum for /data/ARW1/bins/bin.3.fa" }
  ],
  "summary": { "object": 12, "edge": 12, "object_result": 48 }
}
```

- `code` values are stable and documented, so agents can act on them (e.g. `result_key_not_in_spec` → tell the user which spec entries to add to the den).
- The R API prints this nicely with cli; Python and agents read the JSON; GopherScout can render it.
- GopherScout's Integrity tab could use the same codes for checks on an existing den.

---

### 3.4 Insertion events

**Decided (2026-12-03).** Every ingest is recorded as an **insertion event**, and every row it inserts points back to it. This is the "import provenance" idea from the old roadmap: when something looks wrong, you can find which ingest added it and read how that stash was put together. (Table and column names are placeholders; they may get gopher-themed names later.)

- **`insertion_event`**: one row per ingest. `event_id` (auto-incrementing integer), `inserted_at` (set by the database), `created_by` (FK to `people`: who ran the ingest), `source`, `notes`, `stash_format`, `built_at`, `spec_taken_at`. Row counts per table aren't stored; the `gopher_event_summary` view counts them live from the `event_id` columns.
- **`insertion_event_file`**: the files that explain an event, one row each: `event_id`, `role` (`stash`, `session_log`, `decisions`, `script`, ...), `path`. A separate table because one agent session produces many files of different kinds (a real gopheR session folder has scripts, summaries, logs and bug reports), and because one session can produce several events. Same pattern as `object_file`.
- **`event_id` column on every data table a stash writes to:** `workflow`, `object`, `edge`, `object_result`, `edge_result`, `object_file`, `workflow_file`, `external_id`. One integer column each; it answers "which event added this result?" and "show me everything from event 12" for all of them. Not `people` (decided 2026-12-14): a person is reference information, not data, and can exist with no events at all, such as a PI with no data of their own.
- **The stash itself is not stored in the den.** It stays on disk in the den folder: ingest copies the stash JSON into the den's `archive/stashes/` (as gopheR did with bundles) and records it as the event's `stash` file. Paths are stored **relative to the den root**, so they stay valid when the den folder is moved or cloned. The agent's session files already live under `archive/agent/`. These files travel with the den *folder* (git), not with the `.den` file alone.
- **Legacy event.** Migrating a gopheR den creates one initial event ("migrated from gopheR v0.9") and stamps every existing row with it, so no `event_id` is ever empty. Archived gopheR bundles and agent session folders can be linked to it as files.
- Rows keep their own `created_by` where the table has one (`object`, `workflow`): who made the object, which defaults to the envelope's `created_by` but can differ from who ran the ingest.
- **Demo data as event 0** (proposed 2026-12-03). A new den can start with an invented demo dataset so people can explore it in GopherScout and try queries right away, then remove it for a clean slate:
  - The demo dataset is a stash (or a few) shipped in the package; `initialize_den(..., demo = TRUE)` ingests it through the normal ingest path, so it always obeys the rules and exercises validation end to end.
  - `insertion_event` gets a `kind` column (`stash`, `demo`, `legacy`, `amplicon`, `manual`) so special events are told apart by meaning, not by number; the demo event is `event_id` 0 by convention.
  - `remove_demo_data(den)` deletes every row from the demo event in foreign-key order (results, files, edges, then objects and workflows). Demo people have no event and stay; they're named to be obviously invented ("Priscilla Example", `priscilla@example.com`) and can be deleted by hand. It refuses, listing the rows involved, if real data has since been attached to demo records (e.g. a real sample linked to the demo study).
  - The spec entries the demo uses stay after removal: they're a reasonable starting vocabulary, and pruning the spec is a separate decision.
  - The same dataset serves as gopherDen's test data and as a ready-made den for GopherScout screenshots and docs.

**Decided (2026-12-14): schema details of insertion events.**
- **Kinds:** `stash`, `demo`, `legacy`, plus `amplicon` (rows the amplicon functions add outside a stash, such as `read_amplicon()`'s `workflow_file` rows) and `manual` (rows added by hand with SQL). Every row needs an event, so a hand insert first adds a `manual` event; `archive_change()` can do this. A CHECK constraint keeps the list closed.
- **`people` has no `event_id`.** People are reference information: when a person was added doesn't matter, and someone like a PI may have no data at all. Within an ingest, the stash's new people are inserted first, then the event row (whose `created_by` may be one of them), then everything else. So `created_by` is an ordinary foreign key, with no deferral.
- **No stored row counts.** They can always be counted and could go stale; the `gopher_event_summary` view counts them live, for any tool to read.
- **`AUTOINCREMENT` on `event_id`**, so a deleted event's number is never reused and old references to it never point at a newer ingest.

### 3.5 Notes on objects

**Decided (2026-12-13): free-text notes go in `object.description`; there is no notes table and no `note` result key.** (2026-12-14: edges get a `description` column for the same purpose.) `label` is the short display name; `description` is optional free text of any length, the counterpart of `workflow.description`: what the object is, plus observations and caveats ("superseded by POND_RS1b, which had more reads"; "low read quality"). It is edited in place (in GopherScout, or by direct SQL), so a den keeps only the current text; the den's git history is the record of earlier versions. A separate append-only notes table, with author and time per note, was considered and judged more than needed. gopheR dens stored a few notes as `object_result` rows with key `note`, attached to unrelated workflows; the migration (phase 6) moves them into `description`.

## 4. Where validation lives: three layers

### Layer 1 — the database protects itself (SQLite constraints and triggers)

Push every rule that can be expressed in SQL into the schema. Every writer then gets it, whatever language it's in: R, Python, GopherScout, an agent with `sqlite3`, or a hand-written fix.

Examples:

```sql
-- Edge type must be allowed for the parent/child object types
CREATE TRIGGER edge_matches_spec BEFORE INSERT ON edge
WHEN NOT EXISTS (
  SELECT 1
  FROM object p, object c, edge_spec s
  WHERE p.object_id = NEW.parent_id
    AND c.object_id = NEW.child_id
    AND s.parent_type = p.object_type
    AND s.child_type  = c.object_type
    AND s.edge_type   = NEW.edge_type
)
BEGIN
  SELECT RAISE(ABORT, 'edge_type_not_allowed');
END;

-- Result key must be in object_result_spec for the object's type
CREATE TRIGGER object_result_key_in_spec BEFORE INSERT ON object_result
WHEN NOT EXISTS (
  SELECT 1
  FROM object o JOIN object_result_spec s
    ON s.object_type = o.object_type AND s.key = NEW.key
  WHERE o.object_id = NEW.object_id
)
BEGIN
  SELECT RAISE(ABORT, 'result_key_not_in_spec');
END;

-- Results are append-only
CREATE TRIGGER object_result_append_only BEFORE UPDATE ON object_result
BEGIN
  SELECT RAISE(ABORT, 'results_are_append_only');
END;
```

Also candidates: file role allowed for the object type, edge-result key allowed for the edge type, unit matches spec (*Unit enforcement* on the roadmap), active subtypes only, and the `*` wildcard type (*Wildcard object type*) as part of the spec lookups.

Limits: triggers stop at the first failure, give terse messages, and need matching `BEFORE UPDATE` versions. Foreign keys still depend on each connection turning them on, although triggers don't. So this layer is the **backstop** that guarantees integrity, not the user-facing validator.

### Layer 2 — the validator (full report before writing)

Checks a whole stash against the den and returns the report in 3.3: every problem, with row and column, before anything is written. It covers everything Layer 1 does (so users see all errors at once, not the first trigger failure) plus checks that need the whole stash: duplicate ids within it, references to objects created in the same stash, ordering.

**Written in SQL too, as validation queries over staging tables.** The stash is loaded into temporary staging tables (`stage_object`, `stage_edge`, ...), and a set of `SELECT` queries returns every violation with its row number. In-bundle references check `object` plus `stage_object`. Example (tested on a copy of the starter den):

```sql
SELECT e.row, 'edge_type_not_allowed' AS code, 'edge_type' AS col,
       c.object_type || ' ' || e.edge_type || ' ' || p.object_type AS value
FROM stage_edge e
JOIN object p ON p.object_id = e.parent_id
JOIN object c ON c.object_id = e.child_id
WHERE NOT EXISTS (SELECT 1 FROM edge_spec s
                  WHERE s.parent_type = p.object_type AND s.child_type = c.object_type
                    AND s.edge_type = e.edge_type);
```

This is the same logic as today's dplyr version in `validate_edges_with_con()` (`left_join` objects for parent and child types, `anti_join` edge_spec), run inside the database instead of in R.

So **each spec rule is written twice in SQL**: once as a trigger (Layer 1, the guard that's always on) and once as a validation query (Layer 2, the report people see). Both live **inside the den**, not in the R package:

- **Triggers** are stored in the den by definition.
- **Validation queries are stored as views** (e.g. `gopher_check_edge_spec`) over **staging tables that also live in the den** (`gopher_stage_object`, `gopher_stage_edge`, ...). The staging tables are ordinary tables, empty except during an ingest. They can't be `TEMP` tables: a view stored in the den that refers to a temp table is saved, but fails with `no such table: main.<name>` on every later connection (tested).
- Ingest from any language is then: `BEGIN` → insert the stash into the staging tables → `SELECT` from the check views → `ROLLBACK` if there are errors, otherwise copy staging rows into the real tables and clear the staging tables → `COMMIT`. Rolling back also empties the staging tables (tested).
- The package keeps the `.sql` source files (`schema.sql`, migrations) that create these objects; the den holds the live copies.
- The same idea covers checks on **existing** data: views such as `gopher_check_existing_edges` over the real tables. Anyone can `SELECT` from them, and GopherScout's Integrity tab could read them instead of reimplementing the checks in JavaScript.
- GopherScout and other browsers should hide `gopher_stage_*` tables and `gopher_check_*` views from normal table lists. In normal use the validation queries catch everything first and the triggers rarely fire; the triggers exist for writes that skip validation (direct SQL fixes, agents, a future GopherScout write mode).

Costs to manage:
- The trigger and query for a rule can drift apart. Shared test fixtures (known-bad rows run through both, expecting the same verdict) keep them in sync; later, both could be generated from one rule definition.
- Triggers live inside each `.den`, so changing a rule needs a migration that drops and recreates the trigger.
- Triggers fire before foreign-key checks. Write them to check types only when both objects exist and leave missing objects to the foreign key, otherwise a missing object is reported as the wrong problem (seen in testing).

### Layer 3 — environment checks (optional, local)

Things SQLite can't know: does the file exist, does the checksum match, is the path reachable. These produce warnings, run only where the files are, and never block ingestion of metadata (matching *consolidate_files* and `/gather`'s tiers).

Two different things to keep apart:
- **A checksum value is data.** It goes in the stash's `object_file` rows and into the den. Compute it when the stash is *built*, where the files are (often an HPC node the ingesting machine can't reach).
- **"Path not found" or "checksum mismatch" is a check result.** It goes in the report as a warning, never into the stash or the den.

### The ingest pipeline end to end

| Step | Done by |
|---|---|
| Read the stash (JSON, or Excel through the adapter) into one data frame per table | Outer code (R: `jsonlite::fromJSON()` / `read.xlsx()`) |
| Write them to temporary staging tables | Outer code (`DBI::dbWriteTable(..., temporary = TRUE)`) |
| Spec and reference checks | SQL validation queries (Layer 2) |
| Path and checksum checks, where reachable | Outer code (Layer 3) |
| Combine into one report; stop on errors | Outer code |
| Back up the `.den` | Outer code |
| Insert in one transaction: `INSERT INTO object SELECT ... FROM stage_object`, etc. | SQL; triggers fire here as the guard |
| Record the import, print the summary | Outer code + SQL |

Once data is in staging tables, nothing downstream knows whether it came from JSON or Excel, which is what keeps the Excel adapter small.

SQLite can also parse JSON itself (`json_each` / `json_extract`, available in the SQLite bundled with RSQLite), so the loading step could later move into the den too, leaving only file reading, path checks and backups outside it. Start with jsonlite: it's easier to read and debug.

---

## 5. Which language runs Layer 2 and ingest

| Option | How R users get it | How Python users get it | GopherScout | Cost to maintain |
|---|---|---|---|---|
| **A. R core + CLI** | The R package, as now | A thin Python package that calls a `gopher` CLI backed by `Rscript`; needs R installed | Keeps its own minimal checks, relies on Layer 1 | Lowest: one main language, mostly reuses existing knowledge |
| **B. Rust core** shared with GopherScout | R package wraps it via extendr | Python package wraps it via PyO3/maturin; no R needed | Uses the same crate directly; *Write mode* gets full validation for free | Highest: core logic moves to Rust (already used for GopherScout); R package build becomes more complex (r-universe can build binaries) |
| **C. Python core** | R wraps it via reticulate | Native | Separate | Turns the dependency upside down for the main R users; not recommended |

Considerations:

- **Who are the new users?** If they mostly use R or work through an agent, A is enough. If many want Python without R installed, B is the only option that delivers that.
- **Maintainer load.** A Python front end to an R back end (A) is a second layer to maintain; B is a bigger rewrite but leaves one implementation everywhere.
- **The contract makes this reversible.** With schema, stash and report defined as data (section 3) and Layer 1 in the database, starting with A and moving to B later doesn't break dens, stashes or agents.

**Decided (2026-12-03):** R stays the implementation of the outer code: `initialize_den()`, reading stashes, staging, backups, ingest. Adding data to a den requires an R session, and that's accepted; reading a den needs no R (it's SQLite). Python implementations are deferred until there's real demand. If that comes, the first candidate is a small native Python version of the outer code (most likely for building bundles on HPC), running the same `.sql` files and test fixtures. Not a Python front end that calls R, which would need both installed and add a layer to maintain.

**Original recommendation:** build the contract and Layer 1 first, implemented in R (option A). That gets most of the benefit immediately, since every tool that writes to the den becomes safe, and none of it is thrown away if B comes later. Revisit B once there's real demand from people without R, or when GopherScout write mode is next.

---

## 6. Interfaces

### R API

Explicit den handle, no hidden global state (a default-den convenience can still exist for interactive use):

```r
den <- den_open("~/projects/my_project")

new_stash(den, "pond_mags.stash.json", existing = FALSE)     # starter file: envelope, spec, existing people
report <- validate_stash(den, "pond_mags.stash.json")        # returns the report; prints nicely
ingest_stash(den, "pond_mags.stash.json")                    # validates, backs up, writes in one transaction, records the event

render_review_workbook("pond_mags.stash.json", "review.xlsx")    # Excel as a view
stash_from_workbook("review.xlsx", "pond_mags.stash.json")   # edited review copy back to JSON

json_schema(den, "stash.schema.json")                        # generated from spec tables
```

### CLI

One command any language or agent can call, with JSON output:

```
gopher validate pond_mags.stash.json --den ~/projects/my_project --json
gopher ingest   pond_mags.stash.json --den ~/projects/my_project
gopher schema   --den ~/projects/my_project > stash.schema.json
gopher migrate  --den ~/projects/my_project
```

### Python

Mirrors the R API. Under option A it calls the CLI; under option B it calls the Rust core. Read-only queries can use `sqlite3` directly either way.

```python
import gopher
den = gopher.open("~/projects/my_project")
report = den.validate("pond_mags.stash.json")
den.ingest("pond_mags.stash.json")
```

### Agents

- Agents write a JSON stash, run `gopher validate ... --json`, read the problem codes, fix, repeat, then ask the user to approve before `gopher ingest`.
- Optionally an MCP server exposing `validate`, `ingest`, `schema`, and read-only `query` as tools, so agents don't have to be taught the API in a long prompt.
- `/fill-bundle` shrinks to the part that's actually about judgment: interpreting a folder of tool outputs, proposing objects/edges/results, and explaining its decisions.

### GopherScout

- Checks `user_version` on open.
- Renders validation reports (and could validate a stash dropped onto the window).
- Integrity tab shares problem codes with the validator.
- Under option B, write mode uses the shared core.

---

## 7. Other improvements a rebuild enables

- **Insertion events from day one** (3.4). Every ingest is recorded, every row points to its event, and each event links to its stash and the agent's session files.
- **Shared test fixtures.** A folder of example stashes, each with its expected report. Every implementation (R, CLI, Python, a future Rust core) must produce the same reports. This is what keeps multiple front ends honest.
- **Migrations as a normal operation** (`gopher migrate`), with a backup first.
- **Diffable history.** The post-ingestion SQL dump (roadmap) fits naturally once there's a stash log to go with it.

---

## 8. A bigger idea, probably too big

Make **text files in git the den's source of truth**: the stash log, or per-table JSON/TSV, with the SQLite file rebuilt from them.

- For: real diffs, reviewable pull requests for data changes, a path to merging dens and to a central lab database.
- Against: a very different mental model for users, rebuilds get slow for large dens, and GopherScout would need to build the database or open a cache.
- Middle ground: keep SQLite as the source of truth, and commit the stash log plus a SQL dump next to it. That gets most of the reviewability at a fraction of the cost.

---

## 9. Plan: a new `gopherDen` package

Converting gopheR in place would mean a long period with two ingest paths and functions bent to serve both. Very little of `read_bundle.R` / `write_bundle.R` / `workbook.R` maps onto the new design anyway. So `gopherDen` starts from an empty repo, with this document as the guide; old gopheR code is consulted, not reused (except small utilities that review well, e.g. finding a den's root, backups).

**gopheR:** tag the current state (`v0.9.x`) and freeze it, bug fixes only. Existing dens keep working with it until they're migrated.

**Phases for `gopherDen`** (BUILD.md breaks these into functions, in build order):

1. **Contract.** `schema.sql` written from the current starter den (minus amplicon leftovers like `asv_batch`, plus `insertion_event`, `insertion_event_file` and the `event_id` columns), with `user_version` set and a migration runner. Stash and report formats specified, with a first set of example fixtures.
2. **One rule end to end.** The edge-spec rule as trigger + check view + fixtures, run from R. Then result keys, file roles, edge-result keys.
3. **Ingest.** Staging tables and check views in the den; `new_stash()` / `validate_stash()` / `ingest_stash()`; the report object; insertion events; backups. No interactive prompts; stashes never change the spec.
4. **Den setup.** `initialize_den()` and template dens built from `schema.sql`. Optional demo dataset ingested as event 0, and `remove_demo_data()` (3.4).
5. **Excel converters only.** JSON → review workbook and workbook → JSON. No other Excel code.
6. **Migration from gopheR dens.** Upgrade a 0.9 den to `gopherDen`'s schema: add `user_version`, triggers, views and staging tables. It must first run the check views against existing data and report violations, since triggers can't be added to a den that already breaks the rules.
7. **Agents.** Rewrite `/fill-bundle` to write JSON stashes and use the validation report. `/gather`, `/fetch` and `/query-den` mostly read the den and change little.
8. **Amplicon port.** Move the amplicon functions over with minimal changes, pointed at `gopherDen`'s connection and backup helpers.
9. **Later, if needed.** CLI, Python, Rust core (section 5), amplicon redesign.

**Carrying over gopheR's tests:** the ~1,900 lines of tests encode a year of edge cases. Don't port the code; turn each case into a known-good or known-bad stash fixture for the new validator.

**Logistics to settle:**
- Where ROADMAP.md, DETAILS.md and the shared README framing live once `gopherDen` exists (they're in gopheR today and GopherScout links there).
- Skills in existing dens call `gopheR::` functions; `update_den_skills()`'s replacement installs the new ones.
- GopherScout: open both gopheR (no `user_version`) and `gopherDen` dens during the transition; hide `gopher_stage_*` tables and `gopher_check_*` views; update its links.
- What happens to the gopheR repo once dens are migrated (archive it, or leave it frozen).

---

## 10. How this relates to ROADMAP.md

These items were on the gopheR roadmap and are now covered by this design, so they no longer appear in ROADMAP.md:

| Former roadmap item | Where it lives now |
|---|---|
| JSON as the primary bundle format | Stash format (3.2); Excel converters only (phase 5) |
| No spec changes during ingest | Stashes only insert data; spec changes are edits to the den (3.2) |
| Import provenance | Insertion events (3.4) |
| Unit enforcement | Layer 1/2 candidate rule (section 4, decision 2) |
| Starter den `asv_batch` leftovers | Dropped when `schema.sql` is written (phase 1) |

Items with open questions beyond this design (agent-run ingest, wildcard object type, Python, GopherScout write mode, showing events in GopherScout) stay in ROADMAP.md and point back here.

---

## 11. Decisions to make

1. ~~Stash format~~ Decided (3.2). Still open: the validation report format (3.3).
2. ~~Triggers or not?~~ Decided: yes. Every spec rule as both a trigger and a validation query. Still open: exactly which rules (edge type, result key, file role, edge-result key are clear; unit and value type to decide).
3. Corrections: deferred (not in stash version 1). When they come: which operations (update, retire, supersede), and are deletes ever allowed?
4. ~~Which tables point at their import?~~ Decided: every table a stash writes to gets an `event_id` (3.4).
5. ~~Engine~~ Decided: R for the outer code; Python deferred. Still open: what would justify a Rust core later (most likely GopherScout write mode).
6. ~~Keep accepting Excel through an adapter?~~ Decided: `gopherDen` has no Excel ingest code, only JSON ↔ Excel converters. An edited review workbook is converted back to JSON before ingest.
7. CLI only, or CLI plus an MCP server for agents?
8. Is the "text as source of truth" idea worth exploring, or is stash log + SQL dump enough?
9. Backward compatibility: decided that gopheR 0.9 is frozen and dens move over through a migration (phase 6). Still open: how long gopheR 0.9 stays supported, and whether GopherScout keeps opening unmigrated dens indefinitely.
