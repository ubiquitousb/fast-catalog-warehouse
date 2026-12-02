# P1 Plan: Grain, Model, History & Pipeline Plan
**Project:** FAST Catalog Intelligence (FCI)  
**Deliverable:** Milestone P1 

---

## 1. Establish the Question and Check the Source

### Audience, Need, and Analytical Questions
- **Audience:** Content Acquisition & Linear Programming Lead at a Free Ad-Supported Streaming TV (FAST / AVOD) platform (e.g., Tubi, Pluto TV).
- **Core Need:** Screen studio back-catalog packages prior to licensing to filter out dead-weight titles that lack audience awareness, while surfacing high-appeal titles optimized for linear channel broadcast blocks.
- **Primary Analytical Question:** Which release eras and genre combinations demonstrate viable audience consensus (defined as IMDb `average_rating` >= 6.8 and `num_votes` >= 2,500) to anchor ad-supported linear programming schedules?
- **Supporting Question:** What percentage of titles in candidate catalog packages fall into the "dead-weight" tier (`num_votes` < 1,000 or `average_rating` < 5.0)?

### P0 Transition & Instructor Feedback Resolution (Proxy Limits)
Per instructor review, this data product is explicitly framed as a **ratings-based screening aid**. IMDb data does not record viewer retention, CDN egress costs, platform licensing contract figures, or linear ad-pod completion rates. Therefore, `average_rating` and `num_votes` serve strictly as historical proxies for audience appeal and cultural awareness, while `runtime_minutes` serves as an operational proxy for broadcast slot alignment (e.g., standard 90–110 min film fitting a 2-hour commercial programming block). All dashboard outputs will prominently display required non-commercial IMDb attribution.

### Source Objects and Profiling
- **BigQuery Identifiers:** 
  - `bigquery-public-data.imdb.title_basics` (12,852,090 total records)
  - `bigquery-public-data.imdb.title_ratings` (1,719,179 total records)
- **Candidate Identifier:** `tconst` (alphanumeric string natural key).
- **Temporal & Entity Scope:** Titles filtered to `title_type IN ('movie', 'tvSeries')` released between 1950 and 2025 (~1.06M candidate entities).
- **Consequential Constraint:** `genres` in `title_basics` contains comma-separated values (up to 3 genres per row), violating First Normal Form and necessitating a dimensional bridge table.

### Reproducible Fact Grain Test
The proposed fact grain is **one row per curated title entity (`tconst`)**. The reproducible query was executed against BigQuery and saved in `sql/01_source_profile.sql`:

```sql
WITH scoped_titles AS (
  SELECT tconst, title_type
  FROM `bigquery-public-data.imdb.title_basics`
  WHERE title_type IN ('movie', 'tvSeries')
),
grain_groups AS (
  SELECT tconst AS candidate_id, COUNT(*) AS rows_per_id
  FROM scoped_titles
  GROUP BY candidate_id
)
SELECT
  COALESCE(SUM(rows_per_id), 0) AS source_rows,
  COALESCE(SUM(IF(candidate_id IS NULL, rows_per_id, 0)), 0) AS rows_with_null_id,
  COUNTIF(candidate_id IS NOT NULL AND rows_per_id > 1) AS repeated_id_groups
FROM grain_groups;
```

## 2. Define the Model and Predict a History Consequence

### Business Process, Fact Table Type, and Grain
* **Business Process:** Pre-screening catalog licensing packages and scheduling linear broadcast slots.
* **Fact Table Type:** Periodic Snapshot (capturing ratings consensus and screening tiering per title).
* **Grain Statement:** *One row represents one motion picture or television series title eligible for catalog screening.*

### Consequential Modeling Choice: Handling Multi-Genre Titles
IMDb titles list up to three comma-separated genres. Keeping them as delimited strings breaks normalization and makes querying clumsy, while duplicating fact rows across multiple genres would inflate total runtimes during rollups. 

To solve this, I modeled an unweighted bridge table (`bridge_title_genre`) with an optional fractional weighting factor ($1/N$, where $N$ is the number of genres on that title). This preserves a clean 1-row-per-title grain in `fact_catalog_title` while allowing queries to roll up accurate, non-duplicated runtime totals by genre.

