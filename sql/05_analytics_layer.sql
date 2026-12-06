-- =====================================================================
-- 05_analytics_layer.sql
-- Reporting layer for notebooks, dashboards and BI tools.
--
--   staging.*   raw file, all TEXT                       (01)
--   public.*    typed star schema                        (02, 03)
--   analytics.* business definitions and KPIs            (this file)
--
-- Every KPI is defined once here, so the dashboard, the notebook and ad
-- hoc SQL all report the same numbers. Heavy aggregates are materialized
-- views; after reloading the fact table run:  SELECT analytics.refresh_all();
--
-- Conventions used throughout:
--   * Death = patient_disposition 'Expired' (in-hospital death).
--   * Money metrics exclude the 42 stays with charges under $100
--     (see docs/data_quality_report.md, check 14).
--   * Expected values come from statewide norms (indirect standardisation):
--     LOS and charges by DRG x severity, deaths by DRG x risk of mortality.
--     O/E above 1 = worse (longer / more deaths) than expected.
--   * Redacted stays (no facility) count in statewide, DRG and payer totals
--     but not in hospital or region KPIs.
-- =====================================================================

DROP SCHEMA IF EXISTS analytics CASCADE;
CREATE SCHEMA analytics;


-- ---------------------------------------------------------------------
-- Shared business definitions
-- ---------------------------------------------------------------------

CREATE FUNCTION analytics.payer_group(payer TEXT) RETURNS TEXT
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
        WHEN payer = 'Medicare'                                          THEN 'Medicare'
        WHEN payer = 'Medicaid'                                          THEN 'Medicaid'
        WHEN payer IN ('Private Health Insurance', 'Blue Cross/Blue Shield') THEN 'Private'
        WHEN payer = 'Self-Pay'                                          THEN 'Self-pay'
        WHEN payer IS NULL                                               THEN 'Unknown'
        ELSE 'Other'   -- Federal/State/Local/VA, Corrections, Managed Care Unspecified, Misc
    END
$$;

CREATE FUNCTION analytics.los_band(days INT) RETURNS TEXT
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
        WHEN days <= 3  THEN '1-3 days'
        WHEN days <= 7  THEN '4-7 days'
        WHEN days <= 14 THEN '8-14 days'
        WHEN days <= 30 THEN '15-30 days'
        ELSE '31+ days'
    END
$$;

CREATE FUNCTION analytics.age_group_order(age_group TEXT) RETURNS INT
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE age_group
        WHEN '0-17' THEN 1 WHEN '18-29' THEN 2 WHEN '30-49' THEN 3
        WHEN '50-69' THEN 4 WHEN '70 or Older' THEN 5
    END
$$;


-- ---------------------------------------------------------------------
-- 1. Hospital peer groups — which hospitals are fair to compare
--
-- Benchmarking a rehab hospital (almost no deaths) or a palliative-care
-- hospital (most patients die) against general hospitals produces
-- meaningless rankings. Each hospital is classified from its own patient
-- mix, so the rule is reproducible and needs no outside list:
--
--   end-of-life     20%+ of stays end in death or hospice
--   cancer          25%+ of stays have a cancer (CCSR NEO*) diagnosis
--   children's      50%+ of patients are aged 0-17
--   single service  35%+ of stays fall in one body system (MDC),
--                   e.g. orthopedics, psychiatry, rehab, addiction
--   general acute   everything else
--
-- The cut-offs sit in clear gaps in the data: the four cancer hospitals
-- have 42-50% cancer stays and the next hospital has 11%.
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.hospital_peer_group AS
WITH mdc_share AS (
    SELECT facility_id, MAX(pct) AS top_mdc_pct
    FROM (
        SELECT facility_id,
               100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY facility_id) AS pct
        FROM fact_discharges
        WHERE facility_id IS NOT NULL
        GROUP BY facility_id, mdc_code
    ) x
    GROUP BY facility_id
),
mix AS (
    SELECT
        facility_id,
        COUNT(*)                                                           AS stays,
        100.0 * AVG((age_group = '0-17')::INT)                             AS pct_pediatric,
        100.0 * AVG((diagnosis_code LIKE 'NEO%')::INT)                     AS pct_cancer,
        100.0 * AVG((patient_disposition = 'Expired'
                     OR patient_disposition LIKE 'Hospice%')::INT)         AS pct_end_of_life
    FROM fact_discharges
    WHERE facility_id IS NOT NULL
    GROUP BY facility_id
)
SELECT
    m.facility_id,
    m.stays,
    ROUND(s.top_mdc_pct, 1)       AS top_mdc_pct,
    ROUND(m.pct_pediatric, 1)     AS pct_pediatric,
    ROUND(m.pct_cancer, 1)        AS pct_cancer,
    ROUND(m.pct_end_of_life, 1)   AS pct_end_of_life,
    CASE
        WHEN m.pct_end_of_life >= 20 THEN 'Specialty: end-of-life'
        WHEN m.pct_cancer      >= 25 THEN 'Specialty: cancer'
        WHEN m.pct_pediatric   >= 50 THEN 'Specialty: children''s'
        WHEN s.top_mdc_pct     >= 35 THEN 'Specialty: single service'
        ELSE 'General acute'
    END                           AS peer_group
