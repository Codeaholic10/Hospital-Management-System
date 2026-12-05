-- =====================================================================
-- 02_finance.sql — Where does the money go, and how fair is pricing?
-- Skills: CTEs, window shares, percentiles, LAG, HAVING thresholds
--
-- Charges = hospital list price. Costs = estimated cost of care.
-- Markup = charges / costs. Stays with charges under $100 (42 rows,
-- see docs/data_quality_report.md) are excluded throughout.
-- =====================================================================


-- Q8. Which 10 DRGs drive the most statewide charges?
--
--   Finding: Septicemia alone is 8.3% of all charges ($16.5B). The top 10
--   DRGs (of 336) make up 24% of charges.
WITH drg_totals AS (
    SELECT drg_code, COUNT(*) AS stays, SUM(total_charges) AS charges
    FROM fact_discharges
    WHERE total_charges >= 100
    GROUP BY drg_code
)
SELECT
    g.drg_description,
    t.stays,
    ROUND(t.charges / 1e9, 2)                                          AS charges_billion,
    ROUND(100.0 * t.charges / SUM(t.charges) OVER (), 1)               AS pct_of_charges,
    ROUND(100.0 * SUM(t.charges) OVER (ORDER BY t.charges DESC)
                / SUM(t.charges) OVER (), 1)                           AS cumulative_pct
FROM drg_totals t
JOIN dim_drg g USING (drg_code)
ORDER BY t.charges DESC
LIMIT 10;


-- Q9. What is the markup (charges / costs) statewide and in each region?
--
--   Finding: Statewide, hospitals charge 3.4x their costs. Long Island
--   (4.3x) and Hudson Valley (4.1x) mark up twice as much as Western NY
--   (2.2x). Long Island charges 3x the Southern Tier per day although its
--   costs are only 1.7x higher.
SELECT
    COALESCE(fa.health_service_area, 'STATEWIDE')                AS region,
    ROUND(SUM(f.total_charges) / SUM(f.total_costs), 2)          AS markup,
    ROUND(SUM(f.total_costs) / SUM(f.length_of_stay))            AS cost_per_day,
    ROUND(SUM(f.total_charges) / SUM(f.length_of_stay))          AS charge_per_day
FROM fact_discharges f
JOIN dim_facility fa USING (facility_id)
WHERE f.total_charges >= 100
GROUP BY ROLLUP (fa.health_service_area)
ORDER BY GROUPING(fa.health_service_area), markup DESC;


-- Q10. Which general hospitals (1,000+ stays) mark up costs the most and
--      the least? (specialty hospitals excluded, see analysis/00_peer_groups.sql)
--
--   Finding: Mount Sinai South Nassau charges 7.2x its costs. At the other
--   end, BronxCare (facility 1178) charges 0.6x its estimated costs, i.e.
--   below cost.
WITH hosp AS (
    SELECT
        f.facility_id,
        COUNT(*)                                       AS stays,
        SUM(f.total_charges) / SUM(f.total_costs)      AS markup
    FROM fact_discharges f
    JOIN analytics.hospital_peer_group pg USING (facility_id)
    WHERE pg.peer_group = 'General acute' AND f.total_charges >= 100
    GROUP BY f.facility_id
    HAVING COUNT(*) >= 1000
),
ranked AS (
    SELECT h.*,
           RANK() OVER (ORDER BY markup DESC) AS rank_high,
           RANK() OVER (ORDER BY markup ASC)  AS rank_low
    FROM hosp h
)
SELECT
    CASE WHEN rank_high <= 5 THEN 'Highest' ELSE 'Lowest' END AS grp,
    fa.facility_id,
    fa.facility_name,
    fa.health_service_area,
    r.stays,
    ROUND(r.markup, 2) AS markup
FROM ranked r
JOIN dim_facility fa USING (facility_id)
WHERE rank_high <= 5 OR rank_low <= 5
ORDER BY r.markup DESC;


