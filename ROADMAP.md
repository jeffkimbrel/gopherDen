# gopherDen + GopherScout Roadmap

Open work across the gopherDen R package and the GopherScout desktop app. This file lists only what isn't done yet: finished items are removed, and git history is the record of what was done.

The rebuild itself (schema, validation, ingest, migration from gopheR) is planned in [DESIGN.md](DESIGN.md), section 9. Items here are follow-ons, or have open questions beyond that plan.

---

## gopherDen — Data / Schema

### Gopher-themed names for insertion events

`insertion_event`, `insertion_event_file` and `event_id` (DESIGN.md 3.4) are placeholder names; pick gopher-themed ones before the schema is released, since renaming tables after dens exist means a migration.

---

### Float noise in result values

Real dens already hold results like `0.152000000000001` and `22.0555555555556` (unit conversions and averages computed upstream; 96 in the demo den). A stash stores values as given, so it neither causes nor fixes this. Options: agents round computed values to sensible precision before writing a stash, and validation warns on implausibly many decimal places.

---

### Required subtypes

An object's subtype may be `NULL` for every type, even types that define subtypes (the composite foreign key is skipped when the subtype is `NULL`). Decide whether some types should require one, and if so, how the den records that (e.g. a column on `object_type`) so a trigger can enforce it.

---

### Wildcard object type for universal spec entries

Some result keys (`note`) and file roles (`general`) apply to every object type. Currently each must be inserted per type in `object_result_spec` and `object_file_type_spec`, and repeated whenever a new object type is added.

**Proposed:** add `object_type = '*'` as a reserved row in the `object_type` table. The spec triggers (DESIGN.md section 4) match the specific type OR `*`. FK still holds; no second table needed. GopherScout type dropdowns would need to filter out `*`.

---

### `consolidate_files()`

Move or copy files from scattered locations into a single organized directory, verify checksums, and update the database with new paths.

**Proposed signature:**
```r
consolidate_files(
  den,
  dest_dir,
  object_type   = NULL,   # filter by object type (e.g. "genome", "readset")
  file_role     = NULL,   # filter by file role (e.g. "patric_annotation")
  workflow_id   = NULL,   # scope to one workflow's output files
  mode          = c("copy", "move"),
  validate_only = FALSE
)
```

**Intended behavior:**
1. Query matching rows from `object_file` and/or `workflow_file`
2. Compute source checksum if missing. If a source path isn't reachable from the machine running R (missing, remote, HPC), skip it, leave its database path unchanged, and list it in a report at the end
3. Copy/move to `dest_dir/{object_type}/{object_subtype}/`. No per-object folders: many tools give every output the same name (e.g. MEGAHIT's `final.contigs.fa`), so filenames are made unique by adding the object id or a short hash to the original name
4. Verify destination checksum matches source
5. `UPDATE` DB with new path and verified checksum, as a recorded correction (DESIGN.md 3.2)

**Open design questions:**
- Objects with no subtype: place directly in `dest_dir/{object_type}/`, or use a placeholder folder?
- Where `workflow_file` rows go, since they have no object type (e.g. `dest_dir/_workflows/{workflow_id}/`)
- Object id vs. short hash in the filename, and whether to add it to every file (predictable) or only on collision (keeps names short)
- Directory-type paths (e.g. PATRIC annotation folders): copy whole tree, checksum as manifest (sorted md5sum of all files inside)
- Conflict at destination: skip silently if checksum matches; error if checksum differs
- Whether to handle both `object_file` and `workflow_file` in one function or separately

---

### `split_den(study_id)`

Split a multi-study den into per-study dens.

---

### Full provenance graph via igraph/ggraph

Large-scale graph output from R using tools that can handle thousands of nodes.
GopherScout's built-in graph is intentionally capped at ~200 nodes for interactive use.

---

### Post-ingestion SQL dump

After ingestion, write a diffable SQL text dump to `archive/` so git tracks readable history instead of binary snapshots. Pairs with the stash log (DESIGN.md section 7).

### Thinning old backups

Every ingest adds a full copy of `den.sqlite` to `archive/backups/`, so the folder grows without limit. Add `prune_backups(den)` that thins them the way Time Machine does: keep every backup from the last day, one a day for the last month, then one a week. Run it by hand, or optionally after each ingest. It never deletes the newest backup, and it reports what it would remove before removing it (`dry_run = TRUE` by default).

### User documentation as vignettes

Users can only read `DATA_MODEL.md` on GitHub: it isn't shipped (it's in `.Rbuildignore`). Turn the user-facing docs into Quarto vignettes, so they ship with the package (`vignette()`) and become articles on the pkgdown site: getting started (make a den, GopherScout, the agent workflow), the data model (from DATA_MODEL.md), the stash format (from `inst/stash/FORMAT.md`), and, after 1.0, how validation works (condensed from DESIGN.md). Needs `VignetteBuilder: quarto` and Quarto wherever the package is built. Installed vignettes keep their source in `doc/`, so den agents can still read the plain text; point the skills there, which also replaces the schema summary copied into `query-den.md`. After 1.0, BUILD.md goes and DESIGN.md is condensed into that vignette.