FROM mix m
JOIN mdc_share s USING (facility_id);

CREATE UNIQUE INDEX ON analytics.hospital_peer_group (facility_id);


-- ---------------------------------------------------------------------
-- 2. Statewide norms used for risk adjustment
-- ---------------------------------------------------------------------

-- Expected length of stay for each DRG x severity
CREATE MATERIALIZED VIEW analytics.los_norms AS
SELECT drg_code, severity_code,
       COUNT(*)              AS stays,
       AVG(length_of_stay)   AS mean_los
FROM fact_discharges
GROUP BY drg_code, severity_code;

CREATE UNIQUE INDEX ON analytics.los_norms (drg_code, severity_code);

-- Expected death rate for each DRG x risk of mortality
CREATE MATERIALIZED VIEW analytics.mortality_norms AS
SELECT drg_code, risk_of_mortality,
       COUNT(*)                                        AS stays,
       AVG((patient_disposition = 'Expired')::INT)     AS death_rate
FROM fact_discharges
WHERE risk_of_mortality <> 'Undetermined'
GROUP BY drg_code, risk_of_mortality;

CREATE UNIQUE INDEX ON analytics.mortality_norms (drg_code, risk_of_mortality);

-- Expected charges and costs for each DRG x severity
CREATE MATERIALIZED VIEW analytics.charge_norms AS
SELECT drg_code, severity_code,
       COUNT(*)            AS stays,
       AVG(total_charges)  AS mean_charges,
       AVG(total_costs)    AS mean_costs
FROM fact_discharges
WHERE total_charges >= 100
GROUP BY drg_code, severity_code;

CREATE UNIQUE INDEX ON analytics.charge_norms (drg_code, severity_code);


-- ---------------------------------------------------------------------
-- 3. analytics.discharges — one flat, labelled row per stay
--    The table to point Power BI / Tableau / pandas at.
-- ---------------------------------------------------------------------

CREATE VIEW analytics.discharges AS
SELECT
    f.discharge_id,

    -- hospital
    f.facility_id,
    COALESCE(fa.facility_name, 'Redacted for Confidentiality')  AS facility_name,
    fa.hospital_county,
    COALESCE(fa.health_service_area, 'Redacted')                AS region,
    COALESCE(pg.peer_group, 'Redacted')                         AS peer_group,

    -- patient
    f.age_group,
    analytics.age_group_order(f.age_group)                      AS age_group_order,
    f.gender,
    f.race,
    f.ethnicity,
    f.zip3,
    f.is_out_of_state,

    -- stay
    f.type_of_admission,
    f.is_emergency_dept,
    f.length_of_stay,
    analytics.los_band(f.length_of_stay)                        AS los_band,
    f.los_is_capped,
    f.patient_disposition,
    f.patient_disposition = 'Expired'                           AS is_death,
    f.patient_disposition = 'Left Against Medical Advice'       AS is_left_ama,
    f.patient_disposition = 'Home or Self Care'                 AS is_discharged_home,

    -- clinical
    f.diagnosis_code,
    dx.diagnosis_description,
    f.procedure_code,
    px.procedure_description,
    f.drg_code,
    g.drg_description,
    g.medical_surgical,
    f.mdc_code,
    m.mdc_description,
    f.severity_code,
    s.severity_description,
    f.risk_of_mortality,
    f.birth_weight_grams,

    -- payer
    COALESCE(f.payer_primary, 'Unknown')                        AS payer_primary,
    analytics.payer_group(f.payer_primary)                      AS payer_group,

    -- money
    f.total_charges,
    f.total_costs,
    f.total_charges >= 100                                      AS has_valid_charges
