-- gopherDen schema, version 1
--
-- The full structure of a new den. Running this file against an empty SQLite
-- database gives a den at schema version 1. Spec tables are created empty: the
-- vocabulary (object types, edge types, result keys, file roles) differs per den
-- and is not part of the schema.
--
-- Based on the gopheR v0.9 dens (demo den and starter den), plus:
--   * insertion_event and insertion_event_file (DESIGN.md 3.4)
--   * an event_id column, last in the table, on every data table a stash
--     writes to (not people, which is reference information)
--   * is_active on every spec table, not only object_subtype (DESIGN.md 3.1)
--
-- Triggers are added with the rules (rules.sql, BUILD.md step 4), not here.
-- The one view here, gopher_event_summary, is a convenience, not a rule.
--
-- Foreign keys are enforced only on connections that run PRAGMA foreign_keys = ON.

PRAGMA user_version = 1;

-- ---------------------------------------------------------------------------
-- People
-- ---------------------------------------------------------------------------

-- Reference information, not data: no event_id, so a person (e.g. a PI with
-- no data of their own) can be added at any time. A stash's new people are
-- inserted before its insertion_event row, which names one of them.
CREATE TABLE people (
  person_id            TEXT    PRIMARY KEY,
  full_name            TEXT,
  email                TEXT,
  is_active            INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at           TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  successor_person_id  TEXT,
  FOREIGN KEY (successor_person_id) REFERENCES people(person_id)
);
CREATE INDEX idx_people_successor ON people(successor_person_id);

-- ---------------------------------------------------------------------------
-- Insertion events
-- ---------------------------------------------------------------------------

-- One row per insertion event: everything added to the den in one go. kind:
--   'stash'    a normal ingest
--   'demo'     the demo data (event_id 0 by convention)
--   'legacy'   all rows of a den migrated from gopheR
--   'amplicon' rows added by the amplicon functions (read_amplicon(), ...)
--   'manual'   rows added by hand with SQL (e.g. through archive_change())
-- Row counts per event aren't stored: see the gopher_event_summary view.
CREATE TABLE insertion_event (
  event_id             INTEGER PRIMARY KEY AUTOINCREMENT,
  kind                 TEXT    NOT NULL DEFAULT 'stash'
                         CHECK (kind IN ('stash', 'demo', 'legacy', 'amplicon', 'manual')),
  inserted_at          TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  created_by           TEXT    NOT NULL,
  source               TEXT,
  notes                TEXT,
  stash_format         INTEGER,
  built_at             TEXT,
  spec_taken_at        TEXT,
  FOREIGN KEY (created_by) REFERENCES people(person_id)
);

