# gopherDen — Design

The design for gopherDen, the rebuild of gopheR's data input and validation. It started as a refactor note in gopheR (December 2026), asking: after about a year of use, and with wider adoption by people with different expertise likely, what would we build if we scrapped data input and validation and started again? Decisions are marked **Decided** with a date; everything else is still open for discussion.

gopheR (v0.9, frozen) lives at [jeffkimbrel/gopheR](https://github.com/jeffkimbrel/gopheR); file references to `R/...`, `inst/...` and `tests/...` below are to that repo unless noted.

**In scope:** how data gets into a den, and how it's validated (stashes, formerly bundles; ingestion, validation, the APIs around them, how agents and other languages use them).
**Locked:** the gopheR data model (objects, edges, results, workflows, files, people, spec tables, dens). This note keeps those concepts as they are.
**Lesser scope:** GopherScout, where it shares the same rules or would benefit from them.
**Amplicon: carried over, not redesigned.** The amplicon tables (`primer_set`, `asv`, `amplicon_asv`, `asv_taxonomy`, `asv_cluster`) are effectively fixed in the schema and in GopherScout, so they go into `gopherDen`'s `schema.sql` unchanged and migrated dens keep their data. Only the leftover `asv_batch` object type and its `edge_spec` row are dropped. The ingest functions (`read_amplicon()`, `read_taxonomy()`, `read_clustering()`, `trim_clustering()`, `restore_clustering()`) are ported more or less as is: apart from DBI/SQL they only use `gopher_con()`, `gopher_db_path()`, `backup_db()` and `find_den_root()`, which `gopherDen` replaces. They keep running after the amplicon/readset objects and workflow are created through a normal stash. Bringing the ASV tables under the rules, or giving them their own stash type, is deferred.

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

**The database is self-contained.** A den's database, `den.sqlite`, carries its own structure and rules: tables, spec tables, constraints, triggers and the validation checks themselves. Anyone can work with a den in any language and get the rules from the file, without relying on R (or any package) to know what's allowed. Everything below follows from that; where a choice comes up, the default is "put it in the den".

**Same rules, different vocabulary.** Every den has the same table structure (that's the locked part of the data model) and, at a given schema version, the same triggers. What differs between dens is the contents of the spec tables: which object types, edge types, result keys and file roles exist. The rules are written generically ("an edge must match a row in `edge_spec`"), so the spec rows make them specific: the same trigger allows `genome binned_from assembly` in one den and something entirely different in a proteomics den. A den therefore describes itself completely:

- **Structure:** the same tables everywhere, with `PRAGMA user_version` saying which version of that structure the den is on
- **Vocabulary:** the spec tables, different per den
- **Rules:** generic triggers, made specific by the vocabulary

This is also how GopherScout already shows two dens differently: it reads the spec tables rather than having anything built in. The package's `.sql` files are only the recipe that creates these objects in a den; once applied, the den needs neither the `.sql` files nor R to be understood, checked or constrained. They're needed again only to upgrade a den to a newer schema version.

`den.yaml` sits outside the database and holds preferences (GopherScout display settings, agent context), not rules, so it doesn't break the principle. If the database alone should ever carry everything, those could move into a settings table.

The core change is to define what a den accepts as **language-neutral artifacts**. Each implementation (R, Python, GopherScout, agents) then follows the same contract instead of re-implementing rules from R source.

Three artifacts:

### 3.1 `schema.sql` + migrations

- The full DDL as text in the repo, the single source for new dens.
- `PRAGMA user_version` set to a schema version.
- Numbered migration files (`migrations/0004_import_table.sql`), applied in order by any implementation.
- GopherScout checks `user_version` and refuses, or opens read-only, when it doesn't recognize a version.

**Decided (2026-12-11): the starting vocabulary is kept apart from the schema, as vocabulary templates.** `schema.sql` holds structure only and creates the spec tables empty. A **template** is a separate file, `inst/sql/templates/<name>.sql`, holding only `INSERT`s into the spec tables, run once right after `schema.sql` when a den is created. A template shows what's possible and gives a project a useful vocabulary to begin with; each den then edits its own vocabulary as the project needs. There can be several templates for different kinds of project; the first, `microbial`, is gopheR's starter-den vocabulary minus `asv_batch` and with the reversed `edge_spec` rows corrected. A den can also start with no vocabulary, from any template file, or with a copy of another den's vocabulary. **Decided (2026-12-14):** only the vocabulary differs between dens (the schema and rules are the same in every den at a schema version), so a den's customisation can be exported: `export_template(den, path)` writes its spec tables as a template file, to start new dens from, track in git, or share. `initialize_den()`'s `template` takes a shipped template's name, a template file or an existing den. Templates aren't versioned with the schema: a den keeps whatever vocabulary it started with, and later changes to a template file don't touch existing dens.

**Decided (2026-12-16): spec entries are retired, not deleted, once data uses them.** Every spec table (`object_type`, `object_subtype`, `edge_spec`, `object_result_spec`, `edge_result_spec`, `object_file_type_spec`, `workflow_file_type_spec`, `external_db`) has `is_active` (default 1). Setting it to 0 retires the entry: rows that already use it keep it, the rules reject new rows that use it (code `inactive_spec`), and `spec_snapshot()` leaves it out, so stashes never offer it. Edge types get replaced, result keys get superseded (results are append-only, so an old key can't be deleted while old results use it), file roles stop being produced; the same flag on every spec table handles all of these. Each table's flag applies to its own rows only: retiring an object type blocks new objects of that type, not its edge or result spec rows, which are retired separately. An entry nothing uses is simply deleted.

### 3.2 Stash format (JSON)

**Decided (2026-12-03).** The full specification is [`inst/stash/FORMAT.md`](inst/stash/FORMAT.md), with a complete example in `inst/stash/example.stash.json`; this section is the shape and the reasoning. Where they differ, FORMAT.md wins.

A **stash** is one JSON file holding everything to insert in one go: the replacement for one or more Excel bundles. (**Named 2026-12-03**: the spiritual successor to the bundle; data prepared outside the den before it's taken in. A distinct name keeps legacy Excel bundles and new stashes unambiguous in migrated dens' archives and in agent prompts.) gopheR's `/fill-bundle` worked in stages (one bundle per object type), but there's no need to keep that: an agent may still *work* in stages, adding to the same file, but the result is one stash, one validation report and one **insertion event** (3.4).

**Stashes only insert data.** No spec changes (those are edits to the den itself) and, in version 1, no corrections to existing rows.

**Tables mirror the Excel sheets, which already mirrored the database tables**, minus database-generated columns (`edge_id`, `result_id`, `created_at`). Each table is an array of records. Two deliberate differences from the Excel bundle:
- `object_type` and `object_subtype` are separate fields (Excel combined them as `type:subtype` so one dropdown worked; nothing to split here).
- `edge_result` keeps Excel's natural key (`parent_id`, `child_id`, `edge_type`), since the edge has no `edge_id` until it's inserted.

Missing optional fields are left out or `null`; there's no empty-string vs. `NA` distinction to get wrong.

**Decided (2026-12-15):** values should be JSON strings, but a number (or boolean) where a string belongs is accepted, turned into text and reported as a warning. Stashes are written from notebooks, spreadsheets and scripts, and whoever writes the JSON won't always quote numbers; the warning still tells them when a JSON number may have changed a value (`2.50` read as `2.5`). Whether a value suits its result key's `value_type` is a spec rule, checked against the den.

**Decided (2026-12-15):** the stash format's field list is written out in R (`stash_fields()`), not read from the den's tables. The stash format (versioned by `gopher_stash`) and the den's schema (versioned by `user_version`) are separate promises: deriving one from the other would let a schema migration silently change what stashes are accepted, without a format version or FORMAT.md changing. Tests compare the list with the den's columns and with FORMAT.md, so a change to one that isn't made to the others fails.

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
    "schema_version": 1,
    "taken_at": "2026-12-03T15:19:00Z",
    "object_type":             [ { "object_type": "site", "subtypes": ["raceway"] } ],
    "edge_spec":               [ { "parent_type": "assembly", "child_type": "genome", "edge_type": "binned_from" } ],
    "object_result_spec":      [ { "object_type": "genome", "key": "completeness", "value_type": "real", "unit": "%" } ],
    "edge_result_spec":        [ { "edge_type": "mapped_to", "key": "mean_coverage", "value_type": "real", "unit": null } ],
    "object_file_type_spec":   [ { "object_type": "readset", "file_role": "fastq_interleaved" } ],
    "workflow_file_type_spec": [ { "file_role": "checkm_output" } ],
    "external_db":             [ { "db_name": "BioSample" } ]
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
- **`spec`**: a snapshot of the den's vocabulary when the stash was started, *with* its structure (which keys go with which object types, which edge types go between which types), unlike the flat lists on gopheR's hidden spec sheet. Used by agents and reviewers to see allowed values; retired entries are left out. **Never enforced:** validation always uses the den's own spec tables and triggers. Optional, since a script may build a stash without it; `new_stash()` always writes it.
  **Decided (2026-12-15):** validation compares the snapshot with the den's spec. A difference is a warning when the data passes, and an error, reported next to the data's problems, when it doesn't. A snapshot that's out of date or was edited by hand is the likely cause of a failed stash, so the report should say so where the person is looking, but a stale snapshot alone shouldn't block clean data.
- **`existing`**: read-only context about records already in the den. Optional: rows may refer to den records whether or not they're listed here. When `new_stash()` writes it, **`people` is always filled**, so that an agent writing "jeff" can see that the den only has "jeffk" and ask, instead of creating a near-duplicate person. Existing workflows and objects are included only on request (they can be thousands of rows). Ingest never inserts from `existing`; it may check that those records are still there.
- **Tables** (`people`, `workflow`, `object`, `edge`, `object_result`, `edge_result`, `object_file`, `workflow_file`, `external_id`): rows to insert, always new. Insertion order is fixed by gopherDen (people → the insertion event → workflows → objects → edges → results → files → external ids), not by the file.

**How a stash is made:** an R function (e.g. `new_stash(den, existing = FALSE)`) writes a starter stash with the envelope, `spec` and `existing$people` filled and every table empty. The agent (or a script) fills the tables and runs `validate_stash()`; the user reviews the agent's decision notes and the validation report; then `ingest_stash()`.

**Other notes:**
- A JSON Schema can be generated on demand from the den's spec tables, so agents and editors can check a stash's structure before validating it.
- **Stashes aren't edited by hand** (decided 2026-12-15). Agents and scripts write them; nobody reads a long stash looking for mistakes, so review means the agent's notes and the validation report. Mistakes found later, usually while looking at the data in GopherScout, are corrected in the den, not in a stash. There's no Excel code. Converters from other formats (YAML, Excel) are only added if a real need shows up (ROADMAP.md).
- No prefilled rows: a starter stash's tables are empty. (gopheR's `write_bundle()` prefilled ten suggested workflow ids, which nearly every archived bundle carried as unused rows.)
- Corrections to existing rows (update, retire, supersede a result) are deferred; if added later, they'd be a new `kind` of stash, still recorded as an insertion event.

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
- **The stash itself is not stored in the den.** It stays on disk in the den folder.
  **Decided (2026-12-15):** each ingest gets its own folder, `archive/stashes/<YYYY-MM-DD_HHMM>_<stash name>/`, holding a copy of the stash and of every file its `files` list names (decision notes, session log, scripts). Ingest records each copy in `insertion_event_file` (the stash with role `stash`). Everything that explains an ingest stays together and travels with the den, wherever the agent or person wrote the files; `archive/agent/` is only the agent's working area while it builds a stash. Paths are stored **relative to the den root**, so they stay valid when the den folder is moved or cloned. These files travel with the den *folder* (git), not with `den.sqlite` alone.
  **Decided (2026-12-15):** backups in `archive/backups/` stay out of git: `initialize_den()` writes a `.gitignore` that excludes them. A backup is a full copy of `den.sqlite` made before every ingest, so tracking them would grow the repo by the whole database each time, and git already holds the den's history. Backups are a local safety net only.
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

**Decided (2026-12-13): free-text notes go in `object.description`; there is no notes table and no `note` result key.** (2026-12-14: edges get a `description` column for the same purpose.) `label` is the short display name; `description` is optional free text of any length, the counterpart of `workflow.description`: what the object is, plus observations and caveats ("superseded by POND_RS1b, which had more reads"; "low read quality"). It is edited in place (in GopherScout, or by direct SQL), so a den keeps only the current text; the den's git history is the record of earlier versions. gopheR dens stored a few notes as `object_result` rows with key `note`, attached to unrelated workflows; the migration (phase 6) moves them into `description`.

## 4. Where validation lives: three layers

### Where each check is defined

**Rule of thumb: every rule about what the den allows is defined once, in the den (its vocabulary, keys, constraints and triggers). R checks the stash file itself, runs the trial insert and writes the report.**

| Check | Defined in | When it runs |
|---|---|---|
| The file is JSON and holds an object | R: `read_stash()` | Reading |
| Which fields each table (and the envelope, and `files`) may have, and which are required | R: a field list in `check_stash_structure()`, tested against the den's table columns and FORMAT.md so neither can drift | Structure check |
| Each value is a single value (numbers become text with a warning); `built_at` format; supported stash version; shape of `spec` and `existing` | R: `check_stash_structure()` | Structure check |
| Vocabulary: object types and subtypes, edge types, result keys and value types, file roles, external databases | Den: the spec tables (each den's own vocabulary), enforced by triggers in `rules.sql` | Every insert, including validation's trial insert |
| References and uniqueness: ids exist, aren't repeated, `workflow_date` format | Den: reference triggers in `rules.sql`; foreign keys, primary keys and `CHECK` constraints in `schema.sql` | Every insert, including validation's trial insert |
| The stash's spec snapshot matches the den's spec | R: `validate_stash()` | Validation |
| Paths reachable, checksums match, listed files exist | R: `check_files()` | Validation (warnings) |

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

Limits: a trigger stops at the first rule a row breaks, and its message is only as good as the trigger writes it, so write messages for people. Foreign keys depend on each connection turning them on, although triggers don't.

### Layer 2 — the report: a trial insert

Checks a whole stash against the den and returns the report in 3.3: every problem, with table, row and field, before anything is kept.

**Decided (2026-12-15): each rule is defined once, in the den, and validation is a trial insert.** Inside one transaction, R inserts the stash row by row in dependency order (people → the insertion event → workflows → objects → edges → results → files → external ids). A row that breaks a rule fails on its own, with the rule's message, and the transaction carries on, so every failing row is collected with its table and row number. Then `validate_stash()` always rolls back (a dry run), and `ingest_stash()` commits only if nothing failed. The rules are written once, as triggers, keys and constraints, so the guard every tool meets and the report people read can't disagree, and there's no copy of them in R and no staging tables. (Tested: a failing row cancels only itself; a rollback leaves the den untouched.)

What the rules need for a good report:
- **Messages start with a stable code and name the values.** `RAISE(ABORT, 'edge_type_not_allowed: ' || ...)` accepts an expression, so a trigger can say `edge_type_not_allowed: asm binned_from genome`. R splits the code from the rest.
- **References are checked by triggers, not only by foreign keys.** SQLite's foreign key error (`FOREIGN KEY constraint failed`) doesn't say which column failed, so a trigger per reference raises, e.g., `object_not_found: G9 (child_id)` first. The foreign keys stay as the backstop.
- **Uniqueness comes from primary keys and unique constraints**, whose messages name the column (`UNIQUE constraint failed: object.object_id`).
- **Type checks run only when the referenced rows exist**, leaving a missing row to its reference trigger; otherwise a missing object is reported as the wrong problem (seen in testing).
- **One problem per row:** the first rule it breaks. A row with two problems shows the second once the first is fixed.
- **Rejected rows cause knock-on failures:** an object that's rejected makes its edges, results and files fail as "not found". The report groups those under the row that caused them.

R adds only what the den can't know: the stash's structure (3.2), warnings (numbers written where strings belong, the spec snapshot compared with the den) and file checks (Layer 3).

- The package keeps the `.sql` source files (`schema.sql`, `rules.sql`, migrations); the den holds the live copies. **Decided (2026-12-14):** all triggers are in one `rules.sql`, a commented section per rule. Each is written as `DROP … IF EXISTS` then `CREATE` (SQLite has no `CREATE OR REPLACE`), so re-running the file installs the current rules; a migration that changes a rule re-runs it and bumps `user_version`.
- **Existing data** is checked the same way: trial-insert a den's rows into a new, empty den that has the current rules, then roll back (`check_den()`, run before a gopheR den is migrated).
- Every tool that writes (GopherScout, an agent with `sqlite3`, a hand-written fix) meets the same rules and messages; R's trial insert just collects all of them at once.

Costs to manage:
- Triggers live inside each den's database, so changing a rule needs a migration that re-runs `rules.sql`.
- Inserting row by row is slower than inserting a table at once, but inside one transaction it handles thousands of rows a second, plenty for a stash.

### Layer 3 — environment checks (optional, local)

Things SQLite can't know: does the file exist, does the checksum match, is the path reachable. These produce warnings, run only where the files are, and never block ingestion of metadata (matching *consolidate_files* and `/gather`'s tiers).

Two different things to keep apart:
- **A checksum value is data.** It goes in the stash's `object_file` rows and into the den. Compute it when the stash is *built*, where the files are (often an HPC node the ingesting machine can't reach).
- **"Path not found" or "checksum mismatch" is a check result.** It goes in the report as a warning, never into the stash or the den.

### The ingest pipeline end to end

| Step | Done by |
|---|---|
| Read the stash JSON and check its structure | R |
| Turn its tables into tibbles | R |
| Path and checksum checks, where reachable | R (Layer 3) |
| Trial insert: row by row, in order, in one transaction, collecting every failure; then roll back | R inserts; the den's triggers, keys and constraints decide (Layer 2) |
| Combine into one report; stop on errors | R |
| Back up the database | R |
| Insert for real: the same procedure, committed | R inserts; the den's rules guard each row |
| Archive the stash folder, print the summary | R |

Once a stash is read into R, nothing downstream depends on how it was written, so another input format would only need a converter to JSON.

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

**Decided (2026-12-03):** R stays the implementation of the outer code: `initialize_den()`, reading and validating stashes, backups, ingest. Adding data to a den requires an R session, and that's accepted; reading a den needs no R (it's SQLite). Python implementations are deferred until there's real demand. If that comes, the first candidate is a small native Python version of the outer code (most likely for building bundles on HPC), running the same `.sql` files and test fixtures. Not a Python front end that calls R, which would need both installed and add a layer to maintain.