FROM fact_discharges f
LEFT JOIN dim_facility                 fa ON fa.facility_id    = f.facility_id
LEFT JOIN analytics.hospital_peer_group pg ON pg.facility_id   = f.facility_id
JOIN      dim_diagnosis                dx ON dx.diagnosis_code = f.diagnosis_code
LEFT JOIN dim_procedure                px ON px.procedure_code = f.procedure_code
JOIN      dim_drg                      g  ON g.drg_code        = f.drg_code
JOIN      dim_mdc                      m  ON m.mdc_code        = f.mdc_code
JOIN      dim_severity                 s  ON s.severity_code   = f.severity_code;


-- ---------------------------------------------------------------------
-- 4. analytics.hospital_kpis — one row per hospital
--
-- is_benchmarkable marks general hospitals with 1,000+ stays. Mortality
-- O/E is only stable when expected_deaths is roughly 50 or more.
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.hospital_kpis AS
SELECT
    f.facility_id,
    fa.facility_name,
    fa.hospital_county,
    fa.health_service_area                                                       AS region,
    pg.peer_group,
    (pg.peer_group = 'General acute' AND COUNT(*) >= 1000)                       AS is_benchmarkable,

    -- volume
    COUNT(*)                                                                     AS stays,
    SUM(f.length_of_stay)                                                        AS bed_days,

    -- case mix
    ROUND(AVG(f.severity_code) FILTER (WHERE f.severity_code > 0), 3)            AS avg_severity,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.severity_code >= 3) / COUNT(*), 1)    AS pct_major_extreme,
    ROUND(100.0 * COUNT(*) FILTER (WHERE g.medical_surgical = 'Surgical') / COUNT(*), 1) AS pct_surgical,

    -- efficiency (risk-adjusted length of stay)
    ROUND(AVG(f.length_of_stay), 2)                                              AS avg_los,
    ROUND(SUM(ln.mean_los))                                                      AS expected_bed_days,
    ROUND(SUM(f.length_of_stay) / SUM(ln.mean_los), 3)                           AS los_oe,
    ROUND(SUM(f.length_of_stay) - SUM(ln.mean_los))                              AS excess_bed_days,

    -- outcomes (risk-adjusted mortality)
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired')                    AS deaths,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired') / COUNT(*), 2) AS mortality_pct,
    ROUND(SUM(mn.death_rate), 1)                                                 AS expected_deaths,
    ROUND(COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired' AND mn.death_rate IS NOT NULL)
          / NULLIF(SUM(mn.death_rate), 0), 3)                                    AS mortality_oe,

    -- finance (stays with charges >= $100)
    SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)                   AS total_charges,
    SUM(f.total_costs)   FILTER (WHERE f.total_charges >= 100)                   AS total_costs,
    ROUND(SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)
        / SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100), 2)           AS markup,
    ROUND(AVG(f.total_costs) FILTER (WHERE f.total_charges >= 100))              AS avg_cost_per_stay,
    ROUND(SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100)
        / SUM(f.length_of_stay) FILTER (WHERE f.total_charges >= 100))           AS cost_per_day,
    ROUND(SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)
        / SUM(cn.mean_charges), 3)                                               AS charge_index,  -- 1 = state average for same case mix
    ROUND(SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100)
        / SUM(cn.mean_costs), 3)                                                 AS cost_index,

    -- patient flow
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.is_emergency_dept) / COUNT(*), 1)     AS pct_emergency_dept,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Left Against Medical Advice') / COUNT(*), 2) AS pct_left_ama,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Home or Self Care') / COUNT(*), 1) AS pct_discharged_home,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.is_out_of_state)
          / NULLIF(COUNT(*) FILTER (WHERE f.is_out_of_state IS NOT NULL), 0), 1)  AS pct_out_of_state,

    -- payer mix
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Medicare') / COUNT(*), 1) AS pct_medicare,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Medicaid') / COUNT(*), 1) AS pct_medicaid,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Private')  / COUNT(*), 1) AS pct_private,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Self-pay') / COUNT(*), 1) AS pct_self_pay
FROM fact_discharges f
JOIN dim_facility                   fa ON fa.facility_id = f.facility_id
JOIN analytics.hospital_peer_group  pg ON pg.facility_id = f.facility_id
JOIN dim_drg                        g  ON g.drg_code     = f.drg_code
JOIN analytics.los_norms            ln ON ln.drg_code = f.drg_code AND ln.severity_code = f.severity_code
LEFT JOIN analytics.mortality_norms mn ON mn.drg_code = f.drg_code AND mn.risk_of_mortality = f.risk_of_mortality
LEFT JOIN analytics.charge_norms    cn ON cn.drg_code = f.drg_code AND cn.severity_code = f.severity_code
                                      AND f.total_charges >= 100
