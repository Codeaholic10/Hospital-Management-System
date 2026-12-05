# Data Dictionary

Database built by `sql/00_build_database.sql`. Source column names (from the SPARCS file) are shown where they differ.

## fact_discharges — one row per hospital stay (2,196,737 rows)

| Column | Type | Description | Source column / transformation |
|---|---|---|---|
| `discharge_id` | BIGINT | Surrogate key (the source has none) | generated |
| `facility_id` | INT | Hospital (FK → `dim_facility`). `NULL` = redacted for confidentiality | `permanent_facility_id` cast to INT |
| `discharge_year` | SMALLINT | Year of discharge (all 2024) | `discharge_year` |
| `age_group` | VARCHAR | 0-17, 18-29, 30-49, 50-69, 70 or Older | `age_group` |
| `zip3` | CHAR(3) | First 3 digits of patient ZIP; `NULL` if unknown or out of state | `zip_code` when it is 3 digits |
| `is_out_of_state` | BOOLEAN | Patient lives outside New York; `NULL` if ZIP unknown | `zip_code = 'OOS'` |
| `gender` | CHAR(1) | F, M, U (unknown) | `gender` |
| `race` | VARCHAR | White, Black/African American, Multi-racial, Other Race | `race` |
| `ethnicity` | VARCHAR | Not Span/Hispanic, Spanish/Hispanic, Multi-ethnic, Unknown | `ethnicity` |
| `type_of_admission` | VARCHAR | Emergency, Elective, Newborn, Urgent, Trauma, Not Available | `type_of_admission` |
| `is_emergency_dept` | BOOLEAN | Stay included emergency department services | `emergency_department_indicator = 'Y'` |
| `length_of_stay` | SMALLINT | Days in hospital, 1–120 (120 means 120 or more) | `length_of_stay`, `'120+'` → 120 |
| `los_is_capped` | BOOLEAN | Length of stay was reported as 120+ | `length_of_stay = '120+'` |
| `patient_disposition` | VARCHAR | Where the patient went on discharge (home, nursing home, hospice, expired …) | `patient_disposition` |
| `diagnosis_code` | VARCHAR | Principal diagnosis category (FK → `dim_diagnosis`) | `ccsr_diagnosis_code` |
| `procedure_code` | VARCHAR | Principal procedure category (FK → `dim_procedure`); `NULL` = none | `ccsr_procedure_code` |
| `drg_code` | SMALLINT | APR-DRG payment group (FK → `dim_drg`) | `apr_drg_code` |
| `mdc_code` | SMALLINT | Major Diagnostic Category / body system (FK → `dim_mdc`) | `apr_mdc_code` |
| `severity_code` | SMALLINT | Severity of illness 0–4 (FK → `dim_severity`) | `apr_severity_of_illness_code` |
| `risk_of_mortality` | VARCHAR | Minor, Moderate, Major, Extreme, Undetermined | `apr_risk_of_mortality` |
| `birth_weight_grams` | SMALLINT | Neonate birth weight, rounded to 100 g; `NULL` otherwise | `birth_weight`, `'UNKN'` → NULL |
| `payer_primary` | VARCHAR | Main source of payment (Medicare, Medicaid, Private Health Insurance, Blue Cross/Blue Shield, Self-Pay …) | `payment_typology_1` |
| `payer_secondary` | VARCHAR | Second source of payment | `payment_typology_2` |
| `payer_tertiary` | VARCHAR | Third source of payment | `payment_typology_3` |
| `total_charges` | NUMERIC(12,2) | Amount the hospital billed (list price, not what was paid) | `total_charges` |
| `total_costs` | NUMERIC(12,2) | Estimated cost to the hospital of providing the care | `total_costs` |

## Dimensions

| Table | Rows | Key | Other columns |
|---|---:|---|---|
| `dim_facility` | 205 | `facility_id` (Permanent Facility Id) | `facility_name`, `operating_certificate_number`, `hospital_county`, `health_service_area` |
| `dim_diagnosis` | 478 | `diagnosis_code` (AHRQ CCSR, e.g. `INF002`) | `diagnosis_description` (e.g. SEPTICEMIA) |
| `dim_procedure` | 320 | `procedure_code` (AHRQ CCSR, e.g. `PGN003`) | `procedure_description` (e.g. CESAREAN SECTION) |
| `dim_drg` | 336 | `drg_code` (APR-DRG, e.g. 194) | `drg_description` (e.g. HEART FAILURE), `medical_surgical` |
| `dim_mdc` | 26 | `mdc_code` (e.g. 5) | `mdc_description` (e.g. DISEASES AND DISORDERS OF THE CIRCULATORY SYSTEM) |
| `dim_severity` | 5 | `severity_code` (0–4) | `severity_description` (Undetermined, Minor, Moderate, Major, Extreme) |

## Glossary

- **SPARCS:** Statewide Planning and Research Cooperative System. New York State's all-payer database of every hospital discharge.
- **CCSR:** Clinical Classifications Software Refined, from AHRQ (the US Agency for Healthcare Research and Quality). It groups tens of thousands of ICD-10 diagnosis and procedure codes into a few hundred clinically meaningful categories.
- **APR-DRG:** All Patient Refined Diagnosis Related Groups. They group stays that use similar hospital resources, and they're the basis for how many payers reimburse hospitals.
- **MDC:** Major Diagnostic Category. The body system a DRG belongs to.
- **Severity of illness / risk of mortality:** APR-DRG subclasses from 1 (minor) to 4 (extreme). Use them to compare like with like across hospitals.
- **Health Service Area:** one of 8 New York regions (New York City, Long Island, Hudson Valley …).
- **Charges vs costs:** charges are the hospital's list prices, while costs are estimates of what the care actually cost the hospital. Charges divided by costs gives the markup.
