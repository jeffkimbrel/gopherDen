# Stash format, version 1

A **stash** is a JSON file holding new data to add to a gopher den in one ingest: people, workflows, objects, edges, results, files and external ids. It is the successor to gopheR's Excel bundle. Ingesting a stash creates one insertion event in the den.

This document is the reference for anyone (or any agent) writing a stash. The reasoning behind the format is in gopherDen's DESIGN.md, sections 3.2 and 3.4. A small complete example is in `example.stash.json` next to this file: it uses every table, and its `spec` is a trimmed copy of the `microbial` template's vocabulary. It's written as a den's first stash: it adds everything it refers to, including the person who built it.

**A stash only adds data.** It never changes the den's spec (object types, edge types, result keys, file roles), and version 1 can't edit or remove existing rows.

---

## How a stash is made and used

1. `new_stash(den, path)` writes a starter stash: the envelope (with `created_by`), the `spec` snapshot and `existing.people` filled in, every table empty. With `existing = TRUE` it also lists the den's existing workflows and objects.
2. A person, script or agent fills in the tables.
3. `validate_stash(den, path)` checks it against the den and reports every problem at once.
4. The person who'll ingest it reads the validation report and the notes that explain the stash (an agent's decision notes, listed in `files`).
5. `ingest_stash(den, path)` validates again, backs up the den, inserts everything in one transaction, records the insertion event and copies the stash, with the files it lists, into a folder of its own in the den: `archive/stashes/<YYYY-MM-DD_HHMM>_<stash name>/`.

**File name:** `<something descriptive>.stash.json`, e.g. `arw_mags_checkm2.stash.json`. UTF-8.

---

## Top level

```json
{
  "gopher_stash": 1,
  "created_by": "jdoe",
  "built_at": "2026-12-03T15:20:00Z",
  "source": "burrow",
  "notes": "Pond study: samples, assembly, MAGs and CheckM2 quality",
  "files": [ ... ],
  "spec": { ... },
  "existing": { ... },
  "people": [], "workflow": [], "object": [], "edge": [],
  "object_result": [], "edge_result": [],
  "object_file": [], "workflow_file": [], "external_id": []
}
```

| Field | Required | Type | Meaning |
|---|---|---|---|
| `gopher_stash` | yes | integer | Format version. `1` for this document. |
| `created_by` | yes | string | `person_id` of whoever built the stash. Must exist in the den's `people` (or be added in this stash's `people` table). Also the default `created_by` for objects and workflows that don't set their own. |
| `built_at` | yes | string | When the stash was built, ISO 8601: a date (`2026-12-03`), or a date and time with an optional time zone (`2026-12-03T15:20`, `2026-12-03T15:20:00Z`, `2026-12-03T08:20:00-07:00`). |
| `source` | no | string | What built it: `burrow` (the agent), `script`, `manual`, ... |
| `notes` | no | string | Free text: what this stash adds and why. |
| `files` | no | array | Files that explain how the stash came about (see below). |
| `spec` | no | object | Snapshot of the den's vocabulary (see below). Informational only. |
| `existing` | no | object | Read-only context about records already in the den (see below). |
| *tables* | no | arrays | Rows to insert. A missing table is the same as an empty one. |

Unknown top-level fields are an error, so typos don't go unnoticed.

---

## `files`

Paths to the things that explain this stash: the agent's session log, decision notes, scripts that generated rows. Keep free text such as decision notes in its own file (Markdown is fine) and list it here, rather than putting it in the JSON. At ingest each file is copied into the ingest's folder next to the stash, and the copies become the insertion event's linked files, so they stay with the den wherever they were written.

```json
"files": [
  { "role": "session_log", "path": "archive/agent/2026-12-03_1520/session_log.md" },
  { "role": "decisions",   "path": "archive/agent/2026-12-03_1520/decisions.md" },
  { "role": "script",      "path": "archive/agent/2026-12-03_1520/build_stash.R" }
]
```

| Field | Required | Meaning |
|---|---|---|
| `role` | yes | `session_log`, `decisions`, `script`, or another short word |
| `path` | yes | Relative to the den root, or absolute. The file must exist; its name must differ from the other listed files' (they're copied into one folder) |

The stash file itself doesn't need listing; ingest copies and records it.

---

## `spec`

A snapshot of the den's spec tables when the stash was started, so the person or agent filling it in can see every allowed value and what it means. Retired entries (ones the den keeps for old data but no longer accepts) are left out. Written by `new_stash()`; don't edit it.

