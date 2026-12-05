-- =====================================================================
-- 06_hospital_benchmarking.sql — How do hospitals compare with their peers?
-- Skills: PARTITION BY ranking, DISTINCT ON, running totals, NTILE,
--         PERCENT_RANK scorecards
-- =====================================================================


-- Q31. What are the 3 busiest hospitals in each region?
--
--   Finding: Regional concentration varies widely. One hospital (Wilson
--   Medical Center) handles half the Southern Tier's stays, while NYC's
--   busiest hospital has only 5.4% of the city's.
WITH ranked AS (
    SELECT
        fa.health_service_area,
        fa.facility_name,
        COUNT(*)                                                                  AS stays,
        ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY fa.health_service_area), 1) AS pct_of_region,
        RANK() OVER (PARTITION BY fa.health_service_area ORDER BY COUNT(*) DESC)  AS rank_in_region
    FROM fact_discharges f
    JOIN dim_facility fa USING (facility_id)
    GROUP BY fa.health_service_area, fa.facility_id, fa.facility_name
)
SELECT *
FROM ranked
WHERE rank_in_region <= 3
ORDER BY health_service_area, rank_in_region;


-- Q32. How concentrated is inpatient care? How many hospitals handle
--      half of all stays in the state?
--
--   Finding: 36 of 205 hospitals (18%) handle half of all stays, and 82
--   handle 80%.
WITH hosp AS (
    SELECT facility_id, COUNT(*) AS stays
    FROM fact_discharges
    WHERE facility_id IS NOT NULL
    GROUP BY facility_id
),
running AS (
    SELECT
        ROW_NUMBER() OVER (ORDER BY stays DESC)                               AS hospital_rank,
        100.0 * SUM(stays) OVER (ORDER BY stays DESC) / SUM(stays) OVER ()   AS cumulative_pct
    FROM hosp
)
SELECT
    (SELECT COUNT(*) FROM hosp)                                AS hospitals,
    MIN(hospital_rank) FILTER (WHERE cumulative_pct >= 25)     AS hospitals_for_25pct,
    MIN(hospital_rank) FILTER (WHERE cumulative_pct >= 50)     AS hospitals_for_50pct,
    MIN(hospital_rank) FILTER (WHERE cumulative_pct >= 80)     AS hospitals_for_80pct
FROM running;


-- Q33. For the 10 highest-volume surgical DRGs, which hospital is the
--      market leader statewide, and what share does it hold?
--
--   Finding: Some procedures are concentrated in a few hospitals. Bellevue
--   performs 19.4% of all obesity surgery in the state, and Hospital for
--   Special Surgery does 12.3% of knee replacements and 10.5% of spinal
--   fusions.
WITH surgical AS (
    SELECT f.drg_code
    FROM fact_discharges f
    JOIN dim_drg g USING (drg_code)
    WHERE g.medical_surgical = 'Surgical'
    GROUP BY f.drg_code
    ORDER BY COUNT(*) DESC
    LIMIT 10
),
share AS (
    SELECT
        f.drg_code,
        f.facility_id,
        COUNT(*)                                                         AS stays,
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY f.drg_code)  AS market_share
    FROM fact_discharges f
    JOIN surgical USING (drg_code)
    WHERE f.facility_id IS NOT NULL
    GROUP BY f.drg_code, f.facility_id
)
SELECT DISTINCT ON (s.drg_code)
    g.drg_description,
    fa.facility_name   AS market_leader,
    s.stays,
    ROUND(s.market_share, 1) AS market_share_pct
FROM share s
JOIN dim_drg g       USING (drg_code)
JOIN dim_facility fa USING (facility_id)
ORDER BY s.drg_code, s.market_share DESC;


