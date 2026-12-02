-- sql/05_serve.sql
-- Milestone P3: Serving Output for Primary Audience Question
-- Project: seis732-fast-catalog-project
-- Processing Location: US

CREATE SCHEMA IF NOT EXISTS `seis732-fast-catalog-project.serving`
OPTIONS (location = 'US');

-- Grain: One row per release_decade and genre_name combination
-- Audience: Content Acquisition & Linear Programming Leads
CREATE OR REPLACE TABLE `seis732-fast-catalog-project.serving.era_genre_anchor_summary` AS
SELECT
  CONCAT(CAST(FLOOR(s.release_year / 10) * 10 AS STRING), 's') AS release_decade,
  g.genre_name,
  COUNT(DISTINCT s.tconst) AS total_evaluated_titles,
  COUNTIF(s.screening_tier = 'High-Yield Anchor') AS high_yield_anchor_count,
  COUNTIF(s.screening_tier = 'Dead-Weight') AS dead_weight_count,
  ROUND(AVG(CASE WHEN s.screening_tier = 'High-Yield Anchor' THEN s.average_rating END), 2) AS avg_anchor_rating,
  ROUND(SUM(CASE WHEN s.screening_tier = 'High-Yield Anchor' AND s.runtime_minutes > 0
                 THEN s.runtime_minutes * g.weighting_factor ELSE 0 END) / 60.0, 1) AS weighted_anchor_hours
FROM `seis732-fast-catalog-project.curated.curated_titles_screened` s
INNER JOIN `seis732-fast-catalog-project.curated.curated_title_genres` g
  ON s.tconst = g.tconst
GROUP BY 1, 2
ORDER BY high_yield_anchor_count DESC, release_decade DESC;