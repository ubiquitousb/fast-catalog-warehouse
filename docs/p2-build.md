# P2 Build: Ingestion, Curation, and Acceptance Checks
**Project:** FAST Catalog Intelligence (FCI)  
**Deliverable:** Milestone P2  

---

## 1. Establish the Input and Run Ingestion

### Audience and Primary Analytical Question
- **Audience:** Content Acquisition & Linear Programming Leads at an ad-supported streaming network (FAST / AVOD, e.g., Tubi, Pluto TV).
- **Primary Analytical Question:** Which release era and genre combinations demonstrate strong audience consensus (IMDb `average_rating` >= 6.8 with `num_votes` >= 2,500) to anchor linear channel schedules?
- **P2 Path Scope:** Builds the full **Source $\rightarrow$ Raw $\rightarrow$ Curated** foundation. This produces verified title entities and normalized multi-genre bridge records ready for dimensional serving and SCD Type 2 tracking in P3.

### Source Objects and Processing Environment
- **Source Project:** `bigquery-public-data.imdb`
  - `bigquery-public-data.imdb.title_basics`
  - `bigquery-public-data.imdb.title_ratings`
- **Execution Project:** `seis732-fast-catalog-project`
- **BigQuery Datasets:** `raw` and `curated`
- **Processing Location:** `US`

### Ingestion Execution & Source-to-Raw Behavior
The ingestion step is defined in [`sql/02_ingest.sql`](../sql/02_ingest.sql). It scopes the public dataset down to candidate catalog formats (`title_type IN ('movie', 'tvSeries')`), creates the destination schemas, and persists the raw records into the project's storage without column alterations or type mutations.

#### Ingestion Results
| Object Name | Source Object | Run Verification | Input Rows | Row Representation |
| :--- | :--- | :--- | :--- | :--- |
| `raw.raw_imdb_title_basics` | `bigquery-public-data.imdb.title_basics` | 2026-11-08 | 1,068,146 | One motion picture or television series entity across all release years. |
| `raw.raw_imdb_title_ratings` | `bigquery-public-data.imdb.title_ratings` | 2026-11-08 | 1,729,742 | Historical user rating consensus and vote tally per IMDb entity. |

*Reproducibility Limit:* The upstream IMDb source in `bigquery-public-data` updates periodically. Recording the exact row counts and execution date establishes our baseline for consistent P2 testing.

### P1 Feedback Integration
In response to P1 instructor feedback:
1. **Versioned Grain Alignment:** Updated the curated and fact grain statement to *"one row per evaluated title version"* so it remains strictly consistent with the planned SCD Type 2 history model.
2. **Pre- vs. Post-Join Runtime Check:** Refined the bridge acceptance check in [`sql/04_acceptance.sql`](../sql/04_acceptance.sql) to compute total baseline runtime directly from `curated_titles_screened` *before* joining `curated_title_genres`, reconciling it against the weighted runtime sum *after* the join.

---

## 2. Build Curated at the Intended Grain

### Implemented Curated Objects and Grain Definitions
The curated transformations are defined in [`sql/03_curate.sql`](../sql/03_curate.sql). Two complementary curated objects were built:

1. **`curated.curated_titles_screened`**
   - **Grain Statement:** *One row represents one evaluated title version (motion picture or television series) eligible for catalog screening.*
   - **Identifying Key:** `tconst` (paired with `row_effective_date` for SCD Type 2 version tracking in P3).
   - **Observed Row Count:** 426,049 rows (initial Day 0 current versions).

2. **`curated.curated_title_genres`**
   - **Grain Statement:** *One row represents one normalized title-to-genre association.*
   - **Identifying Key:** Composite key `(tconst, genre_name)`.
   - **Observed Row Count:** 710,159 rows.

### Transformation Rules & Business Alignment
- **Temporal & Content Boundaries:** Filtered to `start_year BETWEEN 1950 AND 2025` to reflect modern commercial broadcast licensing, and excluded adult content (`COALESCE(is_adult, 0) = 0`).
- **Sentinel Imputation for Missing Runtime:** Pre-curation diagnostics revealed 465,141 raw titles lacked runtime metadata. Rather than dropping over 40% of candidate inventory, missing runtimes are imputed to `-1` to retain titles for catalog evaluation while signaling missing scheduling duration to analysts.
- **Type Standardization:** Cast `average_rating` to `NUMERIC(3,1)` for exact decimal arithmetic.
- **Derived Screening Logic:**
  - `is_viable_candidate`: `TRUE` when `average_rating >= 6.8` AND `num_votes >= 2500`.
  - `screening_tier`: Categorized into `'High-Yield Anchor'`, `'Mid-Tier Filler'`, or `'Dead-Weight'` (`average_rating < 5.0 OR num_votes < 1000`).
- **First Normal Form Normalization:** The comma-delimited `genres` string was parsed using `SPLIT(genres, ',')` and flattened via `CROSS JOIN UNNEST()`. A dynamic `weighting_factor` ($1.0 / N$) is pre-computed per title to preserve additive runtime totals across genre rollups.

### Count Reconciliation: Raw to Curated
- **Raw Scoped Candidate Titles (1950–2025, non-adult):** 820,516 rows.
- **Curated Titles (`curated_titles_screened`):** 426,049 rows.
- **Material Difference Explanation:** 394,467 candidate titles (48.08%) were excluded via the `INNER JOIN` against `raw_imdb_title_ratings`. Because the warehouse functions as an audience consensus screening aid, an unrated title lacks both appeal metrics and cultural reach signals, making it non-evaluable for licensing decisions.

