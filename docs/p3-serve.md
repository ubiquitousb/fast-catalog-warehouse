# P3 Build & Verification: Serving, Reliability, Quality & Lineage

**Project:** FAST Catalog Intelligence (FCI)  
**Deliverable:** Milestone P3  

---

## C2 History Status
- **Current C2 Rating:** Proficient / Advanced (Part 4 skipped per rubric; C2 entry for P3 is `N/A`).

---

## 1. Serving Output (`serving.era_genre_anchor_summary`)

- **BigQuery Object:** `seis732-fast-catalog-project.serving.era_genre_anchor_summary`
- **SQL Definition:** [`sql/05_serve.sql`](../sql/05_serve.sql)
- **Audience & Users:** Content Acquisition & Linear Programming Leads at Free Ad-Supported Streaming TV (FAST / AVOD) platforms who evaluate studio back-catalog licensing packages and schedule linear broadcast blocks.
- **Grain (What One Row Means):** One row represents one `release_decade` and `genre_name` combination (e.g., `1990s` + `Drama`), summarizing total evaluated catalog titles, `High-Yield Anchor` title counts, `Dead-Weight` title counts, average consensus rating among anchor titles, and non-duplicated linear programming hours (`weighted_anchor_hours`).
- **Attribution Notice:** *Information courtesy of IMDb (https://www.imdb.com). Used for non-commercial educational purposes.*

### Complete Pipeline Run Order (Source to Serving)
1. **Prerequisite:** Active GCP project (`seis732-fast-catalog-project`) with BigQuery enabled in the `US` multi-region.
2. **Step 1 — Ingestion ([`sql/02_ingest.sql`](../sql/02_ingest.sql)):** Provisions `raw` and `curated` datasets and persists scoped IMDb subsets (`raw.raw_imdb_title_basics` and `raw.raw_imdb_title_ratings`) using `CREATE OR REPLACE TABLE`.
3. **Step 2 — Curation ([`sql/03_curate.sql`](../sql/03_curate.sql)):** Builds `curated.curated_titles_screened` (one row per evaluated title entity, 1950–2025, non-adult) and `curated.curated_title_genres` (1NF bridge table with `1.0 / N` fractional weighting).
4. **Step 3 — Acceptance Checks ([`sql/04_acceptance.sql`](../sql/04_acceptance.sql)):** Validates Curated grain uniqueness (`426,049` rows), screening threshold boundaries, and zero-drift runtime reconciliation (`33,574,733` minutes).
5. **Step 4 — Serving Build ([`sql/05_serve.sql`](../sql/05_serve.sql)):** Provisions the `serving` dataset and builds `serving.era_genre_anchor_summary` from Curated tables.
6. **Step 5 — Reliability & Lineage Checks ([`sql/06_p3_checks.sql`](../sql/06_p3_checks.sql)):** Designed as a self-contained, top-to-bottom script that leaves production tables untouched:
   - **Part 2:** Runs the independent upstream raw-to-serving reconciliation query (`1,036` 1990s Drama anchors).
   - **Part 3 (Steps 3A–3F):** Copies `raw.raw_imdb_title_ratings` to `raw.raw_imdb_title_ratings_test`, updates `tt0105599` (*Tirangaa*) to `2,505` votes and rebuilds/inspects isolated `_test` Curated and Serving tables (`3C`–`3D-CHECK`), then automatically restores the original `2,480` votes from the untouched raw table and rebuilds/inspects the `_test` tables (`3E`–`3F-CHECK`) to confirm full baseline recovery.

---

## 2. Upstream Number Check & Extended Lineage Trace

### Upstream Reconciliation Check
- **Check Query:** [`sql/06_p3_checks.sql`](../sql/06_p3_checks.sql) (Part 2)
- **Target Metric:** `high_yield_anchor_count` for `release_decade = '1990s'` and `genre_name = 'Drama'`.
  - **Expected (Independent Raw Query):** `1,036`
  - **Observed (Serving Table):** `1,036`
  - **Difference:** `0` (Exact Match)
- **What This Comparison Checks:** Independently aggregates raw `title_basics` and `title_ratings` directly against the project scope (`movie`/`tvSeries`, 1990–1999, non-adult, `Drama`, `average_rating >= 6.8`, `num_votes >= 2500`). Exact parity confirms that decade bucketing (`FLOOR(release_year / 10) * 10`), multi-genre splitting (`SPLIT`/`UNNEST`), and `screening_tier` filtering neither drop nor duplicate qualifying titles across layers.

### Extended Field & Measure Trace (Source → Curated → Serving)
Extending the P2 trace of `average_rating` and its derived screening classification:
- **Source (`bigquery-public-data.imdb.title_ratings`):** `average_rating` (`FLOAT64`) and `num_votes` (`INT64`), persisted verbatim into `raw.raw_imdb_title_ratings`.
- **Curated (`curated.curated_titles_screened`):** Casts `average_rating` to `NUMERIC` and derives `screening_tier`:
  - `'High-Yield Anchor'` when `average_rating >= 6.8 AND num_votes >= 2500`.
- **Serving (`serving.era_genre_anchor_summary`):**
  - **Serving Columns:** `high_yield_anchor_count` and `avg_anchor_rating`.
  - **Curated Field / Rule Used:** `high_yield_anchor_count` counts Curated title rows where `screening_tier = 'High-Yield Anchor'` (`COUNTIF(s.screening_tier = 'High-Yield Anchor')`), joined to `curated.curated_title_genres` and grouped by `release_decade` and `genre_name`. `avg_anchor_rating` computes `ROUND(AVG(average_rating), 2)` across those same `'High-Yield Anchor'` rows (`7.44` for 1990s Drama).

---

## 3. Same-Input Rerun & Changed-Input Trace

### 1. Same-Input Rerun Verification
Re-executed the full pipeline (`sql/02_ingest.sql` through `sql/05_serve.sql`) with identical input data. All downstream row counts (`426,049` curated titles; `710,159` title-genre pairs) and Serving outputs (`1,036` anchors, `7.44` average rating, `883.1` weighted hours for 1990s Drama) matched the initial run identically. Because every pipeline step uses deterministic `CREATE OR REPLACE TABLE` statements, reruns are idempotent and never append duplicate rows.

### 2. Changed-Input Trace (Isolated Test Copy)
- **Check Query:** [`sql/06_p3_checks.sql`](../sql/06_p3_checks.sql) (Part 3, Steps `3A`–`3F-CHECK`)
- **Test Isolation Setup:** Copied `raw.raw_imdb_title_ratings` to `raw.raw_imdb_title_ratings_test` (`Step 3A`) and placed both the forward mutation (`Steps 3C–3D-CHECK`) and automated restoration (`Steps 3E–3F-CHECK`) sequentially inside `sql/06_p3_checks.sql`. Using dedicated `_test` downstream tables allows the check script to run cleanly top-to-bottom while leaving production scripts (`03_curate.sql` and `05_serve.sql`) untouched.
- **Modified Row:** `tconst = 'tt0105599'` (*Tirangaa*, 1993 Drama/Action/Crime, `average_rating = 6.9`), selected in `Step 3B` because its baseline vote count (`2,480`) sat just 20 votes below the `2,500`-vote anchor cutoff.

| Pipeline Stage & Object | Metric / Column | Before Update (Original) | After `UPDATE` (`num_votes = 2505`, `Step 3D`) | After Restore (`num_votes = 2480`, `Step 3F`) |
| :--- | :--- | :--- | :--- | :--- |
| **Raw Test** (`raw_imdb_title_ratings_test`) | `num_votes` | `2480` | `2505` | `2480` |
| **Curated Test** (`curated_titles_screened_test`) | `is_viable_candidate` | `false` | `true` | `false` |
| **Curated Test** (`curated_titles_screened_test`) | `screening_tier` | `Mid-Tier Filler` | `High-Yield Anchor` | `Mid-Tier Filler` |
| **Serving Test** (`era_genre_anchor_summary_test`, 1990s Drama) | `high_yield_anchor_count` | `1036` | `1037` | `1036` |
| **Serving Test** (`era_genre_anchor_summary_test`, 1990s Drama) | `weighted_anchor_hours` | `883.1` | `884.0` | `883.1` |

- **Trace Interpretation:** Updating `num_votes` from `2,480` to `2,505` (`Step 3C`) caused *Tirangaa* to satisfy the `num_votes >= 2500` threshold in Curated (`Step 3D`), flipping `is_viable_candidate` to `true` and `screening_tier` to `'High-Yield Anchor'`. Rebuilding the `_test` Serving table incremented the `1990s` `Drama` `high_yield_anchor_count` from `1,036` to `1,037` and added *Tirangaa*'s weighted runtime (`0.9` hours) to `weighted_anchor_hours` (`883.1` → `884.0`). Restoring `num_votes` back to `2,480` from `raw.raw_imdb_title_ratings` (`Step 3E`) and re-running the downstream `_test` steps (`Step 3F`) cleanly reverted both Curated and Serving to their exact baseline values.

---

## AI and Tool Accountability
- **Consequential Assistance:** AI assisted in flow design and troubleshooting the `serving.era_genre_anchor_summary` aggregation query, structuring the sequential `_test` table verification workflow (`Steps 3A–3F`) in `sql/06_p3_checks.sql`, and formatting Markdown reports.
- **Independent Verification:** Executed all SQL scripts directly in BigQuery Studio (`seis732-fast-catalog-project`), verifying the independent raw count reconciliation (`1,036` expected vs. `1,036` observed) and capturing query output screenshots across the before, updated, and restored states for `tt0105599` (*Tirangaa*).