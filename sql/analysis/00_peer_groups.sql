-- =====================================================================
-- 00_peer_groups.sql — Which hospitals are fair to compare?
-- Run once before the other analysis files.
--
-- Benchmarking a rehab hospital (almost no deaths) or a palliative-care
-- hospital (most patients die) against general hospitals produces
-- meaningless rankings. This table classifies every hospital from its
-- own patient mix, so the rule is reproducible and needs no outside list:
--
--   end-of-life     20%+ of stays end in death or hospice
--   cancer          25%+ of stays have a cancer (CCSR NEO*) diagnosis
--   children's      50%+ of patients are aged 0-17
--   single service  35%+ of stays fall in one body system (MDC),
--                   e.g. orthopedics, psychiatry, rehab, addiction
--   general acute   everything else
--
-- The cut-offs sit in clear gaps in the data: for example, the four
-- cancer hospitals have 42-50% cancer stays and the next hospital has 11%.
-- Result: 25 specialty hospitals with 1,000+ stays (see docs/sql_findings.md).
-- =====================================================================

DROP TABLE IF EXISTS hospital_peer_group;

CREATE TABLE hospital_peer_group AS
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
        COUNT(*)                                                                    AS stays,
        100.0 * AVG((age_group = '0-17')::INT)                                      AS pct_pediatric,
        100.0 * AVG((diagnosis_code LIKE 'NEO%')::INT)                              AS pct_cancer,
        100.0 * AVG((patient_disposition = 'Expired'
                     OR patient_disposition LIKE 'Hospice%')::INT)                  AS pct_end_of_life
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

ALTER TABLE hospital_peer_group ADD PRIMARY KEY (facility_id);


-- How many hospitals, and how much volume, fall in each peer group?
SELECT
    peer_group,
    COUNT(*)                                   AS hospitals,
    COUNT(*) FILTER (WHERE stays >= 1000)      AS hospitals_1000_plus,
    SUM(stays)                                 AS stays
FROM hospital_peer_group
GROUP BY peer_group
ORDER BY stays DESC;
