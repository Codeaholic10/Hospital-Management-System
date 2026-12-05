-- =====================================================================
-- 04_outcomes.sql — Who dies in hospital, and which hospitals do better
--                   than expected?
-- Skills: rates, multi-CTE pipelines, risk adjustment by indirect
--         standardisation (observed / expected)
--
-- In-hospital death = patient_disposition 'Expired'.
-- Risk adjustment: a hospital's expected deaths (or bed-days) is what it
-- would have had if each of its patients had the statewide average
-- outcome for patients in the same DRG and severity / risk group. An
-- O/E ratio above 1 is worse than expected, below 1 is better.
-- =====================================================================


-- Q21. What is the in-hospital mortality rate, and how well does the
--      APR risk-of-mortality class separate low- from high-risk patients?
--
--   Finding: 2.48% of stays end in death (54,460). The APR risk class
--   predicts this well: 0.06% for Minor up to 22.7% for Extreme. Extreme-
--   risk patients are 7.8% of stays but 71% of deaths.
SELECT
    risk_of_mortality,
    COUNT(*)                                                                   AS stays,
    COUNT(*) FILTER (WHERE patient_disposition = 'Expired')                    AS deaths,
    ROUND(100.0 * COUNT(*) FILTER (WHERE patient_disposition = 'Expired') / COUNT(*), 2) AS mortality_pct
FROM fact_discharges
GROUP BY ROLLUP (risk_of_mortality)
ORDER BY CASE risk_of_mortality WHEN 'Minor' THEN 1 WHEN 'Moderate' THEN 2 WHEN 'Major' THEN 3
                                WHEN 'Extreme' THEN 4 WHEN 'Undetermined' THEN 5 ELSE 6 END;


-- Q22. Which conditions cause the most in-hospital deaths?
--
--   Finding: Septicemia causes one in three in-hospital deaths (18,138;
--   33.3%), with an 11.1% mortality rate.
SELECT
    d.diagnosis_description,
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired')                    AS deaths,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired')
          / SUM(COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired')) OVER (), 1) AS pct_of_all_deaths,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Expired') / COUNT(*), 1) AS mortality_pct
FROM fact_discharges f
JOIN dim_diagnosis d USING (diagnosis_code)
GROUP BY d.diagnosis_description
ORDER BY deaths DESC
LIMIT 10;


-- Q23. Sepsis is the #1 cause of death. How do outcomes change with age?
--
--   Finding: For sepsis patients 70+, 14.9% die in hospital and 5.0% go to
--   hospice. Only 25% go home, against 84% of children.
SELECT
    age_group,
    COUNT(*)                                                                         AS stays,
    ROUND(100.0 * COUNT(*) FILTER (WHERE patient_disposition = 'Expired') / COUNT(*), 1)       AS died_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE patient_disposition LIKE 'Hospice%') / COUNT(*), 1)   AS hospice_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE patient_disposition = 'Home or Self Care') / COUNT(*), 1) AS home_pct
FROM fact_discharges
WHERE diagnosis_code = 'INF002'          -- septicemia
GROUP BY age_group
ORDER BY CASE age_group WHEN '0-17' THEN 1 WHEN '18-29' THEN 2 WHEN '30-49' THEN 3
                        WHEN '50-69' THEN 4 ELSE 5 END;


-- Q24. Risk-adjusted mortality: which general hospitals (2,000+ stays,
--      50+ expected deaths) have the most and fewest deaths relative to
--      their case mix? Specialty hospitals are excluded (00_peer_groups.sql):
--      a palliative-care hospital would otherwise top the list and rehab
--      hospitals would look best.
--
--   Finding: Among comparable general hospitals, deaths range from 0.32x
--   expected (NYU Langone Brooklyn) to 1.73x (Crouse, St John's Episcopal).
--   All 4 NYU Langone general hospitals are in the best 5. These are point
--   estimates; significance testing comes in a later step.
WITH state_rate AS (                       -- statewide death rate per DRG x risk group
    SELECT drg_code, risk_of_mortality,
           AVG((patient_disposition = 'Expired')::INT) AS death_rate
    FROM fact_discharges
    WHERE risk_of_mortality <> 'Undetermined'
    GROUP BY drg_code, risk_of_mortality
),
hospital_oe AS (
    SELECT
        f.facility_id,
        COUNT(*)                                           AS stays,
        SUM((f.patient_disposition = 'Expired')::INT)      AS observed_deaths,
        SUM(r.death_rate)                                  AS expected_deaths
    FROM fact_discharges f
    JOIN state_rate r USING (drg_code, risk_of_mortality)
    JOIN analytics.hospital_peer_group pg USING (facility_id)
    WHERE pg.peer_group = 'General acute'
    GROUP BY f.facility_id
    HAVING COUNT(*) >= 2000 AND SUM(r.death_rate) >= 50
),
ranked AS (
    SELECT h.*,
           observed_deaths / expected_deaths                             AS oe_ratio,
           RANK() OVER (ORDER BY observed_deaths / expected_deaths DESC) AS worst_rank,
           RANK() OVER (ORDER BY observed_deaths / expected_deaths ASC)  AS best_rank
    FROM hospital_oe h
)
SELECT
    CASE WHEN worst_rank <= 5 THEN 'More deaths than expected'
         ELSE 'Fewer deaths than expected' END            AS grp,
    fa.facility_name,
    r.stays,
    r.observed_deaths,
    ROUND(r.expected_deaths)                              AS expected_deaths,
    ROUND(r.oe_ratio::NUMERIC, 2)                         AS oe_ratio
FROM ranked r
JOIN dim_facility fa USING (facility_id)
WHERE worst_rank <= 5 OR best_rank <= 5
ORDER BY r.oe_ratio DESC;


-- Q25. Risk-adjusted length of stay: which general hospitals (2,000+ stays)
--      keep patients longest relative to case mix, and how many excess
--      bed-days does that create?
--
--   Finding: Safety-net hospitals keep patients longest for their case mix.
--   Bellevue (O/E 1.32) generates 60,083 excess bed-days, and 4 of the top 7
--   are NYC Health + Hospitals facilities. This may reflect discharge
--   barriers (placement, coverage) rather than care quality.
WITH state_los AS (                        -- statewide mean LOS per DRG x severity
    SELECT drg_code, severity_code, AVG(length_of_stay) AS mean_los
    FROM fact_discharges
    GROUP BY drg_code, severity_code
),
hospital_los AS (
    SELECT
        f.facility_id,
        COUNT(*)                   AS stays,
        SUM(f.length_of_stay)      AS observed_days,
        SUM(s.mean_los)            AS expected_days
    FROM fact_discharges f
    JOIN state_los s USING (drg_code, severity_code)
    JOIN analytics.hospital_peer_group pg USING (facility_id)
    WHERE pg.peer_group = 'General acute'
    GROUP BY f.facility_id
    HAVING COUNT(*) >= 2000
)
SELECT
    fa.facility_name,
    fa.health_service_area,
    h.stays,
    ROUND((h.observed_days / h.expected_days)::NUMERIC, 2)    AS los_oe_ratio,
    ROUND(h.observed_days - h.expected_days)                   AS excess_bed_days
FROM hospital_los h
JOIN dim_facility fa USING (facility_id)
ORDER BY los_oe_ratio DESC
LIMIT 10;
