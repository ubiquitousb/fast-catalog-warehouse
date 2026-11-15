-- sql/02_ingest.sql
-- Milestone P2: Ingestion from public IMDb to Project Raw Layer
-- Project: seis732-fast-catalog-project
-- Processing Location: US

-- 0. CReate target datasets in the 'US' location
CREATE SCHEMA IF NOT EXISTS `seis732-fast-catalog-project.raw`
OPTIONS (location = 'US');

CREATE SCHEMA IF NOT EXISTS `seis732-fast-catalog-project.curated`
OPTIONS (location = 'US');

-- 1. Ingest Raw title basics (scoped to movies and tvSeries)
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.raw.raw_imdb_title_basics` AS
SELECT
  tconst,
  title_type,
  primary_title,
  original_title,
  is_adult,
  start_year,
  end_year,
  runtime_minutes,
  genres
FROM `bigquery-public-data.imdb.title_basics`
WHERE title_type IN ('movie', 'tvSeries');

-- 2. Ingest Raw title ratings
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.raw.raw_imdb_title_ratings` AS
SELECT
  tconst,
  average_rating,
  num_votes
FROM `bigquery-public-data.imdb.title_ratings`;