**Original recommendation:** build the contract and Layer 1 first, implemented in R (option A). That gets most of the benefit immediately, since every tool that writes to the den becomes safe, and none of it is thrown away if B comes later. Revisit B once there's real demand from people without R, or when GopherScout write mode is next.

---

## 6. Interfaces

### R API

**Decided (2026-12-15): a den is the folder, and its database is always `den.sqlite`.** "Den" means only the project folder (git repo and RStudio project) holding `den.sqlite`, `den.yaml` and `archive/`. Functions that work on an existing den take `den`, the path to the den folder, defaulting to the working directory (`"."`): in the RStudio project, or with an agent launched from the den folder, it can be left out. From any folder inside a den, the package walks up to the folder holding `den.yaml` and opens the `den.sqlite` beside it, so backups in `archive/backups/` are never taken for the current database. `den.yaml` describes how the den looks (name, colours, agent context) and doesn't name the database. There is no `use_den()` and no session option: the working directory is the default den, and code passes `den` explicitly. The `.sqlite` extension means any SQLite tool recognises the file.

```r
den <- "~/projects/my_project"    # the den folder; "." when working inside it

new_stash(den, "pond_mags.stash.json", existing = FALSE)     # starter stash: envelope, spec, existing people
report <- validate_stash(den, "pond_mags.stash.json")        # returns the report; prints nicely
ingest_stash(den, "pond_mags.stash.json")                    # validates, backs up, writes in one transaction, records the event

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

1. **Contract.** `create_den()` building dens from `schema.sql` and a vocabulary template, and a migration runner. Report format specified, with a first set of example fixtures.
2. **One rule end to end.** The edge-spec rule as a trigger, with fixtures, reported through the trial insert. Then result keys, file roles, edge-result keys.
3. **Ingest.** `new_stash()` / `validate_stash()` / `ingest_stash()`; the report object; insertion events; backups. No interactive prompts; stashes never change the spec.
4. **Den setup.** `initialize_den()`, building dens from `schema.sql` and a vocabulary template. Optional demo dataset ingested as event 0, and `remove_demo_data()` (3.4).
5. **Migration from gopheR dens.** Upgrade a 0.9 den to `gopherDen`'s schema: add `user_version` and the triggers. It must first trial-insert the existing data into a den with the rules and report violations, since triggers can't be added to a den that already breaks the rules.
6. **Agents.** Rewrite `/fill-bundle` to write JSON stashes and use the validation report. `/gather`, `/fetch` and `/query-den` mostly read the den and change little.
7. **Amplicon port.** Move the amplicon functions over with minimal changes, pointed at `gopherDen`'s connection and backup helpers.
8. **Later, if needed.** CLI, Python, Rust core (section 5), amplicon redesign.

**Carrying over gopheR's tests:** the ~1,900 lines of tests encode a year of edge cases. Don't port the code; turn each case into a known-good or known-bad stash fixture for the new validator.

**Logistics to settle:**
- Where ROADMAP.md, DETAILS.md and the shared README framing live once `gopherDen` exists (they're in gopheR today and GopherScout links there).
- Skills in existing dens call `gopheR::` functions; `update_den_skills()`'s replacement installs the new ones.
- GopherScout: open both gopheR (no `user_version`) and `gopherDen` dens during the transition; update its links.
- What happens to the gopheR repo once dens are migrated (archive it, or leave it frozen).

---

## 10. Decisions to make

1. The validation report format (3.3): its codes and fields.
2. Which spec rules beyond the clear ones (edge type, result key, file role, edge-result key, value type): is a row's `unit` checked against the spec's?
3. Corrections. Small edits (a label, a description) are made in the den, mostly in GopherScout, with no record beyond backups and git. Still open: whether larger deliberate changes (retire, supersede, delete) get a stash version 2, and whether deletes are ever allowed.
4. What would justify a Rust core later (most likely GopherScout write mode).
5. CLI only, or CLI plus an MCP server for agents?
6. Is the "text as source of truth" idea worth exploring, or is stash log + SQL dump enough?
7. Backward compatibility: how long gopheR 0.9 stays supported, and whether GopherScout keeps opening unmigrated dens indefinitely.
