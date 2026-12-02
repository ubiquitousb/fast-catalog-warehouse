-- sql/06_p3_checks.sql
-- Milestone P3: Upstream Verification (Part 2) & Changed-Input Trace (Part 3)

-- ============================================================================
-- PART 2: Independent Upstream Check on One Important Serving Number
-- Target: Total 'High-Yield Anchor' count for 1990s Drama
-- ============================================================================
-- 1. Expected count calculated directly from Raw tables
SELECT
  'Expected (Raw Upstream)' AS source_layer,
  COUNT(DISTINCT b.tconst) AS expected_1990s_drama_anchors
FROM `seis732-fast-catalog-project.raw.raw_imdb_title_basics` b
INNER JOIN `seis732-fast-catalog-project.raw.raw_imdb_title_ratings` r
  ON b.tconst = r.tconst
CROSS JOIN UNNEST(SPLIT(b.genres, ',')) AS raw_genre
WHERE b.title_type IN ('movie', 'tvSeries')
  AND b.start_year BETWEEN 1990 AND 1999
  AND COALESCE(b.is_adult, 0) = 0
  AND TRIM(raw_genre) = 'Drama'
  AND r.average_rating >= 6.8
  AND r.num_votes >= 2500;

-- 2. Observed count from Serving output
SELECT
  'Observed (Serving)' AS source_layer,
  high_yield_anchor_count AS observed_1990s_drama_anchors,
  avg_anchor_rating,
  weighted_anchor_hours
FROM `seis732-fast-catalog-project.serving.era_genre_anchor_summary`
WHERE release_decade = '1990s'
  AND genre_name = 'Drama';


-- ============================================================================
-- PART 3: Change One Number and Trace It (Isolated Test Pipeline)
-- ============================================================================

-- STEP 3A: Create an isolated test copy of the raw ratings input table
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.raw.raw_imdb_title_ratings_test` AS
SELECT * FROM `seis732-fast-catalog-project.raw.raw_imdb_title_ratings`;

-- STEP 3B: Find a boundary 1990s Drama title just below 2,500 votes
-- Run this SELECT first, pick one tconst, and note its current num_votes!
SELECT
  b.tconst,
  b.primary_title,
  b.start_year,
  b.genres,
  r.average_rating,
  r.num_votes
FROM `seis732-fast-catalog-project.raw.raw_imdb_title_basics` b
JOIN `seis732-fast-catalog-project.raw.raw_imdb_title_ratings_test` r
  ON b.tconst = r.tconst
WHERE b.title_type IN ('movie', 'tvSeries')
  AND b.start_year BETWEEN 1990 AND 1999
  AND COALESCE(b.is_adult, 0) = 0
  AND b.genres LIKE '%Drama%'
  AND r.average_rating >= 6.8
  AND r.num_votes BETWEEN 2400 AND 2499
LIMIT 5;

-- ============================================================================
-- STEP 3C: Run this UPDATE once you replace 'ttXXXXXXX' with your chosen ID
-- ============================================================================
UPDATE `seis732-fast-catalog-project.raw.raw_imdb_title_ratings_test`
SET num_votes = 2505
WHERE tconst = 'tt0105599'; -- <-- Test title Tirangaa from 3B

-- ============================================================================
-- STEP 3D: Re-run downstream Curated & Serving steps against the _test copy
-- (Run these 3 statements together)
-- ============================================================================
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.curated.curated_titles_screened_test` AS
SELECT
  b.tconst,
  b.title_type,
  b.primary_title,
  b.start_year AS release_year,
  COALESCE(b.runtime_minutes, -1) AS runtime_minutes,
  b.genres,
  CAST(r.average_rating AS NUMERIC) AS average_rating,
  r.num_votes,
  CASE
    WHEN r.average_rating >= 6.8 AND r.num_votes >= 2500 THEN TRUE
    ELSE FALSE
  END AS is_viable_candidate,
  CASE
    WHEN r.average_rating >= 6.8 AND r.num_votes >= 2500 THEN 'High-Yield Anchor'
    WHEN r.average_rating < 5.0 OR r.num_votes < 1000 THEN 'Dead-Weight'
    ELSE 'Mid-Tier Filler'
  END AS screening_tier,
  CURRENT_DATE() AS row_effective_date
