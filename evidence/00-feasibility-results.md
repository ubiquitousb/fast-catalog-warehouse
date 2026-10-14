# P0 Feasibility Results & Profile Summary

All queries were executed against `bigquery-public-data.imdb` in my BigQuery project console - seis732-fast-catalog-project.

## 1. Schema Inspection (`title_basics`)
- **Key Identifiers & Descriptive Fields:**
  - `tconst` (STRING): Unique title identifier
  - `title_type` (STRING): Media category (e.g., 'movie', 'tvSeries')
  - `primary_title` (STRING)
  - `original_title` (STRING): Production title strings
  - `genres` (STRING): Comma-delimited list of assigned genres
- **Numeric Fields:**
  - `start_year` (INT64)
  - `end_year` (INT64)
  - `runtime_minutes` (INT64)
  - `is_adult` (INT64)
  - All columns are documented as nullable (`is_nullable = YES`), and numeric fields are stored as native 
  integer types rather than raw string sentinels.

## 2. Table Scale
- `title_basics`: 12,852,090 total entities.
- `title_ratings`: 1,719,179 rated entities.

## 3. Key Integrity and Time Coverage (Filtered Scope)
- **Movies (`movie`):**
  - Record count: 759,083
  - Earliest year: 1894 | Latest year: 2032(announced/upcoming)
  - `tconst` null count: 0 (100% distinct)
- **Television Series (`tvSeries`):**
  - Record count: 306,648
  - Earliest year: 1908 | Latest year: 2030(announced/upcoming)
  - `tconst` null count: 0 (100% distinct)