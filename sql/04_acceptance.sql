-- sql/04_acceptance.sql
-- Milestone P2: Executable Acceptance Checks
-- Project: seis732-fast-catalog-project
-- Processing Location: US

-- ============================================================================
-- Check 1: Curated Grain Integrity (1 Row per Title Entity)
-- Risk: Join or filtering logic creates duplicate title entries.
-- Expected: duplicate_id_groups = 0 and row_count_delta = 0.
-- ============================================================================
SELECT
  'Check 1: Curated Grain Integrity' AS check_name,
  COUNT(*) AS total_curated_rows,
  COUNT(DISTINCT tconst) AS distinct_tconst_count,
  COUNT(*) - COUNT(DISTINCT tconst) AS row_count_delta,
  COUNTIF(tconst IS NULL) AS null_id_count,
  CASE
    WHEN COUNT(*) = COUNT(DISTINCT tconst) AND COUNTIF(tconst IS NULL) = 0 THEN 'PASSED'
    ELSE 'FAILED'
  END AS check_status
FROM `seis732-fast-catalog-project.curated.curated_titles_screened`;

-- ============================================================================
-- Check 2: Primary Audience Business Logic Integrity
-- Risk: Low-consensus titles leak into 'High-Yield Anchor' tier, corrupting licensing advice.
-- Expected: violation_count = 0.
-- ============================================================================
SELECT
  'Check 2: Business Logic Integrity' AS check_name,
  COUNTIF(screening_tier = 'High-Yield Anchor' AND (average_rating < 6.8 OR num_votes < 2500)) AS anchor_threshold_violations,
  COUNTIF(screening_tier = 'Dead-Weight' AND (average_rating >= 5.0 AND num_votes >= 1000)) AS deadweight_threshold_violations,
  COUNTIF(is_viable_candidate = TRUE AND screening_tier != 'High-Yield Anchor') AS flag_tier_mismatches,
  CASE
    WHEN COUNTIF(screening_tier = 'High-Yield Anchor' AND (average_rating < 6.8 OR num_votes < 2500)) = 0
     AND COUNTIF(is_viable_candidate = TRUE AND screening_tier != 'High-Yield Anchor') = 0 THEN 'PASSED'
    ELSE 'FAILED'
  END AS check_status
FROM `seis732-fast-catalog-project.curated.curated_titles_screened`;

-- ============================================================================
-- Check 3: Bridge Relationship & Runtime Reconciliation Integrity
-- Risk: Orphaned bridge rows or unweighted joins inflate total runtime hours.
-- Expected: orphan_bridge_records = 0, runtime_minute_delta < 5.0.
-- ============================================================================
WITH pre_join_runtime AS (
  -- Calculate total runtime directly from the title entity BEFORE joining the bridge
  SELECT
    SUM(runtime_minutes) AS unjoined_total_minutes
  FROM `seis732-fast-catalog-project.curated.curated_titles_screened`
  WHERE runtime_minutes > 0
    AND genres IS NOT NULL
    AND genres != '\\N'
    AND TRIM(genres) != ''
),
post_join_runtime AS (
  -- Calculate weighted runtime AFTER joining the bridge table
  SELECT
    SUM(s.runtime_minutes * g.weighting_factor) AS joined_weighted_minutes
  FROM `seis732-fast-catalog-project.curated.curated_titles_screened` s
  INNER JOIN `seis732-fast-catalog-project.curated.curated_title_genres` g
    ON s.tconst = g.tconst
  WHERE s.runtime_minutes > 0
)
SELECT
  'Check 3: Bridge & Runtime Reconciliation' AS check_name,
  (SELECT COUNT(*)
   FROM `seis732-fast-catalog-project.curated.curated_title_genres` g
   LEFT JOIN `seis732-fast-catalog-project.curated.curated_titles_screened` s ON g.tconst = s.tconst
   WHERE s.tconst IS NULL) AS orphan_bridge_records,
  pre.unjoined_total_minutes,
  ROUND(post.joined_weighted_minutes, 2) AS joined_weighted_minutes,
  ROUND(ABS(pre.unjoined_total_minutes - post.joined_weighted_minutes), 2) AS runtime_minute_delta,
  CASE
    WHEN (SELECT COUNT(*)
          FROM `seis732-fast-catalog-project.curated.curated_title_genres` g
          LEFT JOIN `seis732-fast-catalog-project.curated.curated_titles_screened` s ON g.tconst = s.tconst
          WHERE s.tconst IS NULL) = 0
     AND ABS(pre.unjoined_total_minutes - post.joined_weighted_minutes) < 5.0 THEN 'PASSED'
    ELSE 'FAILED'
  END AS check_status
FROM pre_join_runtime pre
CROSS JOIN post_join_runtime post;