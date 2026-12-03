# gopherDen — Design

The design for gopherDen, the rebuild of gopheR's data input and validation. It started as a refactor note in gopheR (December 2026), asking: after about a year of use, and with wider adoption by people with different expertise likely, what would we build if we scrapped data input and validation and started again? Decisions are marked **Decided** with a date; everything else is still open for discussion.

gopheR (v0.9, frozen) lives at [jeffkimbrel/gopheR](https://github.com/jeffkimbrel/gopheR); file references to `R/...`, `inst/...` and `tests/...` below are to that repo unless noted.

**In scope:** how data gets into a den, and how it's validated (bundles, ingestion, validation, the APIs around them, how agents and other languages use them).
**Locked:** the gopheR data model (objects, edges, results, workflows, files, people, spec tables, dens). This note keeps those concepts as they are.
**Lesser scope:** GopherScout, where it shares the same rules or would benefit from them.
**Amplicon: carried over, not redesigned.** The amplicon tables (`primer_set`, `asv`, `amplicon_asv`, `asv_taxonomy`, `asv_cluster`) are effectively fixed in the schema and in GopherScout, so they go into `gopherDen`'s `schema.sql` unchanged and migrated dens keep their data. Only the leftover `asv_batch` object type and its `edge_spec` row are dropped. The ingest functions (`read_amplicon()`, `read_taxonomy()`, `read_clustering()`, `trim_clustering()`, `restore_clustering()`) are ported more or less as is: apart from DBI/SQL they only use `gopher_con()`, `gopher_db_path()`, `backup_db()` and `find_den_root()`, which `gopherDen` replaces. They keep running after the amplicon/readset objects and workflow are created through a normal changeset. Bringing the ASV tables under triggers and check views, or giving them their own changeset type, is deferred.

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

### 3.2 Changeset format (JSON)

A bundle becomes one kind of **changeset**: a JSON document describing what to change. Table names and columns mirror the database (and today's sheet names), so it stays familiar. Sketch only:

```json
{
  "gopher_changeset": 1,
  "schema_version": 4,
  "kind": "data",
  "import": {
    "created_by": "jdoe",
    "source": "fill-bundle",
    "notes": "stage1-decisions.md"
  },
  "workflow": [
    { "workflow_id": "megahit_ARW1_2025-03", "description": "MEGAHIT coassembly", "workflow_date": "2025-03-10" }
  ],
  "object": [
    { "object_id": "mARW1_001", "object_type": "genome", "object_subtype": "MAG", "label": "ARW1 bin 1" }
  ],
  "edge": [
    { "child_id": "mARW1_001", "edge_type": "binned_from", "parent_id": "ARW1_coassembly", "workflow_id": "metawrap_ARW1" }
  ],
  "object_result": [
    { "object_id": "mARW1_001", "workflow_id": "checkm2_ARW1", "key": "completeness", "value": "94.2" }
  ],
  "corrections": [
    { "op": "update", "table": "object", "id": "mARW1_002", "set": { "label": "ARW1 bin 2 (refined)" } },
    { "op": "retire", "table": "object", "id": "mARW1_009", "reason": "duplicate of mARW1_003" }
  ]
}
```

Notes:
- `object_type` and `object_subtype` are separate fields (no `type:subtype` string to split).
- `kind: "spec"` changesets add or change spec entries. Data changesets never touch the spec.
- `corrections` gives fixes a validated, recorded path instead of ad hoc SQL. Which operations to support (update, retire, supersede a result) is an open question; deletes probably stay rare and explicit.
- Each changeset becomes an import record (see *Import provenance* on the roadmap), so every object, and possibly every edge, result and file, can point at the changeset that created it.
- A JSON Schema is generated on demand from the den's spec tables, so agents and editors can check a changeset before submitting it.
- Excel remains a **view**: render a changeset as a workbook for review, and read an edited workbook back into a changeset. It's never the format the system is built around.

### 3.3 Validation report (JSON)

Every validator returns the same structure, with all problems collected in one pass:

```json
{
  "ok": false,
  "changeset": "bundle_stage2.json",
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

- `code` values are stable and documented, so agents can act on them (e.g. `result_key_not_in_spec` → propose a spec changeset).
- The R API prints this nicely with cli; Python and agents read the JSON; GopherScout can render it.
- GopherScout's Integrity tab could use the same codes for checks on an existing den.

---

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

Checks a whole changeset against the den and returns the report in 3.3: every problem, with row and column, before anything is written. It covers everything Layer 1 does (so users see all errors at once, not the first trigger failure) plus checks that need the whole changeset: duplicate ids within it, references to objects created in the same changeset, ordering.

**Written in SQL too, as validation queries over staging tables.** The changeset is loaded into temporary staging tables (`stage_object`, `stage_edge`, ...), and a set of `SELECT` queries returns every violation with its row number. In-bundle references check `object` plus `stage_object`. Example (tested on a copy of the starter den):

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
- Ingest from any language is then: `BEGIN` → insert the changeset into the staging tables → `SELECT` from the check views → `ROLLBACK` if there are errors, otherwise copy staging rows into the real tables and clear the staging tables → `COMMIT`. Rolling back also empties the staging tables (tested).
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
- **A checksum value is data.** It goes in the changeset's `object_file` rows and into the den. Compute it when the bundle is *built*, where the files are (often an HPC node the ingesting machine can't reach).
- **"Path not found" or "checksum mismatch" is a check result.** It goes in the report as a warning, never into the changeset or the den.

### The ingest pipeline end to end

| Step | Done by |
|---|---|
| Read the changeset (JSON, or Excel through the adapter) into one data frame per table | Outer code (R: `jsonlite::fromJSON()` / `read.xlsx()`) |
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
- **The contract makes this reversible.** With schema, changeset and report defined as data (section 3) and Layer 1 in the database, starting with A and moving to B later doesn't break dens, changesets or agents.

**Decided (2026-12-03):** R stays the implementation of the outer code: `initialize_den()`, reading changesets, staging, backups, ingest. Adding data to a den requires an R session, and that's accepted; reading a den needs no R (it's SQLite). Python implementations are deferred until there's real demand. If that comes, the first candidate is a small native Python version of the outer code (most likely for building bundles on HPC), running the same `.sql` files and test fixtures. Not a Python front end that calls R, which would need both installed and add a layer to maintain.

**Original recommendation:** build the contract and Layer 1 first, implemented in R (option A). That gets most of the benefit immediately, since every tool that writes to the den becomes safe, and none of it is thrown away if B comes later. Revisit B once there's real demand from people without R, or when GopherScout write mode is next.

---

## 6. Interfaces

### R API

Explicit den handle, no hidden global state (a default-den convenience can still exist for interactive use):

```r
den <- den_open("~/projects/my_project")

report <- validate_changeset(den, "bundle_stage2.json")   # returns the report; prints nicely
ingest_changeset(den, "bundle_stage2.json")                # validates, backs up, writes in one transaction

render_review_workbook("bundle_stage2.json", "review.xlsx")   # Excel as a view
changeset_from_workbook("review.xlsx", "bundle_stage2.json")  # edited review copy back to JSON

json_schema(den, "bundle.schema.json")                        # generated from spec tables
```

### CLI

One command any language or agent can call, with JSON output:

```
gopher validate bundle_stage2.json --den ~/projects/my_project --json
gopher ingest   bundle_stage2.json --den ~/projects/my_project
gopher schema   --den ~/projects/my_project > bundle.schema.json
gopher migrate  --den ~/projects/my_project
```

### Python

Mirrors the R API. Under option A it calls the CLI; under option B it calls the Rust core. Read-only queries can use `sqlite3` directly either way.

```python
import gopher
den = gopher.open("~/projects/my_project")
report = den.validate("bundle_stage2.json")
den.ingest("bundle_stage2.json")
```

### Agents

- Agents write a JSON changeset, run `gopher validate ... --json`, read the problem codes, fix, repeat, then ask the user to approve before `gopher ingest`.
- Optionally an MCP server exposing `validate`, `ingest`, `schema`, and read-only `query` as tools, so agents don't have to be taught the API in a long prompt.
- `/fill-bundle` shrinks to the part that's actually about judgment: interpreting a folder of tool outputs, proposing objects/edges/results, and explaining its decisions.

### GopherScout

- Checks `user_version` on open.
- Renders validation reports (and could validate a changeset dropped onto the window).
- Integrity tab shares problem codes with the validator.
- Under option B, write mode uses the shared core.

---

## 7. Other improvements a rebuild enables

- **Import records from day one.** Every changeset is recorded, with its file and the agent's decision notes (`stage{N}-decisions.md` already exists).
- **Shared test fixtures.** A folder of example changesets, each with its expected report. Every implementation (R, CLI, Python, a future Rust core) must produce the same reports. This is what keeps multiple front ends honest.
- **Spec changes as their own reviewed step.** Spec changesets, validated and recorded like data changesets.
- **Migrations as a normal operation** (`gopher migrate`), with a backup first.
- **Diffable history.** The post-ingestion SQL dump (roadmap) fits naturally once there's a changeset log to go with it.

---

## 8. A bigger idea, probably too big

Make **text files in git the den's source of truth**: the changeset log, or per-table JSON/TSV, with the SQLite file rebuilt from them.

- For: real diffs, reviewable pull requests for data changes, a path to merging dens and to a central lab database.
- Against: a very different mental model for users, rebuilds get slow for large dens, and GopherScout would need to build the database or open a cache.
- Middle ground: keep SQLite as the source of truth, and commit the changeset log plus a SQL dump next to it. That gets most of the reviewability at a fraction of the cost.

---

## 9. Plan: a new `gopherDen` package

Converting gopheR in place would mean a long period with two ingest paths and functions bent to serve both. Very little of `read_bundle.R` / `write_bundle.R` / `workbook.R` maps onto the new design anyway. So `gopherDen` starts from an empty repo, with this document as the guide; old gopheR code is consulted, not reused (except small utilities that review well, e.g. finding a den's root, backups).

**gopheR:** tag the current state (`v0.9.x`) and freeze it, bug fixes only. Existing dens keep working with it until they're migrated.

**Phases for `gopherDen`:**

1. **Contract.** `schema.sql` written from the current starter den (minus amplicon leftovers like `asv_batch`), with `user_version` set and a migration runner. Changeset and report formats defined, with a first set of example fixtures.
2. **One rule end to end.** The edge-spec rule as trigger + check view + fixtures, run from R. Then result keys, file roles, edge-result keys.
3. **Ingest.** Staging tables and check views in the den; `validate_changeset()` / `ingest_changeset()`; the report object; import records; backups. No interactive prompts; no spec changes during ingest; spec changesets as their own step.
4. **Den setup.** `initialize_den()` and template dens built from `schema.sql`.
5. **Excel converters only.** JSON → review workbook and workbook → JSON. No other Excel code.
6. **Migration from gopheR dens.** Upgrade a 0.9 den to `gopherDen`'s schema: add `user_version`, triggers, views and staging tables. It must first run the check views against existing data and report violations, since triggers can't be added to a den that already breaks the rules.
7. **Agents.** Rewrite `/fill-bundle` to write JSON changesets and use the validation report. `/gather`, `/fetch` and `/query-den` mostly read the den and change little.
8. **Amplicon port.** Move the amplicon functions over with minimal changes, pointed at `gopherDen`'s connection and backup helpers.
9. **Later, if needed.** CLI, Python, Rust core (section 5), amplicon redesign.

**Carrying over gopheR's tests:** the ~1,900 lines of tests encode a year of edge cases. Don't port the code; turn each case into a known-good or known-bad changeset fixture for the new validator.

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
| JSON as the primary bundle format | Changeset format (3.2); Excel converters only (phase 5) |
| No spec changes during ingest | Spec changesets separate from data changesets (3.2, phase 3) |
| Unit enforcement | Layer 1/2 candidate rule (section 4, decision 2) |
| Starter den `asv_batch` leftovers | Dropped when `schema.sql` is written (phase 1) |

Items with open questions beyond this design (import provenance details, agent-run ingest, wildcard object type, Python, GopherScout write mode) stay in ROADMAP.md and point back here.

---

## 11. Decisions to make

1. Is the changeset + report contract the right foundation? Anything missing from the sketches?
2. ~~Triggers or not?~~ Decided: yes. Every spec rule as both a trigger and a validation query. Still open: exactly which rules (edge type, result key, file role, edge-result key are clear; unit and value type to decide).
3. Corrections: which operations (update, retire, supersede)? Are deletes ever allowed?
4. Should edges, results and files point at their import record, or only objects?
5. ~~Engine~~ Decided: R for the outer code; Python deferred. Still open: what would justify a Rust core later (most likely GopherScout write mode).
6. ~~Keep accepting Excel through an adapter?~~ Decided: `gopherDen` has no Excel ingest code, only JSON ↔ Excel converters. An edited review workbook is converted back to JSON before ingest.
7. CLI only, or CLI plus an MCP server for agents?
8. Is the "text as source of truth" idea worth exploring, or is changeset log + SQL dump enough?
9. Backward compatibility: decided that gopheR 0.9 is frozen and dens move over through a migration (phase 6). Still open: how long gopheR 0.9 stays supported, and whether GopherScout keeps opening unmigrated dens indefinitely.