FROM `seis732-fast-catalog-project.raw.raw_imdb_title_basics` b
INNER JOIN `seis732-fast-catalog-project.raw.raw_imdb_title_ratings_test` r
  ON b.tconst = r.tconst
WHERE b.title_type IN ('movie', 'tvSeries')
  AND b.start_year BETWEEN 1950 AND 2025
  AND COALESCE(b.is_adult, 0) = 0;

CREATE OR REPLACE TABLE `seis732-fast-catalog-project.curated.curated_title_genres_test` AS
WITH unnested AS (
  SELECT
    tconst,
    TRIM(genre) AS genre_name
  FROM `seis732-fast-catalog-project.curated.curated_titles_screened_test`,
  UNNEST(SPLIT(genres, ',')) AS genre
  WHERE genres IS NOT NULL AND genres != '\\N' AND TRIM(genres) != ''
)
SELECT
  tconst,
  genre_name,
  COUNT(*) OVER(PARTITION BY tconst) AS total_genres_on_title,
  1.0 / COUNT(*) OVER(PARTITION BY tconst) AS weighting_factor
FROM unnested;

CREATE OR REPLACE TABLE `seis732-fast-catalog-project.serving.era_genre_anchor_summary_test` AS
SELECT
  CONCAT(CAST(FLOOR(s.release_year / 10) * 10 AS STRING), 's') AS release_decade,
  g.genre_name,
  COUNT(DISTINCT s.tconst) AS total_evaluated_titles,
  COUNTIF(s.screening_tier = 'High-Yield Anchor') AS high_yield_anchor_count,
  COUNTIF(s.screening_tier = 'Dead-Weight') AS dead_weight_count,
  ROUND(AVG(CASE WHEN s.screening_tier = 'High-Yield Anchor' THEN s.average_rating END), 2) AS avg_anchor_rating,
  ROUND(SUM(CASE WHEN s.screening_tier = 'High-Yield Anchor' AND s.runtime_minutes > 0
                 THEN s.runtime_minutes * g.weighting_factor ELSE 0 END) / 60.0, 1) AS weighted_anchor_hours
FROM `seis732-fast-catalog-project.curated.curated_titles_screened_test` s
INNER JOIN `seis732-fast-catalog-project.curated.curated_title_genres_test` g
  ON s.tconst = g.tconst
GROUP BY 1, 2
ORDER BY high_yield_anchor_count DESC, release_decade DESC;

-- ============================================================================
-- STEP 3D-CHECK: Inspect the changed values in Curated_test and Serving_test
-- ============================================================================
SELECT tconst, primary_title, average_rating, num_votes, is_viable_candidate, screening_tier
FROM `seis732-fast-catalog-project.curated.curated_titles_screened_test`
WHERE tconst = 'tt0105599'; -- <-- Test title Tirangaa from 3B

SELECT release_decade, genre_name, high_yield_anchor_count, avg_anchor_rating, weighted_anchor_hours
FROM `seis732-fast-catalog-project.serving.era_genre_anchor_summary_test`
WHERE release_decade = '1990s' AND genre_name = 'Drama';

-- ============================================================================
-- STEP 3E: Automatically restore the original num_votes from your untouched raw table
-- ============================================================================
UPDATE `seis732-fast-catalog-project.raw.raw_imdb_title_ratings_test` t
SET num_votes = orig.num_votes
FROM `seis732-fast-catalog-project.raw.raw_imdb_title_ratings` orig
WHERE t.tconst = orig.tconst
  AND t.tconst = 'tt0105599'; -- <-- Test title Tirangaa from 3B