-- Files that explain an event: the stash itself, agent session logs, decision
-- notes, scripts. Paths are relative to the den root.
CREATE TABLE insertion_event_file (
  event_file_id  INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id       INTEGER NOT NULL,
  role           TEXT    NOT NULL,
  path           TEXT    NOT NULL,
  UNIQUE (event_id, path),
  FOREIGN KEY (event_id) REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_insertion_event_file_event ON insertion_event_file(event_id);

-- ---------------------------------------------------------------------------
-- Spec tables: the den's vocabulary
-- ---------------------------------------------------------------------------

-- Every spec table has is_active. A retired entry (is_active = 0) stays for
-- the rows that already use it, but the rules (rules.sql) reject new rows that
-- use it, and stash snapshots leave it out. An entry nothing uses is deleted
-- instead.

CREATE TABLE object_type (
  object_type  TEXT PRIMARY KEY,
  description  TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
);

CREATE TABLE object_subtype (
  object_type     TEXT    NOT NULL,
  object_subtype  TEXT    NOT NULL DEFAULT '',
  description     TEXT,
  is_active       INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  PRIMARY KEY (object_type, object_subtype),
  FOREIGN KEY (object_type) REFERENCES object_type(object_type)
);

CREATE TABLE edge_spec (
  parent_type  TEXT NOT NULL,
  child_type   TEXT NOT NULL,
  edge_type    TEXT NOT NULL,
  description  TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  PRIMARY KEY (parent_type, child_type, edge_type),
  FOREIGN KEY (parent_type) REFERENCES object_type(object_type),
  FOREIGN KEY (child_type)  REFERENCES object_type(object_type)
);

CREATE TABLE object_result_spec (
  object_type  TEXT NOT NULL,
  key          TEXT NOT NULL,
  value_type   TEXT,
  description  TEXT,
  unit         TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  PRIMARY KEY (object_type, key),
  FOREIGN KEY (object_type) REFERENCES object_type(object_type)
);

CREATE TABLE edge_result_spec (
  edge_type    TEXT NOT NULL,
  key          TEXT NOT NULL,
  value_type   TEXT,
  description  TEXT,
  unit         TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  PRIMARY KEY (edge_type, key)
);

CREATE TABLE object_file_type_spec (
  object_type  TEXT NOT NULL,
  file_role    TEXT NOT NULL,
  description  TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  PRIMARY KEY (object_type, file_role),
  FOREIGN KEY (object_type) REFERENCES object_type(object_type)
);

CREATE TABLE workflow_file_type_spec (
  file_role    TEXT PRIMARY KEY,
  description  TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
);

CREATE TABLE external_db (
  db_name      TEXT PRIMARY KEY,
  label        TEXT,
  url_pattern  TEXT,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
);

-- ---------------------------------------------------------------------------
-- Workflows, objects, edges
-- ---------------------------------------------------------------------------

CREATE TABLE workflow (
  workflow_id    TEXT    PRIMARY KEY,
  description    TEXT,
  created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  created_by     TEXT,
  workflow_date  TEXT    CHECK (workflow_date IS NULL OR
                                workflow_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  event_id       INTEGER NOT NULL,
  FOREIGN KEY (created_by) REFERENCES people(person_id),
  FOREIGN KEY (event_id)   REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_workflow_event ON workflow(event_id);

CREATE TABLE object (
  object_id       TEXT    PRIMARY KEY,
  object_type     TEXT    NOT NULL,
  object_subtype  TEXT,
  label           TEXT,
  description     TEXT,
  created_at      TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  created_by      TEXT,
  event_id        INTEGER NOT NULL,
  FOREIGN KEY (created_by)  REFERENCES people(person_id),
  FOREIGN KEY (object_type) REFERENCES object_type(object_type),
  FOREIGN KEY (object_type, object_subtype)
    REFERENCES object_subtype(object_type, object_subtype),
  FOREIGN KEY (event_id)    REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_object_event ON object(event_id);

-- Read as "child IS edge_type OF parent". description: optional free text,
-- as on object.
CREATE TABLE edge (
  edge_id      INTEGER PRIMARY KEY AUTOINCREMENT,
  parent_id    TEXT    NOT NULL,
  child_id     TEXT    NOT NULL,
  edge_type    TEXT    NOT NULL,
  workflow_id  TEXT,
  description  TEXT,
  event_id     INTEGER NOT NULL,
  UNIQUE (parent_id, child_id, edge_type),
  FOREIGN KEY (parent_id)   REFERENCES object(object_id)     ON DELETE CASCADE,
  FOREIGN KEY (child_id)    REFERENCES object(object_id)     ON DELETE CASCADE,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id),
  FOREIGN KEY (event_id)    REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_edge_event ON edge(event_id);

-- ---------------------------------------------------------------------------
-- Results (append-only)
-- ---------------------------------------------------------------------------

CREATE TABLE object_result (
  result_id    INTEGER PRIMARY KEY AUTOINCREMENT,
  object_id    TEXT    NOT NULL,
  workflow_id  TEXT    NOT NULL,
  key          TEXT    NOT NULL,
  value        TEXT    NOT NULL,
  unit         TEXT,
  event_id     INTEGER NOT NULL,
  FOREIGN KEY (object_id)   REFERENCES object(object_id)     ON DELETE CASCADE,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id),
  FOREIGN KEY (event_id)    REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_object_result_event ON object_result(event_id);

CREATE TABLE edge_result (
  edge_result_id  INTEGER PRIMARY KEY AUTOINCREMENT,
  edge_id         INTEGER NOT NULL,
  workflow_id     TEXT    NOT NULL,
  key             TEXT    NOT NULL,
  value           TEXT    NOT NULL,
  unit            TEXT,
  event_id        INTEGER NOT NULL,
  FOREIGN KEY (edge_id)     REFERENCES edge(edge_id)         ON DELETE CASCADE,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id),
  FOREIGN KEY (event_id)    REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_edge_result_edge  ON edge_result(edge_id);
CREATE INDEX idx_edge_result_event ON edge_result(event_id);

-- ---------------------------------------------------------------------------
-- Files
-- ---------------------------------------------------------------------------

CREATE TABLE object_file (
  object_file_id  INTEGER PRIMARY KEY AUTOINCREMENT,
  object_id       TEXT    NOT NULL,
  file_role       TEXT    NOT NULL,
  file_path       TEXT    NOT NULL UNIQUE,
  file_format     TEXT,
  workflow_id     TEXT,
  checksum        TEXT,
  event_id        INTEGER NOT NULL,
  FOREIGN KEY (object_id)   REFERENCES object(object_id)     ON DELETE CASCADE,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id),
  FOREIGN KEY (event_id)    REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_object_file_event ON object_file(event_id);

CREATE TABLE workflow_file (
  workflow_file_id  INTEGER PRIMARY KEY AUTOINCREMENT,
  workflow_id       TEXT    NOT NULL,
  file_role         TEXT    NOT NULL,
  file_path         TEXT    NOT NULL UNIQUE,
  file_format       TEXT,
  checksum          TEXT,
  event_id          INTEGER NOT NULL,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id),
  FOREIGN KEY (event_id)    REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_workflow_file_workflow ON workflow_file(workflow_id);
CREATE INDEX idx_workflow_file_event    ON workflow_file(event_id);

-- ---------------------------------------------------------------------------
-- External ids
-- ---------------------------------------------------------------------------

CREATE TABLE external_id (
  object_id     TEXT    NOT NULL,
  db_name       TEXT    NOT NULL,
  accession_id  TEXT    NOT NULL,
  event_id      INTEGER NOT NULL,
  PRIMARY KEY (object_id, db_name),
  FOREIGN KEY (object_id) REFERENCES object(object_id),
  FOREIGN KEY (db_name)   REFERENCES external_db(db_name),
  FOREIGN KEY (event_id)  REFERENCES insertion_event(event_id)
);
CREATE INDEX idx_external_id_event ON external_id(event_id);

-- ---------------------------------------------------------------------------
-- Amplicon tables (carried over from gopheR unchanged; no event_id)
-- ---------------------------------------------------------------------------

CREATE TABLE primer_set (
  primer_set_id   TEXT PRIMARY KEY,
  marker          TEXT NOT NULL,
  region          TEXT,
  forward_primer  TEXT NOT NULL,
  reverse_primer  TEXT NOT NULL,
  fwd_name        TEXT,
  rev_name        TEXT,
  reference_type  TEXT,
  reference_id    TEXT,
  target_notes    TEXT
);
CREATE INDEX idx_primer_set_marker_region ON primer_set(marker, region);

CREATE TABLE asv (
  asv_id         TEXT PRIMARY KEY,
  sequence       TEXT NOT NULL,
  primer_set_id  TEXT,
  FOREIGN KEY (primer_set_id) REFERENCES primer_set(primer_set_id)
);

CREATE TABLE amplicon_asv (
  amplicon_object_id  TEXT NOT NULL,
  asv_label           TEXT NOT NULL,
  asv_id              TEXT NOT NULL,
  PRIMARY KEY (amplicon_object_id, asv_label),
  UNIQUE (amplicon_object_id, asv_id),
  FOREIGN KEY (amplicon_object_id) REFERENCES object(object_id) ON DELETE CASCADE,
  FOREIGN KEY (asv_id)             REFERENCES asv(asv_id)       ON DELETE CASCADE
);

CREATE TABLE asv_taxonomy (
  asv_id       TEXT NOT NULL,
  workflow_id  TEXT NOT NULL,
  taxonomy     TEXT NOT NULL,
  PRIMARY KEY (asv_id, workflow_id),
  FOREIGN KEY (asv_id)      REFERENCES asv(asv_id)           ON DELETE CASCADE,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id)
);

CREATE TABLE asv_cluster (
  asv_id             TEXT    NOT NULL,
  cluster_type       TEXT    NOT NULL,
  cluster_id         TEXT    NOT NULL,
  workflow_id        TEXT    NOT NULL,
  is_representative  INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (asv_id, cluster_type, workflow_id),
  FOREIGN KEY (asv_id)      REFERENCES asv(asv_id)           ON DELETE CASCADE,
  FOREIGN KEY (workflow_id) REFERENCES workflow(workflow_id)
);
CREATE INDEX idx_asv_cluster_cluster ON asv_cluster(cluster_type, cluster_id);

-- ---------------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------------

-- How many rows each insertion event added to each table, counted live from
-- the event_id columns, so the numbers are always current.
CREATE VIEW gopher_event_summary AS
SELECT
  e.event_id,
  e.kind,
  e.inserted_at,
  e.created_by,
  e.source,
  (SELECT COUNT(*) FROM workflow      t WHERE t.event_id = e.event_id) AS n_workflow,
  (SELECT COUNT(*) FROM object        t WHERE t.event_id = e.event_id) AS n_object,
  (SELECT COUNT(*) FROM edge          t WHERE t.event_id = e.event_id) AS n_edge,
  (SELECT COUNT(*) FROM object_result t WHERE t.event_id = e.event_id) AS n_object_result,
  (SELECT COUNT(*) FROM edge_result   t WHERE t.event_id = e.event_id) AS n_edge_result,
  (SELECT COUNT(*) FROM object_file   t WHERE t.event_id = e.event_id) AS n_object_file,
  (SELECT COUNT(*) FROM workflow_file t WHERE t.event_id = e.event_id) AS n_workflow_file,
  (SELECT COUNT(*) FROM external_id   t WHERE t.event_id = e.event_id) AS n_external_id
FROM insertion_event e;
