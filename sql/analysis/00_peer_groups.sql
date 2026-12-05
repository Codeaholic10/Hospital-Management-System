-- =====================================================================
-- 00_peer_groups.sql — Which hospitals are fair to compare?
--
-- Benchmarking a rehab hospital (almost no deaths) or a palliative-care
-- hospital (most patients die) against general hospitals produces
-- meaningless rankings, so every hospital is put in a peer group based
-- on its own patient mix:
--
--   end-of-life     20%+ of stays end in death or hospice
--   cancer          25%+ of stays have a cancer (CCSR NEO*) diagnosis
--   children's      50%+ of patients are aged 0-17
--   single service  35%+ of stays fall in one body system (MDC),
--                   e.g. orthopedics, psychiatry, rehab, addiction
--   general acute   everything else
--
-- The classification is built with the database, as the materialized view
-- analytics.hospital_peer_group (sql/05_analytics_layer.sql). The questions
-- in this folder that benchmark hospitals compare general acute hospitals only.
-- =====================================================================


-- How many hospitals, and how much volume, fall in each peer group?
--
--   Finding: 163 general acute hospitals (144 with 1,000+ stays) handle
--   92% of stays. 25 specialty hospitals with 1,000+ stays are excluded
--   from hospital benchmarking.
SELECT
    peer_group,
    COUNT(*)                                   AS hospitals,
    COUNT(*) FILTER (WHERE stays >= 1000)      AS hospitals_1000_plus,
    SUM(stays)                                 AS stays,
    ROUND(100.0 * SUM(stays) / SUM(SUM(stays)) OVER (), 1) AS pct_of_stays
FROM analytics.hospital_peer_group
GROUP BY peer_group
ORDER BY stays DESC;


-- Which specialty hospitals (1,000+ stays) are excluded, and why?
SELECT
    pg.peer_group,
    fa.facility_name,
    pg.stays,
    pg.top_mdc_pct,
    pg.pct_pediatric,
    pg.pct_cancer,
    pg.pct_end_of_life
FROM analytics.hospital_peer_group pg
JOIN dim_facility fa USING (facility_id)
WHERE pg.peer_group <> 'General acute' AND pg.stays >= 1000
ORDER BY pg.peer_group, pg.stays DESC;