GROUP BY f.facility_id, fa.facility_name, fa.hospital_county, fa.health_service_area, pg.peer_group;

CREATE UNIQUE INDEX ON analytics.hospital_kpis (facility_id);


-- ---------------------------------------------------------------------
-- 5. analytics.drg_kpis — one row per APR-DRG
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.drg_kpis AS
SELECT
    g.drg_code,
    g.drg_description,
    g.medical_surgical,
    COUNT(*)                                                                    AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 3)                          AS pct_of_stays,
    SUM(f.length_of_stay)                                                       AS bed_days,
    ROUND(100.0 * SUM(f.length_of_stay) / SUM(SUM(f.length_of_stay)) OVER (), 3) AS pct_of_bed_days,
    ROUND(AVG(f.length_of_stay), 2)                                             AS avg_los,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.length_of_stay)               AS median_los,
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired')                   AS deaths,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired') / COUNT(*), 2) AS mortality_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.severity_code >= 3) / COUNT(*), 1)   AS pct_major_extreme,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.is_emergency_dept) / COUNT(*), 1)    AS pct_emergency_dept,
    COUNT(DISTINCT f.facility_id)                                               AS hospitals,
    SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)                  AS total_charges,
    SUM(f.total_costs)   FILTER (WHERE f.total_charges >= 100)                  AS total_costs,
    ROUND(SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)
        / SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100), 2)          AS markup,
    ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.total_charges)
           FILTER (WHERE f.total_charges >= 100))::NUMERIC)                     AS median_charge,
    ROUND(AVG(f.total_costs) FILTER (WHERE f.total_charges >= 100))             AS avg_cost
FROM fact_discharges f
JOIN dim_drg g ON g.drg_code = f.drg_code
GROUP BY g.drg_code, g.drg_description, g.medical_surgical;

CREATE UNIQUE INDEX ON analytics.drg_kpis (drg_code);


-- ---------------------------------------------------------------------
-- 6. analytics.payer_kpis — one row per payer group
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.payer_kpis AS
SELECT
    analytics.payer_group(f.payer_primary)                                      AS payer_group,
    COUNT(*)                                                                    AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)                          AS pct_of_stays,
    ROUND(100.0 * SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100)
        / SUM(SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100)) OVER (), 2) AS pct_of_costs,
    ROUND(AVG(f.length_of_stay), 2)                                             AS avg_los,
    ROUND(SUM(f.length_of_stay) / SUM(ln.mean_los), 3)                          AS los_oe,
    ROUND(AVG(f.severity_code) FILTER (WHERE f.severity_code > 0), 3)           AS avg_severity,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired') / COUNT(*), 2) AS mortality_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Left Against Medical Advice') / COUNT(*), 2) AS pct_left_ama,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.is_emergency_dept) / COUNT(*), 1)    AS pct_emergency_dept,
    ROUND(AVG(f.total_costs) FILTER (WHERE f.total_charges >= 100))             AS avg_cost
FROM fact_discharges f
JOIN analytics.los_norms ln ON ln.drg_code = f.drg_code AND ln.severity_code = f.severity_code
GROUP BY analytics.payer_group(f.payer_primary);

CREATE UNIQUE INDEX ON analytics.payer_kpis (payer_group);


