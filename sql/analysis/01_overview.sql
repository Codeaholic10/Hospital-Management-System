-- =====================================================================
-- 01_overview.sql — What does inpatient care in New York look like?
-- Skills: aggregation, FILTER, joins, window shares, ROLLUP
-- =====================================================================


-- Q1. What are the headline numbers for 2024?
--
--   Finding: 2,196,737 stays at 205 hospitals, 12.8M bed-days, average stay
--   5.8 days. Hospitals billed $199.1B against an estimated $58.0B cost of
--   care. Median stay: $47,244 charged, $14,110 cost.
SELECT
    COUNT(*)                                                      AS stays,
    COUNT(DISTINCT facility_id)                                   AS hospitals,
    SUM(length_of_stay)                                           AS bed_days,
    ROUND(AVG(length_of_stay), 2)                                 AS avg_los_days,
    ROUND(SUM(total_charges) / 1e9, 1)                            AS charges_billion,
    ROUND(SUM(total_costs)   / 1e9, 1)                            AS costs_billion,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_charges)::NUMERIC) AS median_charge,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_costs)::NUMERIC)   AS median_cost
FROM fact_discharges;


-- Q2. Who is being admitted? Stays, bed-days and cost share by age group.
--
--   Finding: Patients 50+ are 58.7% of stays but 68.6% of costs; 70+ alone
--   is 32.2% of stays and 36.0% of costs. Children are 13.7% of stays but
--   only 8.4% of costs.
SELECT
    age_group,
    COUNT(*)                                                              AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                    AS pct_stays,
    ROUND(100.0 * SUM(length_of_stay) / SUM(SUM(length_of_stay)) OVER (), 1) AS pct_bed_days,
    ROUND(100.0 * SUM(total_costs) / SUM(SUM(total_costs)) OVER (), 1)    AS pct_costs,
    ROUND(AVG(length_of_stay), 1)                                         AS avg_los
FROM fact_discharges
GROUP BY age_group
ORDER BY CASE age_group WHEN '0-17' THEN 1 WHEN '18-29' THEN 2 WHEN '30-49' THEN 3
                        WHEN '50-69' THEN 4 ELSE 5 END;


-- Q3. How do patients arrive? Admission type, and how many stays involved the ED.
--
--   Finding: Two in three admissions (66.5%) are emergencies, and 91% of
--   those came through the ED. Planned (elective) admissions are only 16.2%.
SELECT
    type_of_admission,
    COUNT(*)                                                    AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)          AS pct_stays,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_emergency_dept) / COUNT(*), 1) AS pct_with_ed
FROM fact_discharges
GROUP BY type_of_admission
ORDER BY stays DESC;


-- Q4. What are the 10 most common reasons for a hospital stay?
--
--   Finding: Births lead (9.1% of stays). Septicemia is the #1 illness at
--   7.5% of all stays, with a 9-day average stay. Schizophrenia patients
--   average 18.5 days.
SELECT
    d.diagnosis_description,
    COUNT(*)                                             AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)   AS pct_stays,
    ROUND(AVG(f.length_of_stay), 1)                      AS avg_los
FROM fact_discharges f
JOIN dim_diagnosis d USING (diagnosis_code)
GROUP BY d.diagnosis_description
ORDER BY stays DESC
LIMIT 10;


-- Q5. Which conditions (excluding births) use the most hospital resources?
--     Top 10 diagnoses by total bed-days.
--
--   Finding: Septicemia uses 1.47M bed-days, more than twice the next
--   condition, and $6.7B of cost. Mental health and substance use take 4 of
--   the top 10 bed-day slots (schizophrenia, alcohol, depression, bipolar).
SELECT
    d.diagnosis_description,
    COUNT(*)                         AS stays,
    SUM(f.length_of_stay)            AS bed_days,
    ROUND(AVG(f.length_of_stay), 1)  AS avg_los,
    ROUND(SUM(f.total_costs) / 1e6)  AS costs_million
FROM fact_discharges f
JOIN dim_diagnosis d USING (diagnosis_code)
WHERE f.mdc_code NOT IN (14, 15)          -- pregnancy/childbirth, newborns
GROUP BY d.diagnosis_description
ORDER BY bed_days DESC
LIMIT 10;


-- Q6. How is volume split across the 8 regions, with a statewide total row?
--
--   Finding: New York City has 45% of stays but 55% of charges ($109.0B of
--   $198.8B). The Southern Tier is served by just 4 hospitals.
SELECT
    COALESCE(fa.health_service_area, 'ALL REGIONS')   AS region,
    COUNT(DISTINCT fa.facility_id)                    AS hospitals,
    COUNT(*)                                          AS stays,
    ROUND(AVG(f.length_of_stay), 2)                   AS avg_los,
    ROUND(SUM(f.total_charges) / 1e9, 1)              AS charges_billion
FROM fact_discharges f
JOIN dim_facility fa USING (facility_id)              -- excludes redacted stays
GROUP BY ROLLUP (fa.health_service_area)
ORDER BY GROUPING(fa.health_service_area), stays DESC;


-- Q7. Medical vs surgical stays: how different are they?
--
--   Finding: A surgical stay's median charge ($86,011) is 2.2x a medical
--   stay's ($38,233), with a slightly longer average stay (6.3 vs 5.7 days).
SELECT
    g.medical_surgical,
    COUNT(*)                                                      AS stays,
    ROUND(AVG(f.length_of_stay), 1)                               AS avg_los,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.total_charges)::NUMERIC) AS median_charge,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.total_costs)::NUMERIC)   AS median_cost
FROM fact_discharges f
JOIN dim_drg g USING (drg_code)
GROUP BY g.medical_surgical
ORDER BY stays DESC;