**It is never enforced.** Validation always uses the den's own spec tables. It does compare the snapshot with them: a difference (an old snapshot, or one edited by hand) is a warning when the stash's data passes, and an error, reported next to the data's problems, when it doesn't.

A stash may leave `spec` out (a script building one has no need of it); then nothing is compared.

```json
"spec": {
  "schema_version": 1,
  "taken_at": "2026-12-03T15:19:00Z",
  "object_type":             [ { "object_type": "genome", "description": "A genome or MAG", "subtypes": [ { "object_subtype": "MAG", "description": "Metagenome-assembled genome" } ] } ],
  "edge_spec":               [ { "parent_type": "assembly", "child_type": "genome", "edge_type": "binned_from", "description": "Genome binned from an assembly" } ],
  "object_result_spec":      [ { "object_type": "genome", "key": "completeness", "value_type": "real", "unit": "%", "description": "CheckM2 completeness" } ],
  "edge_result_spec":        [ { "edge_type": "mapped_to", "key": "mean_coverage", "value_type": "real", "unit": null, "description": "Mean read depth" } ],
  "object_file_type_spec":   [ { "object_type": "genome", "file_role": "genome_fasta", "description": "Nucleotide FASTA of the genome" } ],
  "workflow_file_type_spec": [ { "file_role": "checkm_output", "description": "CheckM2 quality report" } ],
  "external_db":             [ { "db_name": "BioSample", "label": "NCBI BioSample", "url_pattern": "https://www.ncbi.nlm.nih.gov/biosample/{accession_id}" } ]
}
```