-- ---------------------------------------------------------------------
-- 7. analytics.region_kpis — one row per Health Service Area
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.region_kpis AS
SELECT
    fa.health_service_area                                                      AS region,
    COUNT(DISTINCT f.facility_id)                                               AS hospitals,
    COUNT(*)                                                                    AS stays,
    SUM(f.length_of_stay)                                                       AS bed_days,
    ROUND(AVG(f.length_of_stay), 2)                                             AS avg_los,
    ROUND(SUM(f.length_of_stay) / SUM(ln.mean_los), 3)                          AS los_oe,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired') / COUNT(*), 2) AS mortality_pct,
    SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)                  AS total_charges,
    SUM(f.total_costs)   FILTER (WHERE f.total_charges >= 100)                  AS total_costs,
    ROUND(SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)
        / SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100), 2)          AS markup,
    ROUND(SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100)
        / SUM(f.length_of_stay) FILTER (WHERE f.total_charges >= 100))          AS cost_per_day,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Medicare') / COUNT(*), 1) AS pct_medicare,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Medicaid') / COUNT(*), 1) AS pct_medicaid,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(f.payer_primary) = 'Private')  / COUNT(*), 1) AS pct_private
FROM fact_discharges f
JOIN dim_facility        fa ON fa.facility_id = f.facility_id
JOIN analytics.los_norms ln ON ln.drg_code = f.drg_code AND ln.severity_code = f.severity_code
GROUP BY fa.health_service_area;

CREATE UNIQUE INDEX ON analytics.region_kpis (region);


-- ---------------------------------------------------------------------
-- 8. analytics.hospital_drg_prices — what each hospital typically charges
--    for a DRG at a given severity, against the statewide median.
--    Only combinations with 20+ stays, so the median is meaningful.
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.hospital_drg_prices AS
WITH hosp AS (
    SELECT facility_id, drg_code, severity_code,
           COUNT(*)                                                     AS stays,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_charges)   AS median_charge,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_costs)     AS median_cost
    FROM fact_discharges
    WHERE facility_id IS NOT NULL AND total_charges >= 100
    GROUP BY facility_id, drg_code, severity_code
    HAVING COUNT(*) >= 20
),
state AS (
    SELECT drg_code, severity_code,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_charges)   AS state_median_charge
    FROM fact_discharges
    WHERE total_charges >= 100
    GROUP BY drg_code, severity_code
)
SELECT
    h.facility_id,
    fa.facility_name,
    fa.health_service_area                                              AS region,
    h.drg_code,
    g.drg_description,
    h.severity_code,
    s.severity_description,
    h.stays,
    ROUND(h.median_charge::NUMERIC)                                     AS median_charge,
    ROUND(h.median_cost::NUMERIC)                                       AS median_cost,
    ROUND(st.state_median_charge::NUMERIC)                              AS state_median_charge,
    ROUND((h.median_charge / st.state_median_charge)::NUMERIC, 2)       AS price_ratio   -- 2.0 = twice the state median
FROM hosp h
JOIN state        st ON st.drg_code = h.drg_code AND st.severity_code = h.severity_code
JOIN dim_facility fa ON fa.facility_id   = h.facility_id
JOIN dim_drg      g  ON g.drg_code       = h.drg_code
JOIN dim_severity s  ON s.severity_code  = h.severity_code;

CREATE UNIQUE INDEX ON analytics.hospital_drg_prices (facility_id, drg_code, severity_code);


-- ---------------------------------------------------------------------
-- 9. analytics.statewide_kpis — headline numbers (one row)
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.statewide_kpis AS
SELECT
    COUNT(*)                                                                     AS stays,
    COUNT(DISTINCT facility_id)                                                  AS hospitals,
    SUM(length_of_stay)                                                          AS bed_days,
    ROUND(AVG(length_of_stay), 2)                                                AS avg_los,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY length_of_stay)                  AS median_los,
    COUNT(*) FILTER (WHERE patient_disposition = 'Expired')                      AS deaths,
    ROUND(100.0 * COUNT(*) FILTER (WHERE patient_disposition = 'Expired') / COUNT(*), 2) AS mortality_pct,
    SUM(total_charges) FILTER (WHERE total_charges >= 100)                       AS total_charges,
    SUM(total_costs)   FILTER (WHERE total_charges >= 100)                       AS total_costs,
    ROUND(SUM(total_charges) FILTER (WHERE total_charges >= 100)
        / SUM(total_costs) FILTER (WHERE total_charges >= 100), 2)               AS markup,
    ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_charges)
           FILTER (WHERE total_charges >= 100))::NUMERIC)                        AS median_charge,
    ROUND(AVG(total_costs) FILTER (WHERE total_charges >= 100))                  AS avg_cost_per_stay,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_emergency_dept) / COUNT(*), 1)       AS pct_emergency_dept,
    ROUND(100.0 * COUNT(*) FILTER (WHERE analytics.payer_group(payer_primary) IN ('Medicare', 'Medicaid'))
          / COUNT(*), 1)                                                         AS pct_government_payer
