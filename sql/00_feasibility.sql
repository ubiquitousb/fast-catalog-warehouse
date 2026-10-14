-- 1. Inspect table definitions
SELECT column_name, data_type, is_nullable
FROM `bigquery-public-data.imdb.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'title_basics'
ORDER BY ordinal_position;

-- 2. Scale check across candidate tables
SELECT 'title_basics' AS table_name, COUNT(*) AS row_count
FROM `bigquery-public-data.imdb.title_basics`
UNION ALL
SELECT 'title_ratings' AS table_name, COUNT(*) AS row_count
FROM `bigquery-public-data.imdb.title_ratings`;

-- 3. Temporal coverage, nulls, and key distinctness for titles (Movies & TV Series)
SELECT
    title_type,
    COUNT(*) AS total_records,
    MIN(start_year) AS earliest_year,
    MAX(start_year) AS latest_year,
    COUNTIF(tconst IS NULL) AS null_tconst_ids,
    COUNT(DISTINCT tconst) AS distinct_tconst_ids
FROM `bigquery-public-data.imdb.title_basics`
WHERE title_type IN ('movie', 'tvSeries')
GROUP BY title_type;