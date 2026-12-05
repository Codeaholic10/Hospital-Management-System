-- =====================================================================
-- 05_payer_mix.sql — Who pays, and does it change the care patients get?
-- Skills: pivoting with FILTER, COALESCE, comparing like-for-like groups
-- =====================================================================


-- Q26. What is the statewide payer mix (primary payer)?
--
--   Finding: Medicare and Medicaid pay for 71% of stays. Medicare patients
--   are 42.3% of stays but 48.5% of costs; only 1.6% are uninsured (self-
--   pay).
SELECT
    COALESCE(payer_primary, 'Unknown')                         AS payer,
    COUNT(*)                                                   AS stays,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)         AS pct_stays,
    ROUND(100.0 * SUM(total_costs) / SUM(SUM(total_costs)) OVER (), 1) AS pct_costs
FROM fact_discharges
GROUP BY 1
ORDER BY stays DESC;


-- Q27. How does the payer mix differ by region? (pivot)
--
--   Finding: Medicaid covers 35.6% of stays in NYC but only 16.4% in the
--   Capital/Adirondacks region, where Medicare dominates.
SELECT
    fa.health_service_area                                                                     AS region,
    COUNT(*)                                                                                   AS stays,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.payer_primary = 'Medicare') / COUNT(*), 1)          AS medicare_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.payer_primary = 'Medicaid') / COUNT(*), 1)          AS medicaid_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.payer_primary IN ('Private Health Insurance',
                                                             'Blue Cross/Blue Shield')) / COUNT(*), 1) AS private_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.payer_primary = 'Self-Pay') / COUNT(*), 1)          AS self_pay_pct
FROM fact_discharges f
JOIN dim_facility fa USING (facility_id)
GROUP BY fa.health_service_area
ORDER BY medicaid_pct DESC;


-- Q28. Which hospitals (1,000+ stays) depend most on Medicaid?
--
--   Finding: The most Medicaid-dependent hospitals are addiction,
--   psychiatric and NYC public hospitals. 6 of the top 10 are NYC Health +
--   Hospitals facilities, at 59-68% Medicaid.
SELECT
    fa.facility_name,
    fa.hospital_county,
    COUNT(*)                                                                          AS stays,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.payer_primary = 'Medicaid') / COUNT(*), 1) AS medicaid_pct
FROM fact_discharges f
JOIN dim_facility fa USING (facility_id)
GROUP BY fa.facility_id, fa.facility_name, fa.hospital_county
HAVING COUNT(*) >= 1000
ORDER BY medicaid_pct DESC
LIMIT 10;


-- Q29. Like-for-like: for adults with septicemia at moderate severity,
--      do stays differ by payer? (payers with 1,000+ such stays)
--
--   Finding: Same condition, severity and age band: Medicaid patients leave
--   against advice 3x as often as privately insured ones (9.3% vs 2.9%) and
--   stay 0.7 days longer.
SELECT
    payer_primary,
    COUNT(*)                                                         AS stays,
    ROUND(AVG(length_of_stay), 2)                                    AS avg_los,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_costs)::NUMERIC) AS median_cost,
    ROUND(100.0 * COUNT(*) FILTER (WHERE patient_disposition = 'Left Against Medical Advice')
          / COUNT(*), 1)                                             AS pct_left_ama
FROM fact_discharges
WHERE drg_code = 720               -- septicemia & disseminated infections
  AND severity_code = 2
  AND age_group IN ('30-49', '50-69')
  AND total_charges >= 100
GROUP BY payer_primary
HAVING COUNT(*) >= 1000
ORDER BY avg_los DESC;


-- Q30. What brings uninsured (self-pay) patients into hospital, compared
--      with everyone else? Top diagnoses over-represented among self-pay.
--
--   Finding: Uninsured patients are over-represented in drug poisoning
--   (2.5x), appendicitis (2.3x), newborns (2.3x, possibly awaiting coverage)
--   and alcohol disorders (2.1x). These are emergencies people cannot plan
--   or insure around.
WITH dx AS (
    SELECT
        diagnosis_code,
        COUNT(*) FILTER (WHERE payer_primary = 'Self-Pay')  AS self_pay,
        COUNT(*)                                            AS total
    FROM fact_discharges
    GROUP BY diagnosis_code
),
shares AS (
    SELECT
        diagnosis_code,
        self_pay,
        100.0 * self_pay / SUM(self_pay) OVER () AS pct_of_self_pay,
        100.0 * total    / SUM(total)    OVER () AS pct_of_all
    FROM dx
)
SELECT
    d.diagnosis_description,
    s.self_pay                                           AS self_pay_stays,
    ROUND(s.pct_of_self_pay, 2)                          AS pct_of_self_pay,
    ROUND(s.pct_of_all, 2)                               AS pct_of_all_stays,
    ROUND(s.pct_of_self_pay / s.pct_of_all, 1)           AS over_representation
FROM shares s
JOIN dim_diagnosis d USING (diagnosis_code)
WHERE s.self_pay >= 300
ORDER BY over_representation DESC
LIMIT 10;