FROM fact_discharges;


-- ---------------------------------------------------------------------
-- 10. analytics.pbi_discharge_summary — fact table for the Power BI model
--
-- Grain: hospital x DRG x MDC x severity x payer group x age group
-- (~445k rows instead of 2.2M). It carries observed AND expected values
-- (bed-days, deaths, charges, costs), so ratios such as LOS O/E,
-- mortality O/E and the charge index stay correct under any filter:
-- each is SUM(observed) / SUM(expected) over the selected rows.
-- ---------------------------------------------------------------------

CREATE MATERIALIZED VIEW analytics.pbi_discharge_summary AS
SELECT
    f.facility_id,
    f.drg_code,
    f.mdc_code,
    f.severity_code,
    analytics.payer_group(f.payer_primary)                                                AS payer_group,
    f.age_group,

    COUNT(*)                                                                              AS stays,
    SUM(f.length_of_stay)                                                                 AS bed_days,
    SUM(ln.mean_los)                                                                      AS expected_bed_days,
    COUNT(*) FILTER (WHERE f.length_of_stay >= 15)                                        AS long_stays,
    COALESCE(SUM(f.length_of_stay) FILTER (WHERE f.length_of_stay >= 15), 0)              AS long_stay_bed_days,

    COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired')                             AS deaths,
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired' AND mn.death_rate IS NOT NULL) AS deaths_risk_rated,
    COALESCE(SUM(mn.death_rate), 0)                                                       AS expected_deaths,
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Left Against Medical Advice')         AS left_ama,
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Home or Self Care')                   AS discharged_home,
    COUNT(*) FILTER (WHERE f.patient_disposition LIKE 'Hospice%')                         AS hospice,
    COUNT(*) FILTER (WHERE f.is_emergency_dept)                                           AS ed_stays,

    COUNT(*) FILTER (WHERE f.total_charges >= 100)                                        AS priced_stays,
    COALESCE(SUM(f.length_of_stay) FILTER (WHERE f.total_charges >= 100), 0)              AS priced_bed_days,
    COALESCE(SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100), 0)               AS total_charges,
    COALESCE(SUM(f.total_costs)   FILTER (WHERE f.total_charges >= 100), 0)               AS total_costs,
    COALESCE(SUM(cn.mean_charges), 0)                                                     AS expected_charges,
    COALESCE(SUM(cn.mean_costs), 0)                                                       AS expected_costs
FROM fact_discharges f
JOIN analytics.los_norms            ln ON ln.drg_code = f.drg_code AND ln.severity_code = f.severity_code
LEFT JOIN analytics.mortality_norms mn ON mn.drg_code = f.drg_code AND mn.risk_of_mortality = f.risk_of_mortality
LEFT JOIN analytics.charge_norms    cn ON cn.drg_code = f.drg_code AND cn.severity_code = f.severity_code
                                      AND f.total_charges >= 100
GROUP BY f.facility_id, f.drg_code, f.mdc_code, f.severity_code, analytics.payer_group(f.payer_primary), f.age_group;

CREATE UNIQUE INDEX ON analytics.pbi_discharge_summary
    (facility_id, drg_code, mdc_code, severity_code, payer_group, age_group) NULLS NOT DISTINCT;


-- ---------------------------------------------------------------------
-- Refresh everything, in dependency order, after the fact table changes
-- ---------------------------------------------------------------------

CREATE FUNCTION analytics.refresh_all() RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    REFRESH MATERIALIZED VIEW analytics.hospital_peer_group;
    REFRESH MATERIALIZED VIEW analytics.los_norms;
    REFRESH MATERIALIZED VIEW analytics.mortality_norms;
    REFRESH MATERIALIZED VIEW analytics.charge_norms;
    REFRESH MATERIALIZED VIEW analytics.hospital_kpis;
    REFRESH MATERIALIZED VIEW analytics.drg_kpis;
    REFRESH MATERIALIZED VIEW analytics.payer_kpis;
    REFRESH MATERIALIZED VIEW analytics.region_kpis;
    REFRESH MATERIALIZED VIEW analytics.hospital_drg_prices;
    REFRESH MATERIALIZED VIEW analytics.statewide_kpis;
    REFRESH MATERIALIZED VIEW analytics.pbi_discharge_summary;
END
$$;