### Dimensional Model Architecture

<p align="center">
  <img src="model.png" alt="FAST Catalog Dimensional Model" width="500"/>
</p>

*Direct Link:* [docs/model.png](model.png)

#### Key Strategy: Natural Keys vs. Surrogate Keys
* **Source Identifiers:** `tconst` (e.g., `tt0111161`) and `genre_name` come directly from IMDb. Joining on long alphanumeric strings slows performance and complicates historical tracking.
* **Warehouse Keys:** 
  * `title_key` (`INT64`): Primary key for `fact_catalog_title` that uniquely identifies each version of a title.
  * `genre_key`, `date_key` (`YYYYMMDD`), and `format_key`: Compact integer surrogate keys for dimension joins.

#### Date Roles and Shared Dimensions
`dim_date` serves two distinct roles so release timing isn't confused with warehouse ingestion:
* `release_date_key`: Points to the title's original release year (`start_year`) to build decade and era cohorts (e.g., "1990s").
* `row_effective_date`: Captures the date when ratings consensus metrics were ingested into the warehouse.

### Answering the Primary Question
To identify top-performing era and genre combinations:
1. **Filter:** Filter `fact_catalog_title` for viable candidates (`average_rating >= 6.8` and `num_votes >= 2500`).
2. **Join:** Join `fact_catalog_title.release_date_key` to `dim_date.date_key` (group by decade/era) and join `title_key` through `bridge_title_genre` to `dim_genre.genre_key`.
3. **Aggregate:** Run `COUNT(DISTINCT title_key)` for available title volume, `AVG(average_rating)` for average appeal, and `SUM(runtime_minutes * weighting_factor)` to measure non-duplicated linear programming hours.

### History Plan and Consequence Prediction (C2 Evidence)
* **Changing Attribute:** `average_rating` and `num_votes`. As catalog titles circulate on streaming platforms, their vote counts rise and scores shift, which can flip their derived `screening_tier` ('High-Yield Anchor', 'Mid-Tier Filler', 'Dead-Weight').
* **Planned Treatment:** **SCD Type 2** tracking on `fact_catalog_title` using `row_effective_date`, `row_expiration_date`, and `is_current`.

#### Comparative History Impact
Imagine a 1999 thriller sitting near the boundary with **2,480 votes** and a **7.1 rating**:
* **Under Type 1 (Overwrite):** If a delta update bumps it to **2,520 votes**, its tier flips from `Mid-Tier Filler` to `High-Yield Anchor`. An audit of past licensing packages would retroactively include this title as an anchor, corrupting historical acquisition records.
* **Under Type 2 (Historical Tracking):** The pipeline expires the current row and inserts a new row with a new `title_key`. Historical audits using `row_effective_date <= '2026-01-01'` accurately reflect past catalog state, while active scheduling queries (`is_current = TRUE`) pick up the new anchor.

#### Testable Behavior for P3
In P3, I will verify this with a simple three-step delta test:
1. Ingest an initial ratings batch (Day 0) and record baseline anchor counts by decade.
2. Ingest a delta batch (Day 1) that shifts 5 boundary titles across the 2,500-vote threshold.
3. Run verification queries: confirm that point-in-time counts for Day 0 remain completely unchanged, while current Day 1 queries show the 5 new anchor titles without key collisions.

## 3. Plan the Build and Its Checks

### Layer Responsibilities, Planned Objects, and Run Order

