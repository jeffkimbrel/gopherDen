# gopherDen — Data Model

The structure of a gopher den: what's in it, how the parts relate, and the conventions for modeling data. This model carried over unchanged from gopheR and is **locked**; the rebuild (see [DESIGN.md](DESIGN.md)) changes how data gets in and how it's validated, not what's stored.

[`inst/sql/schema.sql`](inst/sql/schema.sql) is the authoritative definition of the tables; this file explains them and how to use them. It supersedes gopheR's DETAILS.md.

---

## 1. Concepts

- **Object:** any tracked thing, physical or digital: a study, site, sample, readset, assembly, genome, set. Identified by a unique string `object_id`.
- **Edge:** a directed relationship between two objects (`assembled_from`, `binned_from`, `member_of`, ...), optionally attributed to the workflow that created it.
- **Workflow:** a process (sampling, sequencing, an assembly run, a CheckM run) that produced objects, edges, results or files.
- **Result:** a key/value measurement attached to an object (`object_result`) or an edge (`edge_result`), always attributed to a workflow. Append-only.
- **File:** a pointer to data on disk, attached to an object (`object_file`) or a workflow (`workflow_file`), with a role and optional checksum.
- **Person:** someone who created objects or workflows (attribution).
- **Spec tables:** the den's vocabulary: which object types, subtypes, edge types, result keys and file roles exist. Per project.
- **Den:** a project folder (a git repo and RStudio project) holding the database `den.sqlite`, `den.yaml`, and an `archive/` folder. "The den" always means the folder.

**Fixed structure, per-project vocabulary.** Table and column names are the same in every den. The *values* (object types, edge types, result keys, file roles) live in the spec tables and differ per den. This is what makes dens domain-agnostic, and what lets GopherScout display any den without built-in knowledge: it reads the spec tables.

---

## 2. Tables

### Core tables

| Table | Key | Purpose |
|---|---|---|
| `object` | `object_id` (text) | Every tracked dataset or entity |
| `edge` | `edge_id` (integer); unique `(parent_id, child_id, edge_type)` | Directed relationships between objects |
| `workflow` | `workflow_id` (text) | Processes that produced objects, edges, results or files |
| `object_result` | `result_id` (integer) | Key/value measurements on objects |
| `edge_result` | `edge_result_id` (integer) | Key/value measurements on edges |
| `object_file` | `object_file_id` (integer); unique `file_path` | Files attached to objects |
| `workflow_file` | `workflow_file_id` (integer); unique `file_path` | Files attached to workflows |
| `people` | `person_id` (text) | People, for attribution |
| `external_db` | `db_name` | External databases (SRA, BioSample, PATRIC, NMDC, JGI, GOLD, GenBank, ...) with a `url_pattern` for links |
| `external_id` | `(object_id, db_name)` | An object's accession in an external database |

### Spec tables (the vocabulary)

| Table | Key | Defines |
|---|---|---|
| `object_type` | `object_type` | Valid object types, with description |
| `object_subtype` | `(object_type, object_subtype)` | Valid subtypes per type; `object_subtype` defaults to `''` |
| `edge_spec` | `(parent_type, child_type, edge_type)` | Which edge types are allowed between which object types |
| `object_result_spec` | `(object_type, key)` | Result keys allowed per object type, with `value_type`, `unit`, `description` |
| `edge_result_spec` | `(edge_type, key)` | Result keys allowed per edge type, with `value_type`, `unit`, `description` |
| `object_file_type_spec` | `(object_type, file_role)` | File roles allowed per object type |
| `workflow_file_type_spec` | `file_role` | File roles allowed on workflows |

Every spec table (and `external_db`) has an `is_active` flag (default 1). An entry that data already uses can't be deleted; setting `is_active = 0` retires it instead: existing rows keep it, new rows can't use it, and stash snapshots leave it out.

### Amplicon tables

Carried over unchanged; ingest functions are ported from gopheR (DESIGN.md phase 8). Design background is in gopheR's `AMPLICON_PLANNING.md`.

