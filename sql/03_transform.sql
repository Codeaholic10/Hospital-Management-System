-- =====================================================================
-- 03_transform.sql
-- Populate the star schema from staging.stg_discharges.
-- Each dimension insert relies on its PRIMARY KEY to prove that a code
-- maps to exactly one description: if the source ever breaks that rule
-- the insert fails instead of silently duplicating rows.
-- =====================================================================

-- ---------- dimensions ----------

INSERT INTO dim_facility (facility_id, facility_name, operating_certificate_number,
                          hospital_county, health_service_area)
SELECT DISTINCT
    permanent_facility_id::INT,
    facility_name,
    operating_certificate_number,
    hospital_county,
    health_service_area
FROM staging.stg_discharges
WHERE permanent_facility_id IS NOT NULL;

INSERT INTO dim_diagnosis (diagnosis_code, diagnosis_description)
SELECT DISTINCT ccsr_diagnosis_code, ccsr_diagnosis_description
FROM staging.stg_discharges;

INSERT INTO dim_procedure (procedure_code, procedure_description)
SELECT DISTINCT ccsr_procedure_code, ccsr_procedure_description
FROM staging.stg_discharges
WHERE ccsr_procedure_code IS NOT NULL;

INSERT INTO dim_drg (drg_code, drg_description, medical_surgical)
SELECT DISTINCT apr_drg_code::SMALLINT, apr_drg_description, apr_medical_surgical
FROM staging.stg_discharges;

INSERT INTO dim_mdc (mdc_code, mdc_description)
SELECT DISTINCT apr_mdc_code::SMALLINT, apr_mdc_description
FROM staging.stg_discharges;

INSERT INTO dim_severity (severity_code, severity_description)
SELECT DISTINCT apr_severity_of_illness_code::SMALLINT, apr_severity_of_illness
FROM staging.stg_discharges;

-- ---------- fact ----------

INSERT INTO fact_discharges (
    facility_id, discharge_year,
    age_group, zip3, is_out_of_state, gender, race, ethnicity,
    type_of_admission, is_emergency_dept, length_of_stay, los_is_capped, patient_disposition,
    diagnosis_code, procedure_code, drg_code, mdc_code, severity_code, risk_of_mortality,
    birth_weight_grams,
    payer_primary, payer_secondary, payer_tertiary,
    total_charges, total_costs
)
SELECT
    permanent_facility_id::INT,
    discharge_year::SMALLINT,

    age_group,
    CASE WHEN zip_code ~ '^[0-9]{3}$' THEN zip_code END,
    CASE WHEN zip_code = 'OOS' THEN TRUE
         WHEN zip_code ~ '^[0-9]{3}$' THEN FALSE
    END,
    gender,
    race,
    ethnicity,

    type_of_admission,
    emergency_department_indicator = 'Y',
    CASE WHEN length_of_stay = '120+' THEN 120 ELSE length_of_stay::SMALLINT END,
    length_of_stay = '120+',
    patient_disposition,

    ccsr_diagnosis_code,
    ccsr_procedure_code,
    apr_drg_code::SMALLINT,
    apr_mdc_code::SMALLINT,
    apr_severity_of_illness_code::SMALLINT,
    apr_risk_of_mortality,
    CASE WHEN birth_weight ~ '^[0-9]+$' THEN birth_weight::SMALLINT END,   -- 'UNKN' -> NULL

    payment_typology_1,
    payment_typology_2,
    payment_typology_3,

    total_charges::NUMERIC(12, 2),
    total_costs::NUMERIC(12, 2)
FROM staging.stg_discharges;

-- ---------- foreign keys (validated once, after the bulk load) ----------

ALTER TABLE fact_discharges
    ADD CONSTRAINT fk_fact_facility  FOREIGN KEY (facility_id)    REFERENCES dim_facility  (facility_id),
    ADD CONSTRAINT fk_fact_diagnosis FOREIGN KEY (diagnosis_code) REFERENCES dim_diagnosis (diagnosis_code),
    ADD CONSTRAINT fk_fact_procedure FOREIGN KEY (procedure_code) REFERENCES dim_procedure (procedure_code),
    ADD CONSTRAINT fk_fact_drg       FOREIGN KEY (drg_code)       REFERENCES dim_drg       (drg_code),
    ADD CONSTRAINT fk_fact_mdc       FOREIGN KEY (mdc_code)       REFERENCES dim_mdc       (mdc_code),
    ADD CONSTRAINT fk_fact_severity  FOREIGN KEY (severity_code)  REFERENCES dim_severity  (severity_code);

-- ---------- indexes for analysis ----------

CREATE INDEX idx_fact_facility  ON fact_discharges (facility_id);
CREATE INDEX idx_fact_drg       ON fact_discharges (drg_code);
CREATE INDEX idx_fact_diagnosis ON fact_discharges (diagnosis_code);
CREATE INDEX idx_fact_mdc       ON fact_discharges (mdc_code);
CREATE INDEX idx_fact_payer     ON fact_discharges (payer_primary);

ANALYZE dim_facility;
ANALYZE dim_diagnosis;
ANALYZE dim_procedure;
ANALYZE dim_drg;
ANALYZE dim_mdc;
ANALYZE dim_severity;
ANALYZE fact_discharges;
