-- =====================================================================
-- 01_staging.sql
-- Raw landing table for the SPARCS 2024 inpatient discharge file.
-- Every column is TEXT so the file loads exactly as published; typing,
-- cleaning and validation happen in 03_transform.sql.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS staging;

DROP TABLE IF EXISTS staging.stg_discharges;

CREATE TABLE staging.stg_discharges (
    health_service_area            TEXT,
    hospital_county                TEXT,
    operating_certificate_number   TEXT,
    permanent_facility_id          TEXT,
    facility_name                  TEXT,
    age_group                      TEXT,
    zip_code                       TEXT,
    gender                         TEXT,
    race                           TEXT,
    ethnicity                      TEXT,
    length_of_stay                 TEXT,
    type_of_admission              TEXT,
    patient_disposition            TEXT,
    discharge_year                 TEXT,
    ccsr_diagnosis_code            TEXT,
    ccsr_diagnosis_description     TEXT,
    ccsr_procedure_code            TEXT,
    ccsr_procedure_description     TEXT,
    apr_drg_code                   TEXT,
    apr_drg_description            TEXT,
    apr_mdc_code                   TEXT,
    apr_mdc_description            TEXT,
    apr_severity_of_illness_code   TEXT,
    apr_severity_of_illness        TEXT,
    apr_risk_of_mortality          TEXT,
    apr_medical_surgical           TEXT,
    payment_typology_1             TEXT,
    payment_typology_2             TEXT,
    payment_typology_3             TEXT,
    birth_weight                   TEXT,
    emergency_department_indicator TEXT,
    total_charges                  TEXT,
    total_costs                    TEXT
);