| Table | Key | Purpose |
|---|---|---|
| `primer_set` | `primer_set_id` | Primer pairs: marker, region, forward/reverse primers, reference |
| `asv` | `asv_id` | Global ASV sequences, with `primer_set_id` |
| `amplicon_asv` | `(amplicon_object_id, asv_label)` | Maps an amplicon object's local ASV labels to global `asv_id`s |
| `asv_taxonomy` | `(asv_id, workflow_id)` | Taxonomy assignments per ASV, per classification workflow |
| `asv_cluster` | `(asv_id, cluster_type, workflow_id)` | ASV → cluster assignments per clustering run, with `is_representative` |

### Key columns

**`object`**

| Column | Notes |
|---|---|
| `object_id` | Unique string id (e.g. `ARW_S01`, `mARW1_001`) |
| `object_type` | Must exist in `object_type` |
| `object_subtype` | `(object_type, object_subtype)` must exist in `object_subtype` |
| `label` | Short display name (e.g. `MSM4 (Porphyrobacter)`) |
| `description` | Optional free text of any length: what the object is, plus notes and caveats ("superseded by POND_RS1b, which had more reads"). Edited in place. Don't repeat the label here or store values that belong in results |
| `created_at` | Set automatically (UTC timestamp) |
| `created_by` | FK to `people` |

There is no `study_id` column: an object's study is found by following edges up to a `study` object.

**`edge`**

| Column | Notes |
|---|---|
| `child_id` | The object the relationship describes (see edge direction, below) |
| `parent_id` | The object it relates to |
| `edge_type` | `(parent's type, child's type, edge_type)` must exist in `edge_spec` |
| `workflow_id` | Optional: the workflow that established the relationship |
| `description` | Optional free text: notes about this relationship. Edited in place |

**`workflow`**

| Column | Notes |
|---|---|
| `workflow_id` | Unique string id (e.g. `megahit_ARW1_2025-03`) |
| `description` | What was run |
| `workflow_date` | `YYYY-MM-DD` (enforced by a CHECK constraint) |
| `created_at`, `created_by` | Automatic timestamp; FK to `people` |

**`object_result` / `edge_result`**

| Column | Notes |
|---|---|
| `object_id` / `edge_id` | What the measurement is about |
| `workflow_id` | Required: the workflow that produced the value |
| `key` | Measurement name, allowed by the matching spec table; no units in the name |
| `value` | Always text; cast using the spec's `value_type` (`text`, `real`, `integer`) |
| `unit` | Filled from the spec's `unit` at ingestion unless the incoming row supplies one |

**`object_file` / `workflow_file`**

| Column | Notes |
|---|---|
| `object_id` / `workflow_id` | What the file belongs to |
| `file_role` | Allowed by `object_file_type_spec` / `workflow_file_type_spec` |
| `file_path` | Unique across the table; may be on a remote system (HPC, server) |
| `file_format` | Optional; `directory` marks a folder (no single-file checksum) |
| `checksum` | Optional; computed where the file lives |
| `workflow_id` | (`object_file` only) optional: the workflow that produced the file |

**`people`**: `person_id`, `full_name`, `email`, `is_active`, `created_at`, `successor_person_id` (who takes over when someone leaves).

### Insertion events (new in gopherDen)

The one addition to the gopheR model, decided in DESIGN.md 3.4 (names are placeholders): an `insertion_event` table with one row per ingest, an `insertion_event_file` table linking each event to the files that explain it (stash JSON, agent session log, scripts; paths relative to the den root), and an `event_id` column on every data table a stash writes to (not `people`: a person is reference information and can exist without any event). Each event has a `kind`: `stash`, `demo`, `legacy`, `amplicon` or `manual`. Rows from dens migrated from gopheR belong to one initial legacy event. The `gopher_event_summary` view counts how many rows each event added to each table.

---

## 3. Conventions

### Edge direction: child IS edge_type OF parent

Every edge reads as a sentence from child to parent:

- "assembly is `assembled_from` readset"
- "MAG is `binned_from` assembly"
- "readset is `mapped_to` MAG"
- "MAG is `member_of` set"

Provenance traversal follows `parent_id` from a leaf (e.g. a MAG) toward the root (a study). `edge_spec` records the expected parent and child types for each edge type.

### Sets are for display, not provenance

Objects of type `set` group related objects (e.g. all MAGs from a site), connected with `member_of` edges.

