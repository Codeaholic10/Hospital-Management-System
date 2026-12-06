-- =====================================================================
-- 06_analytics_checks.sql
-- Reconciliation tests for the analytics layer (including the Power BI fact). Every KPI table must add
-- back up to fact_discharges, and the risk-adjustment norms must balance
-- statewide (observed = expected across all stays, by construction).
-- Every row should read PASS.
-- =====================================================================

WITH fact AS (
    SELECT
        COUNT(*)                                                     AS stays,
        COUNT(*) FILTER (WHERE facility_id IS NULL)                  AS redacted_stays,
        SUM(total_charges) FILTER (WHERE total_charges >= 100)       AS valid_charges,
        SUM(total_charges) FILTER (WHERE total_charges >= 100
                                     AND facility_id IS NULL)        AS redacted_valid_charges,
        COUNT(*) FILTER (WHERE patient_disposition = 'Expired')      AS deaths
    FROM fact_discharges
),
balance AS (   -- statewide observed / expected must be exactly 1
    SELECT
        SUM(f.length_of_stay) / SUM(ln.mean_los)                                             AS los_oe,
        SUM((f.patient_disposition = 'Expired')::INT) FILTER (WHERE mn.death_rate IS NOT NULL)
            / SUM(mn.death_rate)                                                             AS mortality_oe,
        SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100) / SUM(cn.mean_charges)    AS charge_index
    FROM fact_discharges f
    JOIN analytics.los_norms ln             ON ln.drg_code = f.drg_code AND ln.severity_code = f.severity_code
    LEFT JOIN analytics.mortality_norms mn  ON mn.drg_code = f.drg_code AND mn.risk_of_mortality = f.risk_of_mortality
    LEFT JOIN analytics.charge_norms cn     ON cn.drg_code = f.drg_code AND cn.severity_code = f.severity_code
                                           AND f.total_charges >= 100
)
SELECT
    c.check_id,
    c.check_name,
    c.expected,
    c.actual,
    CASE WHEN ABS(c.expected - c.actual) < 1e-6 THEN 'PASS' ELSE 'FAIL' END AS result
FROM fact, balance,
LATERAL (VALUES
    ( 1, 'discharges view has one row per stay',
         fact.stays::NUMERIC,
         (SELECT COUNT(*) FROM analytics.discharges)::NUMERIC),
    ( 2, 'hospital_kpis + redacted stays = all stays',
         fact.stays::NUMERIC,
         (SELECT SUM(stays) FROM analytics.hospital_kpis) + fact.redacted_stays),
    ( 3, 'hospital_kpis has one row per hospital',
         (SELECT COUNT(*) FROM dim_facility)::NUMERIC,
         (SELECT COUNT(*) FROM analytics.hospital_kpis)::NUMERIC),
    ( 4, 'hospital_kpis + redacted charges = all valid charges',
         fact.valid_charges,
         (SELECT SUM(total_charges) FROM analytics.hospital_kpis) + fact.redacted_valid_charges),
    ( 5, 'hospital_kpis deaths + redacted deaths = all deaths',
         fact.deaths::NUMERIC,
         (SELECT SUM(deaths) FROM analytics.hospital_kpis)
           + (SELECT COUNT(*) FROM fact_discharges WHERE facility_id IS NULL AND patient_disposition = 'Expired')),
    ( 6, 'drg_kpis stays = all stays',
         fact.stays::NUMERIC,
         (SELECT SUM(stays) FROM analytics.drg_kpis)),
    ( 7, 'drg_kpis charges = all valid charges',
         fact.valid_charges,
         (SELECT SUM(total_charges) FROM analytics.drg_kpis)),
    ( 8, 'payer_kpis stays = all stays',
         fact.stays::NUMERIC,
         (SELECT SUM(stays) FROM analytics.payer_kpis)),
    ( 9, 'region_kpis stays = hospital_kpis stays',
         (SELECT SUM(stays) FROM analytics.hospital_kpis),
         (SELECT SUM(stays) FROM analytics.region_kpis)),
    (10, 'statewide_kpis stays = all stays',
         fact.stays::NUMERIC,
         (SELECT stays FROM analytics.statewide_kpis)::NUMERIC),
    (11, 'peer groups cover every hospital',
         (SELECT COUNT(*) FROM dim_facility)::NUMERIC,
         (SELECT COUNT(*) FROM analytics.hospital_peer_group)::NUMERIC),
    (12, 'statewide length of stay O/E = 1',
         1::NUMERIC, ROUND(balance.los_oe, 9)),
    (13, 'statewide mortality O/E = 1',
         1::NUMERIC, ROUND(balance.mortality_oe, 9)),
    (14, 'statewide charge index = 1',
         1::NUMERIC, ROUND(balance.charge_index, 9)),
    (15, 'pbi_discharge_summary stays = all stays',
         fact.stays::NUMERIC,
         (SELECT SUM(stays) FROM analytics.pbi_discharge_summary)),
    (16, 'pbi_discharge_summary deaths = all deaths',
         fact.deaths::NUMERIC,
         (SELECT SUM(deaths) FROM analytics.pbi_discharge_summary)),
    (17, 'pbi_discharge_summary charges = all valid charges',
         fact.valid_charges,
         (SELECT SUM(total_charges) FROM analytics.pbi_discharge_summary)),
    (18, 'pbi_discharge_summary LOS O/E = 1 statewide',
         1::NUMERIC,
         (SELECT ROUND(SUM(bed_days) / SUM(expected_bed_days), 9) FROM analytics.pbi_discharge_summary)),
    (19, 'pbi_discharge_summary mortality O/E = 1 statewide',
         1::NUMERIC,
         (SELECT ROUND(SUM(deaths_risk_rated) / SUM(expected_deaths), 9) FROM analytics.pbi_discharge_summary))
) AS c (check_id, check_name, expected, actual)
ORDER BY c.check_id;
