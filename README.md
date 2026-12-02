# fast-catalog-warehouse
FAST Catalog Intelligence (FCI) is an analytical data warehouse built on Google BigQuery (`seis732-fast-catalog-project`, `US` multi-region) for Free Ad-Supported Streaming TV (FAST) and AVOD platforms. It evaluates audience consensus (`average_rating >= 6.8` and `num_votes >= 2,500`), release era retention, and multi-genre programming weights to eliminate dead-weight titles from studio licensing packages and optimize linear channel schedules.

---

## Architecture & Data Pipeline
- **Source:** Public IMDb datasets (`bigquery-public-data.imdb.title_basics` and `title_ratings`)
- **Raw Layer (`raw`):** Scoped catalog entities (`movie` and `tvSeries`) persisted verbatim without type mutations (`raw_imdb_title_basics`: 1,068,146 rows; `raw_imdb_title_ratings`: 1,729,742 rows).
- **Curated Layer (`curated`):**
  - `curated_titles_screened` (426,049 rows): One row per evaluated title version (1950–2025, non-adult), standardized with sentinel runtime imputation (`-1`), exact `NUMERIC` rating casting, and acquisition tier classification (`High-Yield Anchor`, `Mid-Tier Filler`, `Dead-Weight`).
  - `curated_title_genres` (710,159 rows): First Normal Form bridge table at one row per `(tconst, genre_name)` pair with unrounded fractional weighting (`1.0 / N`) to preserve exact additive runtime totals across genre rollups.
- **Serving Layer (`serving`):**
  - `era_genre_anchor_summary`: Analytical summary table at one row per `(release_decade, genre_name)` combination aggregating total evaluated titles, `High-Yield Anchor` counts, `Dead-Weight` counts, average anchor consensus rating, and non-duplicated linear programming hours (`weighted_anchor_hours`).

---

## Project Deliverables & Navigation

### Milestone P0: Feasibility & Source Selection
- **P0 Feasibility Document:** [docs/p0-feasibility.md](docs/p0-feasibility.md)
- **Feasibility SQL Profiling Scripts:** [sql/00_feasibility.sql](sql/00_feasibility.sql)
- **Summarized Profiling Evidence:** [evidence/00-feasibility-results.md](evidence/00-feasibility-results.md)

### Milestone P1: Dimensional Design & History Plan
- **P1 Dimensional Design Document:** [docs/p1-plan.md](docs/p1-plan.md)
- **Source Profiling & Diagnostic Scripts:** [sql/01_source_profile.sql](sql/01_source_profile.sql)

### Milestone P2: Ingestion, Curation & Acceptance Checks
- **P2 Build & Verification Note:** [docs/p2-build.md](docs/p2-build.md)
- **Raw Ingestion Script:** [sql/02_ingest.sql](sql/02_ingest.sql)
- **Curated Transformations Script:** [sql/03_curate.sql](sql/03_curate.sql)
- **Executable Acceptance Checks:** [sql/04_acceptance.sql](sql/04_acceptance.sql)

### Milestone P3: Serving, Reliability, Quality & Lineage
- **P3 Serving & Verification Note:** [docs/p3-serve.md](docs/p3-serve.md)
- **Serving Layer Build Script:** [sql/05_serve.sql](sql/05_serve.sql)
- **Upstream & Changed-Input Trace Checks:** [sql/06_p3_checks.sql](sql/06_p3_checks.sql)

---

## Execution Order
1. Run `sql/02_ingest.sql` to provision the `raw` and `curated` datasets and load scoped IMDb tables.
2. Run `sql/03_curate.sql` to build `curated_titles_screened` and `curated_title_genres`.
3. Run `sql/04_acceptance.sql` to verify grain uniqueness, screening tier boundaries, and zero-drift pre/post-join runtime reconciliation (`33,574,733` minutes).
4. Run `sql/05_serve.sql` to provision the `serving` dataset and build `serving.era_genre_anchor_summary`.
5. Run `sql/06_p3_checks.sql` to verify upstream anchor count parity (`1,036` 1990s Drama anchors) and validate isolated changed-input propagation and restoration.

---

## Access & Governance
- Public repository accessible for grading and evaluation.
- All local extracts, service account keys, and credentials are strictly excluded via `.gitignore`.
- *Information courtesy of IMDb (https://www.imdb.com). Used for non-commercial educational purposes.*