# gopherDen

**Build and validate gopher dens: self-describing provenance databases for environmental research**

gopherDen is an R package for building *dens*: SQLite databases that track bioinformatics objects (samples, assemblies, genomes, etc.), the workflows that produced them, and the results attached to them. A den carries its own structure, vocabulary and rules, so anyone can read or check it from any language.

> **Status: under development.** gopherDen is the rebuild of [gopheR](https://github.com/jeffkimbrel/gopheR)'s data input and validation; gopheR v0.9 is frozen. The design is in [DESIGN.md](DESIGN.md) and open work in [ROADMAP.md](ROADMAP.md). Until gopherDen can ingest data, use gopheR.

| Layer | Tool | Role |
|---|---|---|
| 1 | **gopherDen** (this package) | Create dens, validate and ingest stashes |
| 2 | **Den** | Project folder (git repo) holding the database, `den.sqlite` |
| 3 | **[GopherScout](https://github.com/jeffkimbrel/gopherscout)** | Desktop app for browsing dens (no R required) |

---

## Installation

```r
# install.packages("pak")
pak::pak("jeffkimbrel/gopherDen")
```

---

## Key Concepts

- **Objects** — your datasets (samples, readsets, assemblies, genomes, etc.)
- **Edges** — directed relationships between objects (`assembled_from`, `binned_from`, etc.); read as "child is edge_type parent" (e.g. "MAG is binned_from assembly")
- **Results** — append-only key/value measurements (`completeness`, `taxonomy`, `pH`, etc.) with units
- **Workflows** — the processes that produced objects or results
- **Den** — a project folder (git repo and RStudio project) holding the database, `den.sqlite`; `den.yaml` travels with it and stores display settings and agent context

The table structure is the same in every den. The *values* — object types, edge types, result keys, file roles — are defined per project in spec tables, making dens domain-agnostic. The rules (for example, "an edge must match a row in `edge_spec`") are stored in the den itself as triggers, so they apply whichever tool writes to it; gopherDen checks a stash against them before ingesting and reports every problem at once. See [DATA_MODEL.md](DATA_MODEL.md) for the tables and conventions, and [DESIGN.md](DESIGN.md) for how validation works.

---

## Using a den without R

A den's database is an ordinary SQLite file, `den.sqlite`, so reading one needs no R. From Python:

```python
import sqlite3
import pandas as pd

con = sqlite3.connect("my_project/den.sqlite")
genomes = pd.read_sql("SELECT object_id, label FROM object WHERE object_type = 'genome'", con)
```

Adding data to a den goes through gopherDen's validated ingest in R.