| Layer | Object Name | Object Type | Role & Responsibilities | Planned Run Order |
| :--- | :--- | :--- | :--- | :--- |
| **Raw (Bronze)** | `raw_imdb_title_basics` | Table / Native View | Ingest direct subset from `bigquery-public-data.imdb.title_basics` filtered to `title_type IN ('movie', 'tvSeries')`. Zero mutation; preserve source strings and types. | Step 1 |
| **Raw (Bronze)** | `raw_imdb_title_ratings` | Table / Native View | Ingest direct subset from `bigquery-public-data.imdb.title_ratings`. Zero mutation. | Step 2 |
| **Curated (Silver)** | `cur_titles` | Table | Filter release years (`1950 <= start_year <= 2025`); impute missing runtime values to sentinel (`-1`); validate string lengths. | Step 3 |
| **Curated (Silver)** | `cur_ratings` | Table | Validate `average_rating` range (1.0 to 10.0); ensure `num_votes >= 0`; inner join with `cur_titles` on `tconst`. | Step 4 |
| **Curated (Silver)** | `cur_title_genres` | Table | Split comma-delimited `genres` string via `SPLIT()` and `CROSS JOIN UNNEST()` to produce normalized `(tconst, genre_name)` tuples. | Step 5 |
| **Serving (Gold)** | `dim_date` | Dimension Table | Generate sequential date/year entries with calendar attributes (`release_year`, `release_decade`, `era_bucket`). | Step 6 |
| **Serving (Gold)** | `dim_format` | Dimension Table | Conformed dimension for format categorization (`format_key`, `title_type`, `is_episodic`). | Step 7 |
| **Serving (Gold)** | `dim_genre` | Dimension Table | Distinct canonical genre dimension (`genre_key`, `genre_name`) covering all 28 source genres. | Step 8 |
| **Serving (Gold)** | `bridge_title_genre` | Bridge Table | Associative table (`title_key`, `genre_key`) computing fractional allocation factor (`weighting_factor = 1.0 / genre_count`). | Step 9 |
| **Serving (Gold)** | `fact_catalog_title` | Fact Table | Assign warehouse surrogate `title_key`; attach dimension foreign keys; calculate derived business metrics (`screening_tier`, `is_viable_candidate`); initialize SCD Type 2 tracking columns (`row_effective_date`, `row_expiration_date`, `is_current`). | Step 10 |

---

### Detailed Field Trace: `average_rating`
Following the lifecycle of the core performance measure from source ingest to executive presentation:

1. **Source System (`bigquery-public-data.imdb.title_ratings`):**
   - Field: `average_rating`
   - Data Type: `FLOAT64`
   - Source Representation: Weighted arithmetic mean of user votes, unrounded or rounded to 1 decimal place.
2. **Raw Layer (`raw_imdb_title_ratings`):**
   - Transferred verbatim as `raw_average_rating` via direct project scan.
   - Zero transformations applied.
3. **Curated Layer (`cur_ratings`):**
   - Validated against range constraint: `average_rating BETWEEN 1.0 AND 10.0`.
   - Records with null ratings are either dropped or routed to an exception log to prevent non-evaluable titles from entering catalog analysis.
   - Explicitly cast to `NUMERIC(3,1)` for exact fixed-point decimal arithmetic.
4. **Serving Layer (`fact_catalog_title`):**
   - Stored directly as `fact_catalog_title.average_rating`.
   - Combined with `num_votes` in a conditional `CASE` expression to derive the analytical screening tier:
     ```sql
     CASE 
       WHEN average_rating >= 6.8 AND num_votes >= 2500 THEN 'High-Yield Anchor'
       WHEN average_rating < 5.0 OR num_votes < 1000 THEN 'Dead-Weight Candidate'
       ELSE 'Mid-Tier Filler'
     END AS screening_tier
     ```
5. **Audience Output (Executive Catalog Acquisition Dashboard):**
   - Consumed by Content Acquisition Leads as a primary slider filter (`Min Average Rating: 6.8`) and as an aggregated score (`AVG(average_rating)`) displayed on the **Catalog Retention by Era & Genre** matrix.

---

### Project-Specific Risks and Planned Checks