What the entries mean for the tables below:
- An object's `object_type` must be listed in `object_type`; its `object_subtype`, if given, must be one of that type's `subtypes`.
- An edge's `edge_type` must be listed in `edge_spec` **for the parent's and child's object types**.
- A result's `key` must be listed in `object_result_spec` **for the object's type** (or `edge_result_spec` for the edge's type). `unit` is filled from here if the row has none. `value_type` says how to read `value`.
- A file's `file_role` must be listed in `object_file_type_spec` for the object's type (or `workflow_file_type_spec`).
- An external id's `db_name` must be listed in `external_db`.

If something you need isn't in the spec, the stash can't add it. Add it to the den's spec first, then refresh the stash's snapshot.

---

## `existing`

Records already in the den, for reference only. Optional: rows may refer to records in the den whether or not they're listed here. Ingest never inserts from here.

```json
"existing": {
  "people":   [ { "person_id": "jdoe", "full_name": "Jane Doe" } ],
  "workflow": [ { "workflow_id": "illumina_pond_2026-02", "description": "Illumina sequencing of pond samples", "workflow_date": "2026-02-10" } ],
  "object":   [ { "object_id": "POND_S01", "object_type": "sample", "label": "Pond 1 sample" } ]
}
```

- **`people` is always filled** by `new_stash()`. Use it to match names to existing `person_id`s ("jeff" in your notes may be `jeffk` in the den) instead of adding near-duplicate people.
- `workflow` and `object` are filled only when the stash was started with `existing = TRUE`. Otherwise check ids against the den directly.

---

## Tables

Each table is an array of rows; each row is a JSON object whose fields are that table's columns. Insertion order is fixed by gopherDen (the order below), not by the order in the file. Every row is new: nothing here may already exist in the den.

**Write values as strings.** Every field value should be a JSON string (or `null`), matching the den's text columns: `"94.2"`, not `94.2`. A string arrives exactly as written, while a JSON number can change on the way in (`2.50` becomes `2.5`; `0.1 + 0.2` written by a script becomes `0.30000000000000004`). Write numbers with sensible precision (`"0.152"`, not `"0.152000000000001"`).

A number (or `true`/`false`) where a string belongs is still accepted: it's turned into text and reported as a warning saying what was stored, so you can quote it if the exact form matters. A list or object where a single value belongs is an error. Whether a result's value suits its key (a number for a `real` key) is checked against the den's spec, not here.

**Missing or `null` means "no value".** Leave optional fields out rather than writing `""`.

Database-generated columns (`edge_id`, `result_id`, `created_at`, `event_id`, ...) are never written in a stash.

### `people`

| Field | Required | Notes |
|---|---|---|
| `person_id` | yes | Short unique id, e.g. `jdoe`. Check `existing.people` first. |
| `full_name` | no | |
| `email` | no | |
| `successor_person_id` | no | Who takes over this person's records when they leave |

### `workflow`

| Field | Required | Notes |
|---|---|---|
| `workflow_id` | yes | Unique, e.g. `megahit_pond_2026-03` |
| `description` | no | What was run: tool, version, parameters worth knowing |
| `workflow_date` | no | `YYYY-MM-DD` |
| `created_by` | no | Defaults to the envelope's `created_by` |

### `object`

| Field | Required | Notes |
|---|---|---|
| `object_id` | yes | Unique, e.g. `POND_S01`, `mPOND_001` |
| `object_type` | yes | From `spec.object_type` |
| `object_subtype` | no | One of the type's subtypes; leave out if none applies |
| `label` | no | Short display name |
| `description` | no | Free text: what the object is, plus any notes or caveats ("superseded by POND_RS1b, which had more reads"). Don't repeat the label |
| `created_by` | no | Defaults to the envelope's `created_by` |

### `edge`

Read as **"child IS edge_type OF parent"**: `{ "child_id": "mPOND_001", "edge_type": "binned_from", "parent_id": "POND_ASM" }` means "mPOND_001 is binned_from POND_ASM".

| Field | Required | Notes |
|---|---|---|
| `child_id` | yes | Existing object, or one in this stash |
| `edge_type` | yes | Allowed for the parent's and child's types by `spec.edge_spec` |
| `parent_id` | yes | Existing object, or one in this stash |
| `workflow_id` | no | Workflow that established the relationship |
| `description` | no | Free text: notes about this relationship |

### `object_result`

| Field | Required | Notes |
|---|---|---|
| `object_id` | yes | Existing object, or one in this stash |
| `workflow_id` | yes | Workflow that produced the value |
| `key` | yes | Allowed for the object's type by `spec.object_result_spec` |
| `value` | yes | String; must suit the key's `value_type` (`integer`, `real`, `text`) |
| `unit` | no | Leave out to use the spec's unit |

### `edge_result`

The edge is identified by its three parts, since it has no id until it's inserted. It may be an existing edge or one in this stash.

| Field | Required | Notes |
|---|---|---|
| `child_id`, `edge_type`, `parent_id` | yes | Identify the edge |
| `workflow_id` | yes | Workflow that produced the value |
| `key` | yes | Allowed for the edge type by `spec.edge_result_spec` |
| `value` | yes | String |
| `unit` | no | Leave out to use the spec's unit |

### `object_file`

| Field | Required | Notes |
|---|---|---|
| `object_id` | yes | Existing object, or one in this stash |
| `file_role` | yes | Allowed for the object's type by `spec.object_file_type_spec` |
| `file_path` | yes | Unique across the den; may be on another system (HPC, server) |
| `file_format` | no | `directory` for a folder |
| `workflow_id` | no | Workflow that produced the file |
| `checksum` | no | MD5, computed where the file lives |

### `workflow_file`

| Field | Required | Notes |
|---|---|---|
| `workflow_id` | yes | Existing workflow, or one in this stash |
| `file_role` | yes | From `spec.workflow_file_type_spec` |
| `file_path` | yes | Unique across the den |
| `file_format` | no | `directory` for a folder |
| `checksum` | no | MD5 |

### `external_id`

| Field | Required | Notes |
|---|---|---|
| `object_id` | yes | Existing object, or one in this stash |
| `db_name` | yes | From `spec.external_db` |
| `accession_id` | yes | The object's id in that database |

---

## What validation checks

`validate_stash()` reports every problem at once, each with the table, row number and field. It does this by trying to insert the whole stash into the den and then undoing it, so the den's own rules decide; a row that breaks two rules shows the first, and the second once the first is fixed. In short:

- **Structure:** required fields present, each value a single value (not a list or object), no unknown fields or tables, `workflow_date` is `YYYY-MM-DD`, `built_at` is ISO 8601, `gopher_stash` is a supported version.
- **Uniqueness:** ids not repeated within the stash and not already in the den; file paths unique.
- **References:** every id a row points to (objects, workflows, people, edges) exists in the den or earlier in this stash.
- **Spec:** types, subtypes, edge types, result keys, file roles and database names are allowed by the den's spec, for the right object or edge types.
- **Warnings** (don't block ingest): numbers written where strings belong; the den's spec differs from the snapshot (an error instead when the stash has other errors); file paths that can't be reached from this machine; checksums that don't match; values with implausibly many decimal places.

These rules live inside the den itself (triggers, keys and constraints), so data written any other way, skipping `validate_stash()`, still can't break them.
