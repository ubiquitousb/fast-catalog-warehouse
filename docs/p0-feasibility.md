# P0 — Need, Audience, Dataset & Feasibility

## 1. Working Title
FAST Catalog Intelligence (FCI) — A Data Warehouse for Free Ad-Supported Streaming TV(FAST) Acquisition and Scheduling

## 2. Audience and Need
- **Audience:** Content Acquisition & Programming Leads at an ad-supported streaming network (FAST / AVOD, e.g., Tubi, Pluto TV).
- **Decision:** Evaluating studio licensing packages to decide which movie and TV back-catalog titles to acquire for linear channels versus which low-engagement titles to cut.
- **Why a Data Product Helps:** Studio bundles often contain "dead-weight" titles that cost money to ingest and host but generate minimal viewer hours or ad impressions. An analytical warehouse correlates ratings, vote volume, and runtimes to identify high-yield titles.
- **Actionable Change:** The lead can reject dead-weight titles during studio negotiations and schedule high-retention genres into prime broadcast slots.

## 3. Proposed Analytical Product and Questions
An executive **Catalog Valuation & Programming Mart** delivered as an interactive dashboard.

### Core Questions:
1. **Catalog Retention by Era & Genre:** Which combinations of release eras (e.g., 1980s Action, 1990s Thriller) maintain high viewer consensus (rating $\ge$ 6.8 with sustained votes) to anchor linear channels?
2. **Package Dead Weight:** What percentage of available catalog titles fall below viable engagement cutoffs (e.g., rating < 5.0 or < 1,000 votes), representing avoidable hosting overhead?
3. **Talent Anchors:** Which directors consistently produce catalog titles meeting retention thresholds, justifying premium licensing carve-outs?

## 4. Source Identification and Access
- **Source & Provider:** IMDb Public Datasets, hosted by Google Cloud Public Datasets.
- **Catalog URL:** https://console.cloud.google.com/marketplace/product/bigquery-public-data/imdb
- **BigQuery Identifiers:** `bigquery-public-data.imdb`
- **Candidate Objects:** `title_basics`, `title_ratings`, `title_principals`, `name_basics` (US multi-region).
- **Access & Constraints:** Fully accessible in the course GCP environment. Used under IMDb non-commercial terms. No raw source rows will be committed to Git.

## 5. Quick Source Profile
- **Row Grain:** 
  - `title_basics`: One title entity (`tconst`).
  - `title_ratings`: One aggregated ratings summary (`tconst`).
  - `title_principals`: One talent-to-title credit link (`tconst` + `nconst` + `ordering`).
- **Scale:** ~10.4M total entities; filtering to `title_type IN ('movie', 'tvSeries')` yields ~950K distinct titles (~680K movies, ~270K series). `title_ratings` has ~1.45M rows.
- **Temporal Coverage:** 1894 to 2032 (announced/upcoming); analytical target is 1950–2025.
- **Keys & Types:** `tconst` has 0 nulls and is 100% unique. Core numeric fields (`start_year`, `runtime_minutes`) are already stored as native `INT64` in BigQuery.
- **Sensitivity:** Public metadata with no PII or confidential operational records.

## 6. Need-to-Source Fit

| Proposed Question | Needed Fields or Concepts | Candidate Source Object(s) | Why the Source Appears Sufficient | Gap or Assumption to Test in P1                                                   |
| :--- | :--- | :--- | :--- |:----------------------------------------------------------------------------------|
| **Q1: Catalog Yield by Era & Genre** | `start_year`, `genres`, `average_rating`, `num_votes`, `runtime_minutes` | `title_basics`, `title_ratings` | Contains native integer years, runtimes, and continuous rating distributions. | Delimited `genres` strings must be split into a bridge table.                     |
| **Q2: Package Dead-Weight Pruning** | `tconst`, `average_rating`, `num_votes` | `title_basics`, `title_ratings` | Captures the long tail of low-rated and low-vote titles across formats. | Determine whether vote count cutoffs should be relaxed for older historical eras. |
| **Q3: Talent Anchor Multiplier** | `tconst`, `nconst`, `category`, `average_rating`, `primary_name` | `title_principals`, `title_ratings`, `name_basics` | Maps directors and actors directly to title IDs and consensus scores. | Test query cost and joins on `title_principals` (~102.2M rows).                   |

## 7. Feasibility Risks and Response
1. **Low-Vote Rating Distortion:** Obscure titles with < 20 votes can register misleading 10.0 ratings.  
   *Mitigation:* Enforce a minimum threshold (`num_votes >= 2,500`) during curation.
2. **Delimited Genre Strings:** `genres` is stored as a flat comma-separated string, violating 1NF.  
   *Mitigation:* Implement a standard `bridge_title_genre` table in P1.
3. **High Volume on Principals Table:** `title_principals` has ~102.2M rows, which could inflate query scans.  
   *Mitigation / Fallback:* If joins prove too costly, narrow scope in P1 to evaluate catalog yield strictly by Title, Era, Runtime, and Genre.

## 8. First P1 Decision
**Multi-genre bridge modeling:** Deciding whether `fact_catalog_title` retains a pure 1-row-per-title grain paired with an unweighted bridge table, or requires fractional weighting to prevent double-counting catalog hours during genre rollups.

## 9. AI/Tool Accountability
- **Assistance:** AI helped format markdown headers and verify BigQuery schema query templates.
- **Verification:** All table names, column data types (`INT64`), row counts, and null checks were verified directly in the BigQuery Studio console.