-- =====================================================================
-- 00_build_database.sql
-- Builds the whole database in one go. Run from the repository root
-- (the \copy path below is relative to where psql is started):
--
--   python scripts/download_data.py
--   createdb -U postgres hospital_analytics
--   psql -U postgres -d hospital_analytics -f sql/00_build_database.sql
--
-- Takes a few minutes: 2.2M rows are loaded, typed and indexed.
-- =====================================================================

\set ON_ERROR_STOP on
\timing on

\echo '==> 1/4 staging table'
\ir 01_staging.sql

\echo '==> 2/4 loading data/raw/sparcs_inpatient_2024.csv'
\copy staging.stg_discharges FROM 'data/raw/sparcs_inpatient_2024.csv' WITH (FORMAT csv, HEADER match, ENCODING 'UTF8')

\echo '==> 3/4 star schema'
\ir 02_core_schema.sql
\ir 03_transform.sql

\echo '==> 4/4 data quality checks'
\ir 04_data_quality.sql