### Field Trace: `average_rating`
- **Source System:** `bigquery-public-data.imdb.title_ratings.average_rating` (`FLOAT64`).
- **Raw Layer:** Stored in `raw.raw_imdb_title_ratings.average_rating` verbatim. Range validated between 1.0 and 10.0 (observed min: 1.0, max: 10.0).
- **Curated Expression:** Cast to `NUMERIC` and used in conditional logic:
  ```sql
  CASE
    WHEN r.average_rating >= 6.8 AND r.num_votes >= 2500 THEN 'High-Yield Anchor'
    WHEN r.average_rating < 5.0 OR r.num_votes < 1000 THEN 'Dead-Weight'
    ELSE 'Mid-Tier Filler'
  END AS screening_tier
- **Observed Intermediate State:** Exactly 0 violation records where an anchor title holds `average_rating < 6.8`.
- **Planned Audience Output (P3 Serving):** Directly drives the primary matrix aggregation `AVG(average_rating)` on the Content Acquisition Dashboard and acts as a global filter slider.

---

## 3. Run and Interpret Two Acceptance Checks

Executable queries are documented in [`sql/04_acceptance.sql`](../sql/04_acceptance.sql). All checks executed successfully against the curated layer:

| Risk and Affected Result | Check Code | Expected Result and Why | Observed Result | Interpretation or Action |
| :--- | :--- | :--- | :--- | :--- |
| **Grain & Key Integrity:** Join or unnesting operations create duplicate title rows, distorting catalog asset counts. | `sql/04_acceptance.sql`<br>*(Check 1)* | `row_count_delta = 0` and `null_id_count = 0`. Each title version must identify exactly one row on Day 0. | `total_curated_rows = 426,049`<br>`distinct_tconst = 426,049`<br>`delta = 0`, `nulls = 0`<br>**Status: PASSED** | Verified. Curated grain is clean at one row per evaluated title version. |
| **Audience Meaning Integrity:** Boundary leakage permits low-engagement or poorly rated titles into the anchor tier. | `sql/04_acceptance.sql`<br>*(Check 2)* | `violations = 0`. Strict threshold enforcement (`rating >= 6.8`, `votes >= 2,500`). | `anchor_violations = 0`<br>`deadweight_violations = 0`<br>`mismatches = 0`<br>**Status: PASSED** | Verified. Business screening rules strictly partition catalog packages as planned. |
| **Bridge & Runtime Reconciliation:** Unweighted joins or precision loss distort total runtime minutes across genre rollups. | `sql/04_acceptance.sql`<br>*(Check 3)* | `orphan_records = 0` and `runtime_minute_delta < 1.0`. Pre-join total runtime must equal post-join weighted runtime. | **Initial Run:** `delta = 1,141.86` mins (`FAILED` due to `ROUND(..., 4)` truncation on 3-genre titles)[cite: 2].<br>**After Fix:** `pre_join = 33,574,733` mins, `post_join = 33,574,733` mins, `delta = 0.0`, `orphans = 0` (**Status: PASSED**)[cite: 3]. | Initial `ROUND(1.0/3, 4)` caused `0.0001` truncation drift across 3-genre titles. Removed premature rounding in `sql/03_curate.sql`; exact runtime parity confirmed[cite: 3]. |

---

## 4. Make the Run Reproducible and Record the Next Step

### Execution Order
The pipeline must be executed sequentially:
1. **Prerequisite:** Google Cloud Project with BigQuery enabled in the `US` multi-region.
2. **Schema & Raw Setup:** Execute [`sql/02_ingest.sql`](../sql/02_ingest.sql) to create `raw` and `curated` datasets and ingest source subsets (`raw_imdb_title_basics`, `raw_imdb_title_ratings`).
3. **Curation Processing:** Execute [`sql/03_curate.sql`](../sql/03_curate.sql) to construct `curated_titles_screened` followed by `curated_title_genres`.
4. **Validation:** Execute [`sql/04_acceptance.sql`](../sql/04_acceptance.sql) to inspect the resulting objects against grain, screening logic, and bridge weighting expectations.

### Main Limitations and Next Concrete Step
* **Main Limitations:** 
  1. *Viewership Telemetry:* Absence of proprietary streaming metrics (drop-off curves, completion rates, total viewing hours).
  2. *Content Advisory Ratings:* IMDb public tables do not provide MPA/content advisory ratings (G, PG, PG-13, R), which are critical for linear family-friendly daytime programming slots. A future expansion could join an external advisory source.
  3. *Release Cuts & Alternate Editions:* IMDb generally rolls user ratings, runtime, and votes into a single canonical `tconst` per title, ignoring variations between theatrical releases, director's cuts, or extended editions. The model assumes the canonical theatrical baseline for catalog screening.
* **Next Concrete Step (P3):** Construct the Serving layer star schema (`dim_date`, `dim_format`, `dim_genre`, `bridge_title_genre`, `fact_catalog_title`), initialize SCD Type 2 columns (`row_effective_date`, `row_expiration_date`, `is_current`), and run the historical rerun and synthetic delta test.

### AI and Tool Accountability
* **Consequential AI Assistance:** AI aided in generating the BigQuery DDL/DML templates for the multi-genre unnesting array logic and drafting the Markdown acceptance report format.
- **Independent Verification:** All SQL scripts were independently executed in BigQuery Studio against project `seis732-fast-catalog-project`. Resulting row counts (1,068,146 basics; 1,729,742 ratings; 426,049 curated; 710,159 bridge pairs) and check outputs (including diagnosing and resolving the 1,141.86-minute rounding drift to 0.0)[cite: 2, 3] were inspected and confirmed directly in the console.

---

## Milestone P3 Continuation
The Serving layer build, upstream reconciliation, and changed-input trace are documented in **[docs/p3-serve.md](p3-serve.md)** (backed by [`sql/05_serve.sql`](../sql/05_serve.sql) and [`sql/06_p3_checks.sql`](../sql/06_p3_checks.sql)).