- Members get their provenance from their own edges, not from the set
- Sets are excluded from "every object traces to a study" integrity checks
- Data about individual members belongs on their own edges or results; it can't be collapsed onto the set
- GopherScout's export replaces a set with its members

### Results are append-only

Results are never updated in place. Re-running an analysis (new CheckM database, new GTDB release) adds new rows attributed to a new workflow; the old values stay, so the den records what was believed at each point in time. "Latest" is a query-time choice, not a stored state.

### No units in result key names

Units go in the spec's `unit` column, not in the key: `key = 'temperature'`, `unit = '°C'`, never `temperature_c`. Key names then stay stable if conventions change.

### Unit auto-population

At ingestion, each result row gets its unit from the spec (`object_result_spec` by `(object_type, key)`; `edge_result_spec` by `key`), unless the incoming row already has one. Rows are then self-contained: readers don't need to join the spec to display units. (Whether an incoming unit may differ from the spec is the open "unit enforcement" question in DESIGN.md.)

### Results vs. files

- **`object_result`:** small values you want to filter and query on (completeness, pH, a taxonomy string), stored in the den, with history.
- **`object_file`:** large data you don't want in the den (FASTA, FASTQ, annotation tables), stored as a path, role and checksum. The den stays small; heavy data stays on disk.

### Spec changes are their own step

Ingesting data never adds spec entries. A stash that uses an unknown type, key or role fails validation, and the spec is updated separately (DESIGN.md, *Decided*). This differs from gopheR, which offered to add result keys and file roles interactively during ingest.

### `den.yaml`

A YAML file at the top of the den folder, next to `den.sqlite`, holding the project name, GopherScout display settings and `agent_context` (a plain-English description of the project that agents read). Preferences, not rules. GopherScout reads and writes it; it travels with the den in git.

### Den folder

```
my_project/
├── den.sqlite             ← the database (always this name)
├── den.yaml               ← project config and agent context
├── my_project.Rproj
├── .claude/commands/      ← den skills (/query-den, /fetch, /gather, ...)
└── archive/
    ├── backups/           ← database backups before each ingest (den_<timestamp>.sqlite)
    └── ...                ← archived stashes, agent session files
```

---

## 4. Modeling guidance

Condensed from gopheR's EXAMPLES.md.

### Capture what's stable; let workflows carry the rest

*Scenario:* MetaWRAP on 5 readsets: one coassembly, three binners, refined bins, only MiMAG medium-quality or better MAGs kept, CheckM2 for quality.

- **Objects:** the coassembly and the kept MAGs. Not the intermediate bins from each binner, and not the MAGs that failed filtering. Those are working material, findable through a `workflow_file` pointing to the MetaWRAP output directory. A rejected bin can be added later if it's rescued.
- **Workflows:** one per distinct step (coassembly, binning, CheckM2), so each edge, result and file is attributed to the step that produced it.
- **Edges:** assembly `assembled_from` each readset (attributed to the coassembly workflow); each MAG `binned_from` the assembly (attributed to the binning workflow).
- **Results:** completeness, contamination and a MiMAG quality call on each MAG, attributed to the CheckM2 workflow.

**Quality is a result, not a subtype.** Quality assessments change when tools and databases are updated. As results they keep their history; baked into `object_subtype` (e.g. `MAG_MQ`) they'd require editing the object and lose the history.

### How much to store: edges carry the data

*Scenario:* 5 readsets each mapped against a collection of 75 MAGs with CoverM.

- **Provenance only:** a `set` object for the MAG collection (75 `member_of` edges), one `mapped_to` edge from each readset to the set, and the CoverM output as a `workflow_file`. About 85 rows; per-MAG coverage stays in the TSV.
- **Full per-MAG data:** a `mapped_to` edge from every readset to every MAG (375 edges), with coverage values as `edge_result` rows (raw numbers, a presence call, or both; a presence call is attributed to the detection workflow, not the mapping workflow). Queryable in the den and in GopherScout; must be generated programmatically.

Both keep provenance intact. Choose by whether the per-MAG numbers need to be queryable in the den.

### When there are too many rows to write by hand

Bulk tool outputs (coverage tables, taxonomy tables, assembly stats) should be turned into stash rows by a script or an agent, not typed. Human-scale additions are the exception.
