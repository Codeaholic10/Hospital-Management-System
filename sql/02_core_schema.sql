-- =====================================================================
-- 02_core_schema.sql
-- Cleaned, typed star schema built from staging.stg_discharges.
--
--   dim_facility ──┐
--   dim_diagnosis ─┤
--   dim_procedure ─┤
--   dim_drg ───────┼──< fact_discharges
--   dim_mdc ───────┤
--   dim_severity ──┘
--
-- Grain of fact_discharges: one row per inpatient discharge (hospital
-- stay) in New York State in 2024.
--
-- Modelling notes (from profiling, see docs/data_quality_report.md):
--  * MDC is stored on the fact, not on dim_drg: "pre-MDC" DRGs such as
--    transplants and tracheostomies (001-011) and DRGs 950-956 are
--    assigned a different MDC per stay.
--  * facility_id is NULL for stays the state redacted for
--    confidentiality (abortion / antepartum care).
--  * Facility names are not unique: 3 names belong to 2 facility ids
--    each, so always group by facility_id.
-- =====================================================================

DROP TABLE IF EXISTS fact_discharges;
DROP TABLE IF EXISTS dim_facility;
DROP TABLE IF EXISTS dim_diagnosis;
DROP TABLE IF EXISTS dim_procedure;
DROP TABLE IF EXISTS dim_drg;
DROP TABLE IF EXISTS dim_mdc;
DROP TABLE IF EXISTS dim_severity;

-- Hospitals (one row per Permanent Facility Id)
CREATE TABLE dim_facility (
    facility_id                  INT PRIMARY KEY,          -- Permanent Facility Id (PFI)
    facility_name                VARCHAR(150) NOT NULL,
    operating_certificate_number VARCHAR(20),              -- shared by facilities in one hospital system
    hospital_county              VARCHAR(50) NOT NULL,
    health_service_area          VARCHAR(50) NOT NULL
);

-- AHRQ CCSR diagnosis categories (principal diagnosis)
CREATE TABLE dim_diagnosis (
    diagnosis_code        VARCHAR(10) PRIMARY KEY,
    diagnosis_description VARCHAR(255) NOT NULL
);

-- AHRQ CCSR procedure categories (principal procedure)
CREATE TABLE dim_procedure (
    procedure_code        VARCHAR(10) PRIMARY KEY,
    procedure_description VARCHAR(255) NOT NULL
);

-- APR-DRG groups (the payment grouping hospitals are reimbursed on)
CREATE TABLE dim_drg (
    drg_code          SMALLINT PRIMARY KEY,
    drg_description   VARCHAR(255) NOT NULL,
    medical_surgical  VARCHAR(20)  NOT NULL     -- Medical / Surgical / Not Applicable
);

-- APR Major Diagnostic Categories (body system)
CREATE TABLE dim_mdc (
    mdc_code         SMALLINT PRIMARY KEY,
    mdc_description  VARCHAR(255) NOT NULL
);

-- APR severity of illness (0 = Undetermined, 1 = Minor ... 4 = Extreme)
CREATE TABLE dim_severity (
    severity_code        SMALLINT PRIMARY KEY,
    severity_description VARCHAR(20) NOT NULL
);

-- Foreign keys to the dimensions are added after the bulk load in
-- 03_transform.sql: validating 2.2M rows once is far faster than per row.
CREATE TABLE fact_discharges (
    discharge_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    facility_id          INT,                   -- NULL = redacted for confidentiality
    discharge_year       SMALLINT NOT NULL,

    -- patient (de-identified)
    age_group            VARCHAR(12) NOT NULL,  -- 0-17, 18-29, 30-49, 50-69, 70 or Older
    zip3                 CHAR(3),               -- first 3 digits of ZIP; NULL if unknown / out of state
    is_out_of_state      BOOLEAN,               -- NULL when ZIP is unknown
    gender               CHAR(1) NOT NULL,      -- F / M / U (unknown)
    race                 VARCHAR(40) NOT NULL,
    ethnicity            VARCHAR(40) NOT NULL,

    -- stay
    type_of_admission    VARCHAR(20) NOT NULL,
    is_emergency_dept    BOOLEAN NOT NULL,      -- stay included emergency department services
    length_of_stay       SMALLINT NOT NULL,     -- days; 120 means 120 or more
    los_is_capped        BOOLEAN NOT NULL,      -- source reports 120+ days as '120+'
    patient_disposition  VARCHAR(50) NOT NULL,

    -- clinical
    diagnosis_code       VARCHAR(10) NOT NULL,
    procedure_code       VARCHAR(10),  -- NULL = no procedure
    drg_code             SMALLINT    NOT NULL,
    mdc_code             SMALLINT    NOT NULL,
    severity_code        SMALLINT    NOT NULL,
    risk_of_mortality    VARCHAR(20) NOT NULL,
    birth_weight_grams   SMALLINT,              -- neonates only; NULL if not a neonate or unknown

    -- payer
    payer_primary        VARCHAR(40),
    payer_secondary      VARCHAR(40),
    payer_tertiary       VARCHAR(40),

    -- money
    total_charges        NUMERIC(12, 2) NOT NULL,  -- what the hospital billed (list price)
    total_costs          NUMERIC(12, 2) NOT NULL,  -- estimated cost to the hospital of delivering care

    CONSTRAINT chk_los_positive     CHECK (length_of_stay BETWEEN 1 AND 120),
    CONSTRAINT chk_money_nonneg     CHECK (total_charges >= 0 AND total_costs >= 0),
    CONSTRAINT chk_gender           CHECK (gender IN ('F', 'M', 'U'))
);