| Check # & Focus | Project-Specific Risk | Planned Check Description & SQL Logic | Expected Result | Execution Stage |
| :--- | :--- | :--- | :--- | :--- |
| **Check 1: Grain & Relationship Integrity** | Unnesting `genres` via `SPLIT()` produces NULL genres or orphaned bridge records that fail to join to `fact_catalog_title`. | Reconcile distinct `title_key` counts between `fact_catalog_title` and `bridge_title_genre`. Check for orphaned keys: `SELECT COUNT(*) FROM bridge_title_genre b LEFT JOIN fact_catalog_title f ON b.title_key = f.title_key WHERE f.title_key IS NULL OR b.genre_key IS NULL;` | Orphan count = `0`. Every bridge row maps to a valid fact title and valid dimension genre. | Post-Serving Build (After Step 10) |
| **Check 2: Primary Audience Result Protection** | Low-engagement titles inflate ratings consensus, corrupting the primary recommendation matrix with unviable indie titles. | Assert screening tier logic integrity: verify no title flagged as `'High-Yield Anchor'` has fewer than 2,500 votes: `SELECT COUNT(*) FROM fact_catalog_title WHERE screening_tier = 'High-Yield Anchor' AND num_votes < 2500;` | Violation count = `0`. Strict boundary adherence for audience decision-making. | Post-Serving Build (After Step 10) |
| **Check 3: Additive Metric Reconciliation** | Multi-genre bridging inflates catalog runtime hours during genre-level aggregations. | Reconcile total weighted bridge runtime against total fact catalog runtime: `SELECT ABS(SUM(f.runtime_minutes) - SUM(f.runtime_minutes * b.weighting_factor)) FROM fact_catalog_title f JOIN bridge_title_genre b ON f.title_key = b.title_key WHERE f.runtime_minutes > 0;` | Delta difference $\le 1.0$ (accounting for minor floating-point rounding). | Post-Serving Build (After Step 10) |

---

### Data Governance, Access Control, and Attribution
- **Field Governed:** `average_rating`, `num_votes`, and `primary_title`.
- **Classification & Sensitivity:** Public, low-risk entertainment metadata. Contains zero Personally Identifiable Information (PII), payment data, or confidential studio licensing financials.
- **Access Choice:** **Public / Unrestricted** across the project team and course evaluators. Governed via BigQuery dataset IAM permissions (Viewer role for consumers; BigQuery Admin/Editor for data engineers).
- **Intended Users:** Content Acquisition Specialists, Linear Channel Schedulers, and Academic Evaluators.
- **Data Owner / Steward:** Lead Data Engineer (Brian Beahan).
- **Audience Output Appearance:** All traced fields (`average_rating`, `screening_tier`) reappear directly in visual dashboard scorecards.
- **Mandatory Attribution Policy:** In compliance with IMDb terms of service for non-commercial datasets, all serving mart outputs, reports, and dashboard footers will display the mandatory notice: *"Information courtesy of IMDb (https://www.imdb.com). Used for non-commercial educational purposes."*

---

### Largest Remaining Limitation & First Concrete P2 Step
- **Largest Remaining Limitation:** Absence of proprietary platform viewership telemetry (e.g., minute-by-minute completion rate, ad-pod drop-off). The model operates exclusively on external audience consensus as a screening heuristic, which cannot directly predict actual platform streaming retention or ad revenue generation.
- **First Concrete P2 Build Step:** Author and execute the DDL/DML script for `cur_title_genres` in BigQuery, using `CROSS JOIN UNNEST(SPLIT(genres, ','))` to parse and normalize multi-genre strings into individual relational records.

## 4. Diagnose and Revise the Plan

### Pre-Class Readiness Status (M07 Draft)
- **Draft Status:** Completed Tasks 1, 2, and 3
- **Observed Grain Evidence:** Included reproducible BigQuery SQL (`sql/01_source_profile.sql`) and observed counts confirming a zero-null, zero-duplicate grain on `tconst` across 1,065,731 target entities.
- **Artifacts Linked:** Model architecture diagram (`docs/model.png`), grain profiling script (`sql/01_source_profile.sql`), and three planned layer checks.

### Peer Feedback Changes
- 

### AI and Tool Accountability
- **Consequential Assistance:** 
  - AI assisted in drafting the Markdown document structure matching course rubric requirements.
  - AI assisted in converting the dimensional star schema design into Mermaid ERD syntax to render `docs/model.png`.

- **Independent Verification:**
  - **Source Validation:** Independently executed the grain profiling script in BigQuery Studio against `bigquery-public-data.imdb.title_basics` to verify exact row counts (1,065,731 scoped titles), confirming 0 nulls and 0 duplicate IDs.
  - **Schema & Data Types:** Independently inspected the BigQuery console schema to confirm that numeric fields (`start_year`, `runtime_minutes`) are stored as native `INT64` and ratings as `FLOAT64`.
  - **Architectural Responsibility:** Reviewed and verified all dimensional modeling choices, grain declarations, proxy limit statements, and check criteria to ensure they accurately align with project requirements and course grading standards.