-- Q34. Do general hospitals with sicker patients cost more per stay?
--      Split them (1,000+ stays) into quartiles by case mix.
--
--   Finding: Among general hospitals, cost per stay rises 40% from the
--   least-sick quartile ($17,768) to the sickest ($24,864), while length of
--   stay stays flat (5.2-5.6 days). Sicker patients need more intensive
--   care, not longer stays.
WITH hosp AS (
    SELECT
        f.facility_id,
        COUNT(*)                                                              AS stays,
        AVG(f.severity_code) FILTER (WHERE f.severity_code > 0)               AS avg_severity,
        100.0 * COUNT(*) FILTER (WHERE f.severity_code >= 3) / COUNT(*)       AS pct_major_extreme,
        AVG(f.total_costs)                                                    AS avg_cost,
        AVG(f.length_of_stay)                                                 AS avg_los
    FROM fact_discharges f
    JOIN analytics.hospital_peer_group pg USING (facility_id)
    WHERE pg.peer_group = 'General acute' AND f.total_charges >= 100
    GROUP BY f.facility_id
    HAVING COUNT(*) >= 1000
),
quartiles AS (
    SELECT h.*, NTILE(4) OVER (ORDER BY avg_severity) AS case_mix_quartile
    FROM hosp h
)
SELECT
    case_mix_quartile,                                   -- 1 = least sick, 4 = sickest
    COUNT(*)                               AS hospitals,
    ROUND(AVG(avg_severity), 2)            AS avg_severity,
    ROUND(AVG(pct_major_extreme), 1)       AS pct_major_extreme,
    ROUND(AVG(avg_los), 1)                 AS avg_los,
    ROUND(AVG(avg_cost))                   AS avg_cost_per_stay
FROM quartiles
GROUP BY case_mix_quartile
ORDER BY case_mix_quartile;


-- Q35. Hospital scorecard: rank every large general hospital (5,000+
--      stays) on case mix, efficiency, mortality and pricing as percentiles
--      (100 = best among peers; for case mix, 100 = sickest patients).
--      Shows the 15 best on efficiency + mortality combined.
--
--   Finding: NYU Langone's 4 general hospitals take the top 4 places: all at
--   or above the 94th percentile for efficiency and 96th for mortality. They
--   rank lower on pricing (27th-44th percentile), meaning higher markups.
WITH death_rate AS (
    SELECT drg_code, risk_of_mortality, AVG((patient_disposition = 'Expired')::INT) AS rate
    FROM fact_discharges
    WHERE risk_of_mortality <> 'Undetermined'
    GROUP BY drg_code, risk_of_mortality
),
los_norm AS (
    SELECT drg_code, severity_code, AVG(length_of_stay) AS mean_los
    FROM fact_discharges
    GROUP BY drg_code, severity_code
),
hosp AS (
    SELECT
        f.facility_id,
        COUNT(*)                                                          AS stays,
        AVG(f.severity_code) FILTER (WHERE f.severity_code > 0)           AS avg_severity,
        SUM(f.length_of_stay) / SUM(l.mean_los)                           AS los_oe,
        SUM((f.patient_disposition = 'Expired')::INT) / NULLIF(SUM(d.rate), 0) AS mortality_oe,
        SUM(f.total_charges) FILTER (WHERE f.total_charges >= 100)
          / SUM(f.total_costs) FILTER (WHERE f.total_charges >= 100)      AS markup
    FROM fact_discharges f
    JOIN los_norm  l USING (drg_code, severity_code)
    LEFT JOIN death_rate d USING (drg_code, risk_of_mortality)
    JOIN analytics.hospital_peer_group pg USING (facility_id)
    WHERE pg.peer_group = 'General acute'
    GROUP BY f.facility_id
    HAVING COUNT(*) >= 5000
)
SELECT
    fa.facility_name,
    h.stays,
    ROUND(h.los_oe::NUMERIC, 2)                                            AS los_oe,
    ROUND(h.mortality_oe::NUMERIC, 2)                                      AS mortality_oe,
    ROUND(h.markup::NUMERIC, 2)                                            AS markup,
    ROUND(100 * PERCENT_RANK() OVER (ORDER BY h.avg_severity))             AS case_mix_pctl,
    ROUND(100 * PERCENT_RANK() OVER (ORDER BY h.los_oe DESC))              AS efficiency_pctl,
    ROUND(100 * PERCENT_RANK() OVER (ORDER BY h.mortality_oe DESC))        AS mortality_pctl,
    ROUND(100 * PERCENT_RANK() OVER (ORDER BY h.markup DESC))              AS pricing_pctl
FROM hosp h
JOIN dim_facility fa USING (facility_id)
ORDER BY (PERCENT_RANK() OVER (ORDER BY h.los_oe DESC)
        + PERCENT_RANK() OVER (ORDER BY h.mortality_oe DESC)) DESC
LIMIT 15;
