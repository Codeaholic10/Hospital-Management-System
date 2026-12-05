-- =====================================================================
-- 04_data_quality.sql
-- Data quality report for the loaded data. One row per check.
--
--   severity ERROR : must be 0, otherwise the load is wrong  -> PASS / FAIL
--   severity INFO  : a known quirk of the source, kept and documented -> NOTE
--
-- Findings and decisions are written up in docs/data_quality_report.md.
-- =====================================================================

WITH f AS (
    SELECT
        COUNT(*)                                                           AS total_rows,
        COUNT(*) FILTER (WHERE discharge_year <> 2024)                     AS wrong_year,
        COUNT(*) FILTER (WHERE facility_id IS NULL)                        AS redacted_facility,
        COUNT(*) FILTER (WHERE los_is_capped)                              AS los_capped,
        COUNT(*) FILTER (WHERE zip3 IS NULL AND is_out_of_state IS NULL)   AS zip_unknown,
        COUNT(*) FILTER (WHERE is_out_of_state)                            AS out_of_state,
        COUNT(*) FILTER (WHERE gender = 'U')                               AS gender_unknown,
        COUNT(*) FILTER (WHERE payer_primary IS NULL)                      AS payer_missing,
        COUNT(*) FILTER (WHERE payer_secondary = payer_primary)            AS payer2_same_as_payer1,
        COUNT(*) FILTER (WHERE severity_code = 0)                          AS severity_undetermined,
        COUNT(*) FILTER (WHERE procedure_code IS NULL)                     AS no_procedure,
        COUNT(*) FILTER (WHERE total_charges < 100)                        AS charges_under_100,
        COUNT(*) FILTER (WHERE total_costs > total_charges)                AS cost_above_charges,
        COUNT(*) FILTER (WHERE type_of_admission = 'Newborn'
                           AND birth_weight_grams IS NULL)                 AS newborn_no_weight,
        COUNT(*) FILTER (WHERE birth_weight_grams < 500
                            OR birth_weight_grams > 6000)                  AS weight_implausible
    FROM fact_discharges
),
s AS (
    SELECT COUNT(*) AS staging_rows
    FROM staging.stg_discharges
),
dup AS (
    SELECT (SELECT COUNT(*) FROM staging.stg_discharges)
         - (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM staging.stg_discharges) d) AS duplicate_rows
),
names AS (
    SELECT COUNT(*) AS shared_names
    FROM (
        SELECT facility_name
        FROM dim_facility
        GROUP BY facility_name
        HAVING COUNT(*) > 1
    ) x
)
SELECT
    c.check_id,
    c.severity,
    c.check_name,
    c.affected,
    c.unit,
    CASE WHEN c.unit = 'rows' THEN ROUND(100.0 * c.affected / NULLIF(f.total_rows, 0), 2) END AS pct_of_rows,
    CASE
        WHEN c.severity = 'INFO' THEN 'NOTE'
        WHEN c.affected = 0      THEN 'PASS'
        ELSE 'FAIL'
    END AS result,
    c.handling
FROM f, s, dup, names,
LATERAL (VALUES
    ( 1, 'ERROR', 'Source rows missing from fact table',             s.staging_rows - f.total_rows, 'rows',
         'Every source row must load'),
    ( 2, 'ERROR', 'Discharge year is not 2024',                      f.wrong_year,             'rows',
         'File should contain 2024 only'),
    ( 3, 'INFO',  'Facility redacted for confidentiality',           f.redacted_facility,      'rows',
         'Kept with facility_id NULL; exclude from hospital comparisons'),
    ( 4, 'INFO',  'Facility name shared by 2+ facility ids',         names.shared_names,       'names',
         'Always group by facility_id, not facility_name'),
    ( 5, 'INFO',  'Exact duplicate rows in source',                  dup.duplicate_rows,       'rows',
         'Kept: no patient id, so identical rows can be different patients'),
    ( 6, 'INFO',  'Length of stay reported as 120+ days',            f.los_capped,             'rows',
         'Stored as 120 with los_is_capped = TRUE; average LOS is slightly understated'),
    ( 7, 'INFO',  'Patient ZIP missing',                             f.zip_unknown,            'rows',
         'zip3 and is_out_of_state left NULL'),
    ( 8, 'INFO',  'Patient lives out of state',                      f.out_of_state,           'rows',
         'is_out_of_state = TRUE, zip3 NULL'),
    ( 9, 'INFO',  'Gender unknown (U)',                              f.gender_unknown,         'rows',
         'Kept as U; exclude from gender splits'),
    (10, 'INFO',  'Primary payer missing',                           f.payer_missing,          'rows',
         'Kept as NULL; show as Unknown in payer mix'),
    (11, 'INFO',  'Secondary payer same as primary',                 f.payer2_same_as_payer1,  'rows',
         'Kept as published; use payer_primary for payer mix'),
    (12, 'INFO',  'Severity undetermined (ungroupable DRG 955/956)', f.severity_undetermined,  'rows',
         'Kept with severity_code 0; exclude from severity-adjusted metrics'),
    (13, 'INFO',  'No principal procedure recorded',                 f.no_procedure,           'rows',
         'Normal for medical stays; procedure_code NULL'),
    (14, 'INFO',  'Total charges under $100',                        f.charges_under_100,      'rows',
         'Implausible for an inpatient stay; exclude from cost and charge analysis'),
    (15, 'INFO',  'Estimated cost higher than charges',              f.cost_above_charges,     'rows',
         'Possible (costs are estimates); flag when computing markups'),
    (16, 'INFO',  'Newborn admission with no birth weight',          f.newborn_no_weight,      'rows',
         'Source has UNKN or blank; birth_weight_grams NULL'),
    (17, 'INFO',  'Birth weight under 500 g or over 6,000 g',        f.weight_implausible,     'rows',
         'Kept; treat as outliers in birth weight analysis')
) AS c (check_id, severity, check_name, affected, unit, handling)
ORDER BY c.check_id;