-- Q11. Same service, different price: for the 10 most common DRGs at
--      moderate severity, how much does the typical charge vary between
--      hospitals? (hospital median charge, hospitals with 50+ such stays)
--
--   Finding: For the same DRG at the same severity, the priciest hospital's
--   typical charge is 7.5x to 18.7x the cheapest. A normal vaginal delivery
--   ranges from $5,710 to $75,783 (typical $23,038).
WITH top_drgs AS (
    SELECT drg_code
    FROM fact_discharges
    WHERE severity_code = 2
    GROUP BY drg_code
    ORDER BY COUNT(*) DESC
    LIMIT 10
),
hospital_price AS (
    SELECT
        f.drg_code,
        f.facility_id,
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.total_charges) AS median_charge
    FROM fact_discharges f
    JOIN top_drgs USING (drg_code)
    WHERE f.severity_code = 2
      AND f.facility_id IS NOT NULL
      AND f.total_charges >= 100
    GROUP BY f.drg_code, f.facility_id
    HAVING COUNT(*) >= 50
)
SELECT
    g.drg_description,
    COUNT(*)                                                                    AS hospitals,
    ROUND(MIN(median_charge))                                                   AS cheapest,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY median_charge)::NUMERIC)  AS typical,
    ROUND(MAX(median_charge))                                                   AS priciest,
    ROUND((MAX(median_charge) / MIN(median_charge))::NUMERIC, 1)                AS max_to_min_ratio
FROM hospital_price
JOIN dim_drg g USING (drg_code)
GROUP BY g.drg_description
ORDER BY max_to_min_ratio DESC;


-- Q12. How much more does a sicker patient cost? Heart failure (DRG 194)
--      by severity, with the step-up from the previous severity level.
--
--   Finding: Each severity step makes a heart failure stay much costlier:
--   +41%, +55%, then +115%. An extreme case costs 4.7x a minor one and stays
--   3.7x as long.
WITH by_severity AS (
    SELECT
        f.severity_code,
        s.severity_description,
        COUNT(*)                     AS stays,
        AVG(f.total_costs)           AS avg_cost,
        AVG(f.length_of_stay)        AS avg_los
    FROM fact_discharges f
    JOIN dim_severity s USING (severity_code)
    WHERE f.drg_code = 194 AND f.total_charges >= 100
    GROUP BY f.severity_code, s.severity_description
)
SELECT
    severity_description,
    stays,
    ROUND(avg_los, 1)                                                         AS avg_los,
    ROUND(avg_cost)                                                           AS avg_cost,
    ROUND(100.0 * (avg_cost / LAG(avg_cost) OVER (ORDER BY severity_code) - 1)) AS pct_more_than_prev_level
FROM by_severity
ORDER BY severity_code;


-- Q13. How far apart are general hospitals on cost per bed-day? Compare
--      the quartiles, then the region each quartile's hospitals sit in.
--
--   Finding: Cost per bed-day at general hospitals ranges from $1,243 to
--   $10,676. 72% of the most expensive quartile are in NYC or Long Island,
--   against 8% of the cheapest quartile.
WITH hosp AS (
    SELECT
        f.facility_id,
        COUNT(*)                                   AS stays,
        SUM(f.total_costs) / SUM(f.length_of_stay) AS cost_per_day
    FROM fact_discharges f
    JOIN analytics.hospital_peer_group pg USING (facility_id)
    WHERE pg.peer_group = 'General acute' AND f.total_charges >= 100
    GROUP BY f.facility_id
    HAVING COUNT(*) >= 1000
),
quartiles AS (
    SELECT h.*, NTILE(4) OVER (ORDER BY h.cost_per_day DESC) AS cost_quartile   -- 1 = most expensive
    FROM hosp h
)
SELECT
    q.cost_quartile,
    COUNT(*)                                                                    AS hospitals,
    ROUND(MIN(q.cost_per_day))                                                  AS min_cost_per_day,
    ROUND(MAX(q.cost_per_day))                                                  AS max_cost_per_day,
    ROUND(100.0 * COUNT(*) FILTER (WHERE fa.health_service_area IN ('New York City', 'Long Island'))
          / COUNT(*))                                                           AS pct_nyc_long_island
FROM quartiles q
JOIN dim_facility fa USING (facility_id)
GROUP BY q.cost_quartile
ORDER BY q.cost_quartile;