-- ============================================================================
-- STEP 3F: Re-run downstream Curated & Serving steps against the _test copy
-- (Run these 3 statements together)
-- ============================================================================
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.curated.curated_titles_screened_test` AS
SELECT
  b.tconst,
  b.title_type,
  b.primary_title,
  b.start_year AS release_year,
  COALESCE(b.runtime_minutes, -1) AS runtime_minutes,
  b.genres,
  CAST(r.average_rating AS NUMERIC) AS average_rating,
  r.num_votes,
  CASE
    WHEN r.average_rating >= 6.8 AND r.num_votes >= 2500 THEN TRUE
    ELSE FALSE
  END AS is_viable_candidate,
  CASE
    WHEN r.average_rating >= 6.8 AND r.num_votes >= 2500 THEN 'High-Yield Anchor'
    WHEN r.average_rating < 5.0 OR r.num_votes < 1000 THEN 'Dead-Weight'
    ELSE 'Mid-Tier Filler'
  END AS screening_tier,
  CURRENT_DATE() AS row_effective_date
FROM `seis732-fast-catalog-project.raw.raw_imdb_title_basics` b
INNER JOIN `seis732-fast-catalog-project.raw.raw_imdb_title_ratings_test` r
  ON b.tconst = r.tconst
WHERE b.title_type IN ('movie', 'tvSeries')
  AND b.start_year BETWEEN 1950 AND 2025
  AND COALESCE(b.is_adult, 0) = 0;

CREATE OR REPLACE TABLE `seis732-fast-catalog-project.curated.curated_title_genres_test` AS
WITH unnested AS (
  SELECT
    tconst,
    TRIM(genre) AS genre_name
  FROM `seis732-fast-catalog-project.curated.curated_titles_screened_test`,
  UNNEST(SPLIT(genres, ',')) AS genre
  WHERE genres IS NOT NULL AND genres != '\\N' AND TRIM(genres) != ''
)
SELECT
  tconst,
  genre_name,
  COUNT(*) OVER(PARTITION BY tconst) AS total_genres_on_title,
  1.0 / COUNT(*) OVER(PARTITION BY tconst) AS weighting_factor
FROM unnested;

CREATE OR REPLACE TABLE `seis732-fast-catalog-project.serving.era_genre_anchor_summary_test` AS
SELECT
  CONCAT(CAST(FLOOR(s.release_year / 10) * 10 AS STRING), 's') AS release_decade,
  g.genre_name,
  COUNT(DISTINCT s.tconst) AS total_evaluated_titles,
  COUNTIF(s.screening_tier = 'High-Yield Anchor') AS high_yield_anchor_count,
  COUNTIF(s.screening_tier = 'Dead-Weight') AS dead_weight_count,
  ROUND(AVG(CASE WHEN s.screening_tier = 'High-Yield Anchor' THEN s.average_rating END), 2) AS avg_anchor_rating,
  ROUND(SUM(CASE WHEN s.screening_tier = 'High-Yield Anchor' AND s.runtime_minutes > 0
                 THEN s.runtime_minutes * g.weighting_factor ELSE 0 END) / 60.0, 1) AS weighted_anchor_hours
FROM `seis732-fast-catalog-project.curated.curated_titles_screened_test` s
INNER JOIN `seis732-fast-catalog-project.curated.curated_title_genres_test` g
  ON s.tconst = g.tconst
GROUP BY 1, 2
ORDER BY high_yield_anchor_count DESC, release_decade DESC;

-- ============================================================================
-- STEP 3F-CHECK: Inspect the restored values in Curated_test and Serving_test
-- ============================================================================
SELECT tconst, primary_title, average_rating, num_votes, is_viable_candidate, screening_tier
FROM `seis732-fast-catalog-project.curated.curated_titles_screened_test`
WHERE tconst = 'tt0105599'; -- <-- Test title Tirangaa from 3B

SELECT release_decade, genre_name, high_yield_anchor_count, avg_anchor_rating, weighted_anchor_hours
FROM `seis732-fast-catalog-project.serving.era_genre_anchor_summary_test`
WHERE release_decade = '1990s' AND genre_name = 'Drama';