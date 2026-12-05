-- =====================================================================
-- 03_operations.sql — How long do patients stay, and where do they go?
-- Skills: CASE bucketing, Pareto with running totals, conditional
--         aggregation, subqueries
-- =====================================================================


-- Q14. How does length of stay rise with severity of illness?
--
--   Finding: Median stay rises from 2 days (minor) to 10 days (extreme). 10%
--   of extreme cases stay 33+ days.
SELECT
    s.severity_description,
    COUNT(*)                                                         AS stays,
    ROUND(AVG(f.length_of_stay), 1)                                  AS avg_los,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.length_of_stay)    AS median_los,
    PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY f.length_of_stay)    AS p90_los
FROM fact_discharges f
JOIN dim_severity s USING (severity_code)
GROUP BY f.severity_code, s.severity_description
ORDER BY f.severity_code;


-- Q15. What share of stays, and of bed-days, are long stays?
--
--   Finding: Long stays drive bed use: the 7.7% of stays lasting 15+ days
--   consume 37% of all bed-days. More than half of stays (54%) are 3 days or
--   less but use only 18% of bed-days.
SELECT
    CASE
        WHEN length_of_stay <= 3  THEN '1-3 days'
        WHEN length_of_stay <= 7  THEN '4-7 days'
        WHEN length_of_stay <= 14 THEN '8-14 days'
        WHEN length_of_stay <= 30 THEN '15-30 days'
        ELSE '31+ days'
    END                                                                       AS los_band,
    COUNT(*)                                                                  AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                        AS pct_stays,
    ROUND(100.0 * SUM(length_of_stay) / SUM(SUM(length_of_stay)) OVER (), 1)  AS pct_bed_days
FROM fact_discharges
GROUP BY 1
ORDER BY MIN(length_of_stay);


-- Q16. Pareto: how few DRGs account for half of all bed-days?
--
--   Finding: 31 of 336 DRGs (9%) account for half of all bed-days, and 109
--   for 80%. A small set of conditions is where length-of-stay programs pay
--   off.
WITH drg_days AS (
    SELECT drg_code, SUM(length_of_stay) AS bed_days
    FROM fact_discharges
    GROUP BY drg_code
),
running AS (
    SELECT
        drg_code,
        bed_days,
        ROW_NUMBER() OVER (ORDER BY bed_days DESC)                                   AS drg_rank,
        100.0 * SUM(bed_days) OVER (ORDER BY bed_days DESC) / SUM(bed_days) OVER () AS cumulative_pct
    FROM drg_days
)
SELECT
    (SELECT COUNT(*) FROM drg_days)                          AS total_drgs,
    MIN(drg_rank) FILTER (WHERE cumulative_pct >= 50)        AS drgs_for_50pct_bed_days,
    MIN(drg_rank) FILTER (WHERE cumulative_pct >= 80)        AS drgs_for_80pct_bed_days
FROM running;


-- Q17. Where do patients go after discharge, overall and for patients 70+?
--
--   Finding: 65.6% of all patients go home without services, but only 39.1%
--   of patients 70+ do. 21.9% of 70+ patients go to a skilled nursing home
--   and 24.4% need home health care.
SELECT
    patient_disposition,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                         AS pct_all_patients,
    ROUND(100.0 * COUNT(*) FILTER (WHERE age_group = '70 or Older')
          / SUM(COUNT(*) FILTER (WHERE age_group = '70 or Older')) OVER (), 1) AS pct_70_plus
FROM fact_discharges
GROUP BY patient_disposition
ORDER BY COUNT(*) DESC
LIMIT 8;


-- Q18. Which conditions (500+ stays) have the highest rate of patients
--      leaving against medical advice?
--
--   Finding: Substance use dominates: a quarter (25.4%) of opioid-related
--   stays end with the patient leaving against advice, then stimulants
--   (19.4%), alcohol (18.0%) and sedatives (17.0%). Alcohol alone produces
--   7,156 such discharges.
SELECT
    d.diagnosis_description,
    COUNT(*)                                                                          AS stays,
    COUNT(*) FILTER (WHERE f.patient_disposition = 'Left Against Medical Advice')     AS left_ama,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.patient_disposition = 'Left Against Medical Advice')
          / COUNT(*), 1)                                                              AS pct_left_ama
FROM fact_discharges f
JOIN dim_diagnosis d USING (diagnosis_code)
GROUP BY d.diagnosis_description
HAVING COUNT(*) >= 500
ORDER BY pct_left_ama DESC
LIMIT 10;


-- Q19. Which hospitals (1,000+ stays) admit the largest share of patients
--      through the emergency department?
--
--   Finding: Several community hospitals admit over 90% of patients through
--   the ED (St. Joseph Hospital, Nassau: 97.4%). They are effectively
--   emergency-only inpatient units.
SELECT
    fa.facility_name,
    fa.hospital_county,
    COUNT(*)                                                         AS stays,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.is_emergency_dept) / COUNT(*), 1) AS pct_via_ed
FROM fact_discharges f
JOIN dim_facility fa USING (facility_id)
GROUP BY fa.facility_id, fa.facility_name, fa.hospital_county
HAVING COUNT(*) >= 1000
ORDER BY pct_via_ed DESC
LIMIT 10;


-- Q20. Which hospitals draw the most patients from outside New York?
--
--   Finding: Out-of-state patients go to Manhattan's specialist centres.
--   They are 34.3% of patients at Hospital for Special Surgery and 30.2% at
--   Memorial Sloan Kettering.
SELECT
    fa.facility_name,
    fa.hospital_county,
    COUNT(*) FILTER (WHERE f.is_out_of_state)                                   AS out_of_state_stays,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.is_out_of_state)
          / COUNT(*) FILTER (WHERE f.is_out_of_state IS NOT NULL), 1)           AS pct_out_of_state
FROM fact_discharges f
JOIN dim_facility fa USING (facility_id)
GROUP BY fa.facility_id, fa.facility_name, fa.hospital_county
HAVING COUNT(*) >= 1000
ORDER BY out_of_state_stays DESC
LIMIT 10;