### Viewing a stash

Stashes are written by agents and scripts and aren't edited by hand, but people still want to read one. `read_stash()` returns a `gopher_stash` object, so it can get a print method: a short summary (who built it, when, notes, rows per table), plus a way to see the whole stash as YAML, which reads more easily than JSON (no braces, long text on its own lines). GopherScout could show an archived stash the same way.

### Editing stashes by hand (only if a need shows up)

JSON stays the stash format. If people do turn out to edit stashes before ingest, add converters to JSON rather than a second format: YAML input (`yaml::read_yaml()` reads it into the same structure; quote ids and numbers, use `|` for long text, since YAML guesses types), or Excel for a stash's tables only (export some tables to sheets with dropdowns from `spec`, merge the edited sheets back into the JSON, keep the envelope, `files` and `spec` from the JSON).

---

## gopherDen — Agents & language access

### Agent skills

`/query-den`, `/fetch` and `/gather` are in `inst/skills/` (they only query the den with SQL, so they carried over from gopheR unchanged apart from wording). `/fill-bundle` is still in gopheR's `inst/.claude/commands/`; the rebuild rewrites it for JSON stashes (BUILD.md step 10).

- **Rename `/fill-bundle` to something gopher-y** that says the den is growing because data is being added. Candidates: `/burrow` (preferred: extending the den) or `/dig` (but "dig into the data" reads as extraction, the opposite job). Do the rename as part of the rewrite.
- **Merge `/fetch` and `/gather` into one skill.** Both pull data out of a den: `fetch` filters, traverses and aggregates results and graph data; `gather` follows `object_file` registrations and generates file-extraction scripts to run where the data lives. The merged skill keeps both modes and decides which applies (or asks). Name candidate: `/forage` (bringing data back to the den's user), pairing with `/burrow` for adding data.
- Install **every** skill into a den, both at `initialize_den()` and in the skill-update function. gopheR's `update_den_skills()` copied only `fill-bundle.md`, so the newer skills never reached dens.
- The README should list all the skills.
- **Stamp installed skills with the gopherDen version** (e.g. a first-line comment), so it's clear which version a den's skills came from and whether `install_den_skills()` should be rerun.
- **Development den.** Once `initialize_den()` exists, make a den outside the repo (e.g. the Dropbox refactor folder) whose `.claude/commands/` symlinks to this repo's `inst/skills/*.md`, for trying skill edits against a real den.

---

### Agent runs the ingest

In gopheR, `/fill-bundle` stops at a validated draft and hands off to the user to ingest. Add a hands-off mode where, after the user approves the draft, the agent runs the real ingest itself (`ingest_stash()`). R must still be installed; the user just no longer runs code by hand. Backups and transaction safety stay the safety net.

- Relies on ingest having no interactive prompts and no spec changes (DESIGN.md phase 3), so an agent-run ingest either succeeds or fails cleanly with a report
- The agent must ingest exactly the stash the user approved

---

### Python implementation

*Deferred* (DESIGN.md section 5). If people who don't use R need to write to dens, the first candidate is a small native Python version of the outer code (most likely for building stashes on HPC), running the same SQL in the den and the same test fixtures. Not a Python front end that calls R. Reading a den from Python needs nothing: it's SQLite. A short "using a den from Python" README section covers that.

---

## gopherDen — Amplicon

### Amplicon redesign

The amplicon functions are ported more or less as is during the rebuild (DESIGN.md phase 7). Later: bring the ASV tables under the rules, or give amplicon data its own stash type. Design notes from gopheR are in its `AMPLICON_PLANNING.md`.

---

### `merge_abundances(primer_set_id, cluster_type, workflow_id = NULL)`

Next amplicon function once the port is done. (Core amplicon ingest validated on real data 2026-06-17.)

**What it does:**
1. Find all `amplicon` objects with `object_subtype == primer_set_id`
2. For each amplicon, locate its abundance matrix TSV via `object_file(file_role = "abundance_matrix")`
3. Read each TSV; remap local ASV labels → `asv_id` via `amplicon_asv`
4. Join `asv_id` → `cluster_id` via `asv_cluster` for the given `cluster_type` (most recent workflow if `workflow_id = NULL`)
5. Sum abundance across ASVs that collapsed into the same cluster
6. Outer-join all study matrices on sample columns
7. Return merged tibble: rows = cluster_ids, columns = all sample readset IDs

**Dependencies that must work first:**
- `read_amplicon()` must have populated `amplicon_asv` with correct label → asv_id mappings
- `read_clustering()` must have populated `asv_cluster` with correct cluster assignments
- `workflow_file` must have valid paths to abundance TSVs that still exist on disk
- Sample column names in the TSVs must match readset object IDs (or `sample_map` was applied)

---

## Ecosystem

### Shared documentation

GopherScout's README and gopherDen's README should share the ecosystem framing (tagline, layer table, Key Concepts) and both point to this roadmap. Decide which sections are shared verbatim, mark them so they're easy to keep in sync, and update them together.

---

### Central lab database

*Deferred.* A central place with one master database, so anyone in the lab can browse the current data without keeping SQLite files on their own machine or wondering which version they have. Worth discussing with LaunchIT.

- One shared source of truth: a hosted master database or a regularly published snapshot
- GopherScout opens it read-only (builds on *Remote database access* below)
- Writes still go through gopherDen's validated ingest, by the people or agents allowed to make them

**Open questions:** live shared database vs. published snapshots? A read-only snapshot is small and mostly a GopherScout job; shared writes are much bigger, since SQLite on a network share handles concurrent writers badly (likely means a server database, authentication, and changes to ingest). How do dens and git history fit (does each project den feed the master, or does the master replace per-project dens)? If dens are merged, object ids must be unique across dens, which nothing enforces today (two projects could both have `S01`). Hosting, authentication and backups.

---

## GopherScout — UI / Features

### gopherDen support

- Open both gopheR dens (no `user_version`) and gopherDen dens during the transition; check `user_version` and refuse, or open read-only, on versions it doesn't recognize
- Open a den by choosing its folder: the database is always `den.sqlite` next to `den.yaml` (gopheR dens keep their own file names until migrated)
- Back up the way gopherDen does: before the first edit of a session (as now), copy `den.sqlite` to `archive/backups/den_<timestamp>.sqlite`. Today `backup_database` (`src-tauri/src/lib.rs`) writes `archive/dens/<name>_<unix seconds>.den`
- Render gopherDen validation reports (and possibly validate a stash dropped onto the window)
- Show insertion events (DESIGN.md 3.4): an object's (or result's, file's) event in the detail panel, with links to the event's files (stash, agent session log, scripts); possibly an Events tab listing every ingest, with row counts read from the `gopher_event_summary` view
- Show retired spec entries (`is_active = 0`, DESIGN.md 3.1) greyed out, with a toggle to retire or restore one

---

### Editable object and edge descriptions

Object and edge `description` are the place for free-text notes (DESIGN.md 3.5), but GopherScout barely shows them. For objects:

- **Always show it.** The detail panel shows Description only when it's non-empty (`renderObjectDetails`, `main.js` ~1421), so most objects have no visible field. Show it like Label, with "—" when empty.
- **Make it editable.** `update_object_field` (`src-tauri/src/db.rs`) only allows `label` and `created_by`. Allow `description`, with a multi-line editor.
- **Search it.** The Objects search (`filterObjects`) doesn't look at descriptions, so a note like "superseded" can't be found. Include it in the general search and as a `description:` field.
- **Mark objects that have notes** in the Objects table (an icon or a truncated column), so caveats are noticed without opening every object.

Edges get the same treatment once gopherDen dens have `edge.description`: shown and editable wherever an edge's details appear.

Depends on escaping database values in HTML (Known issues): free text with quotes or `<` breaks the current markup.

---

### Amplicon browsing

`amplicon` objects appear in the Objects tab and graph as first-class objects. What's missing is visibility into the amplicon-specific tables (`asv`, `amplicon_asv`, `asv_taxonomy`):

- **ASV count** on `amplicon` detail panel — query `amplicon_asv` for count of ASVs in this amplicon
- **Taxonomy summary** — top taxa from `asv_taxonomy` for a given `amplicon`, grouped by rank
- **Cross-amplicon ASV overlap** — shared global `asv_id`s between two `amplicon` objects

Scope and design TBD; deferred until the amplicon layer is stable across multiple datasets.

---

### Context menu / "send to" pattern

- Right-click a chart bar in Overview → "Send to Export" — resolves bar's category value into a filter token and navigates to Export with it pre-applied
- Extend to graph nodes (right-click → send all children to export) and detail panel relationship lists

---

### Canned views / `views` table

- Add a `views` table to the den schema — rows define named visualizations (scatter plot, grouped bar, summary card) with fields, axes, and filters; GopherScout reads and renders them dynamically
- Scatter plots as the first view type — completeness vs. contamination is the obvious first use case
- Taxonomy string parsing in `color_by` should be generic — GTDB, RDP, SILVA, UNITE all have different conventions; an `extract:` field in the view definition keeps this open

---

### Remote database access

"Open from URL" — fetches a SQLite from a GitHub raw URL, caches for the session, enforces read-only mode.
Enables sharing a master database publicly without giving write access. No gopherDen changes needed.

---

### Write mode (local databases only)

- Add/edit objects, workflows, results with validated forms; autocomplete against existing IDs and spec tables
- Auto-backup before writes; restore on transaction failure
- With gopherDen, the rules live in the den as triggers (DESIGN.md section 4), so write mode is protected for free: a write that breaks a rule is refused, with the rule's error. Fuller up-front checking in forms (e.g. offering only allowed edge types) reads the spec tables. A shared Rust core (DESIGN.md section 5, option B) is only needed for anything beyond that

---

### Chat / LLM

- Chat tab — natural language interface; LLM receives schema (object types, edge types, result keys from `get_all_specs`) + `agent_context` from `den.yaml` as system context; generates SQL SELECT and runs it automatically (read-only, no approval needed); results rendered in the export table
- "Send to Export" button on chat results feeds object IDs into the Export tab for download
- Handles cross-lineage queries that filter tokens can't express ("MAGs from samples that also have metabolomics data")
- API key stored in `~/Library/Application Support/GopherScout/config.yaml`, entered once in Settings tab
- Anthropic API called directly from JS via `fetch()`; no Rust proxy needed
- Complementary to the `/gather` skill: chat queries metadata, gather extracts file contents
- **Adding data from the agent tab.** For things GopherScout's forms can't do (an edge between two objects, a batch of results), the agent writes a small stash, GopherScout validates it against the den's rules and shows what will be added, and the user approves before it's ingested. Each becomes an insertion event (`source`: `gopherscout`) like any other ingest. Running the ingest without R depends on DESIGN.md section 10, item 8

---

### Settings tab

API keys, model selection, theme, default tab, table page size, backup location.

---

### Known issues & hardening (from 2026-12-01 code review, v0.11.2)

Found by reading the code; not all reproduced in the running app. File references are in the gopherscout repo.

**High priority**

- **Escape database values in HTML.** Labels, descriptions, paths, ids and result values are interpolated into `innerHTML` templates and `data-*`/`title` attributes without escaping (object/edge/people tables, detail panel, export table, legends, map popups). A quote in a value breaks the markup; a hostile `.den` can inject script. With `csp: null` and `withGlobalTauri: true`, injected script can call any Tauri command (`write_den_yaml`, `update_*`, `save_file`). Add an `esc()` helper, sanitize external-ID `url_pattern` schemes (`javascript:`), and set a real CSP. Becomes critical if "Remote database access" is built.
- **Null `created_by` breaks Objects search.** Inline edit can save NULL, then `obj.created_by.toLowerCase()` throws in `filterObjects` (`main.js` ~638, ~654) and the table stops filtering. The row also renders the text "null".
- **People dropdown can silently clear `created_by`.** The inline `<select>` only preselects an exact `person_id` match (`main.js` ~974-981); if the stored value doesn't match, or `get_people` failed, it defaults to "— none —" and Enter saves NULL. Add the current value as an option, skip the save when unchanged, and surface `get_people` errors.
- **Unreadable/invalid `den.yaml` is treated as an empty config.** `open_database` (`lib.rs` ~35-39) turns read and parse errors into `{}`; the next settings save (e.g. a zoom change) overwrites the user's file. Surface the error and refuse to write. `denSet` (`main.js` ~67-79) can also write a stub when the cache is null.

**Medium priority**

- **Set `busy_timeout` (~5 s) on every connection** (`db.rs` `Database::open`). With the default of 0, any read or write fails immediately with "database is locked" while R (or another process) holds a write lock.
- **Open read commands with `SQLITE_OPEN_READ_ONLY`.** Every command currently opens read-write with `CREATE`, so a moved/renamed den silently becomes a new 0-byte file, and `get_people` then panics on `columns[0]` (`db.rs` ~513).
- **Safer backups before inline edits.** `backup_database` is a plain `fs::copy` of the main file (misses `-wal` contents if WAL is on) and names files to the second, so two backups can collide. Use SQLite's backup API or `VACUUM INTO`, with sub-second or unique names.
- **Atomic `den.yaml` writes** (write temp file, then rename). Also preserves comments and key order, which the JSON round-trip currently drops. Serialize concurrent `write_den_yaml` calls.
- **Restrict path arguments** to `save_file`, `read_den_yaml`, `write_den_yaml` and `open_database` (e.g. only the open den's sibling `den.yaml`).
- **Detail panel races.** Rapid row clicks can leave the panel showing the wrong object (no request token in `showObjectDetails`/`showWorkflowDetails`/`showEdgeDetails`).
- **Reset state on Close Den / open another.** `selectedObjectId`/`EdgeKey`/`WorkflowId`, integrity results, Leaflet instances and specs persist across dens; `loadAllSpecs` swallows errors so the previous den's specs can stay.
- **Nullable columns read into non-Option Rust types** (`GopherResult.value`, `workflow_id`, `created_by`): one NULL row can make `get_objects`/`get_object_details` fail entirely.
- **Inline edit loads People incorrectly.** Editing `created_by` before opening the People tab sets `allPeopleLoaded` without building the table, leaving that tab with no headers or "+ Add Person".
- **Performance on large dens.** Debounce Objects search (rebuilds the whole tbody per keystroke); fix O(N²) integrity checks (`allObjects.some` inside filters, per-object BFS with `queue.shift`); stop recomputing export rows inside the sort comparator; fix `expandSetsForExport` (`includes` inside a filter).

**Low priority**

- Edit commands ignore the affected-row count, so editing a nonexistent id reports success.
- Double-submit on inline edit (Enter then ✓, or Enter twice); the input isn't disabled while saving.
- TSV export only quotes values containing a tab; newlines and `"` corrupt the file.
- `querySelector` built from raw ids throws for ids containing `"` or `\`, so the row click does nothing.
- Leaflet mini-map is not destroyed when navigating from a mapped object to an unmapped one.
- Edge description lookup in `get_edge_details` ignores parent/child types (`LIMIT 1` by `edge_type`), unlike `get_all_specs`.
- Table view and detail view pick the "latest" result differently (`workflow.created_at` + INNER JOIN vs `workflow_date` + LEFT JOIN) and can disagree.
- `validate_gopher_schema` checks table names only; `result_table` silently falls back to `result`. (Superseded by the `user_version` check under *gopherDen support*.)
- `loadDatabase` updates globals before `loadAllResults`/`loadAllFiles`, so a failure leaves the UI half-loaded.
- Version numbers drift: only `tauri.conf.json` is bumped per release; `package.json` (0.9.6) and `Cargo.toml` (0.2.0) show in build logs. Consider making `Cargo.toml` the single source.
- `.app` bundle identifier (`com.gopherscout.app`) ends in `.app`; Tauri warns about it.

---

### GitHub Actions build pipeline

Automated cross-platform builds (macOS DMG, Windows MSI/EXE, Linux AppImage) triggered on version tags.
See `.github/workflows/` once wired up.

---

### Long-shot / future

- Mobile read-only app — Tauri supports iOS/Android
