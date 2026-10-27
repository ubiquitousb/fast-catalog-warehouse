-- P1 Fact Grain Validation Query
-- Target Object: bigquery-public-data.imdb.title_basics
-- Proposed Grain: One row per catalog entity (tconst) filtered to target scope ('movie', 'tvSeries')

WITH scoped_titles AS (
  SELECT
    tconst,
    title_type,
    primary_title,
    start_year,
    runtime_minutes
  FROM `bigquery-public-data.imdb.title_basics`
  WHERE title_type IN ('movie', 'tvSeries')
),
grain_groups AS (
  SELECT
    tconst AS candidate_id,
    COUNT(*) AS rows_per_id
  FROM scoped_titles
  GROUP BY candidate_id
)
SELECT
  COALESCE(SUM(rows_per_id), 0) AS source_rows,
  COALESCE(SUM(IF(candidate_id IS NULL, rows_per_id, 0)), 0) AS rows_with_null_id,
  COUNTIF(candidate_id IS NOT NULL AND rows_per_id > 1) AS repeated_id_groups
FROM grain_groups;