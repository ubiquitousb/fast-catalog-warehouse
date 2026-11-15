-- sql/03_curate.sql
-- Milestone P2: Curated Layer Transformations
-- Project: seis732-fast-catalog-project
-- Processing Location: US

-- 1. Curate Evaluated Titles (Grain: 1 row per evaluated title entity)
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.curated.curated_titles_screened` AS
SELECT
  b.tconst,
  b.title_type,
  b.primary_title,
  b.start_year AS release_year,
  COALESCE(b.runtime_minutes, -1) AS runtime_minutes,
  b.genres,
  CAST(r.average_rating AS NUMERIC) AS average_rating,
  r.num_votes,
  -- Derived Screening Flags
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
INNER JOIN `seis732-fast-catalog-project.raw.raw_imdb_title_ratings` r
  ON b.tconst = r.tconst
WHERE b.title_type IN ('movie', 'tvSeries')
  AND b.start_year BETWEEN 1950 AND 2025
  AND COALESCE(b.is_adult, 0) = 0;

-- 2. Curate Normalized Title Genres (1 row per tconst-genre pair)
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.curated.curated_title_genres` AS
WITH unnested AS (
  SELECT
    tconst,
    TRIM(genre) AS genre_name
  FROM `seis732-fast-catalog-project.curated.curated_titles_screened`,
  UNNEST(SPLIT(genres, ',')) AS genre
  WHERE genres IS NOT NULL AND genres != '\\N' AND TRIM(genres) != ''
)
SELECT
  tconst,
  genre_name,
  COUNT(*) OVER(PARTITION BY tconst) AS total_genres_on_title,
  1.0 / COUNT(*) OVER(PARTITION BY tconst) AS weighting_factor
FROM unnested;