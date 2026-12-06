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

## Analytics layer

Built by `sql/05_analytics_layer.sql` in the `analytics` schema and tested by `sql/06_analytics_checks.sql`. Everything except `analytics.discharges` is a materialized view. Run `SELECT analytics.refresh_all();` after reloading the fact table.

**Shared definitions** (used by every object below):

| Term | Definition |
|---|---|
| Death | `patient_disposition = 'Expired'` (in-hospital death) |
| Valid charges | `total_charges >= 100`. All money metrics use only these stays (42 stays excluded) |
| Payer group | `analytics.payer_group()`: Medicare, Medicaid, Private (Private Health Insurance + Blue Cross/Blue Shield), Self-pay, Other, Unknown |
| LOS band | `analytics.los_band()`: 1-3, 4-7, 8-14, 15-30, 31+ days |
| Expected value | Statewide average for stays in the same DRG and severity (LOS, charges, costs) or the same DRG and risk of mortality (deaths) |
| O/E | Observed ÷ expected. 1 = as expected, above 1 = longer stays or more deaths than the case mix predicts. Statewide O/E is exactly 1 by construction |
| Benchmarkable | General acute hospital with 1,000+ stays (144 hospitals). Mortality O/E is stable only when `expected_deaths` is about 50 or more |

### analytics.hospital_kpis — one row per hospital (205)

| Column | Description |
|---|---|
| `facility_id`, `facility_name`, `hospital_county`, `region` | Hospital identity |
| `peer_group` | General acute, or Specialty: single service / children's / cancer / end-of-life |
| `is_benchmarkable` | Fair to rank against other hospitals (see above) |
| `stays`, `bed_days` | Volume |
| `avg_severity`, `pct_major_extreme`, `pct_surgical` | Case mix |
| `avg_los`, `expected_bed_days`, `los_oe`, `excess_bed_days` | Length of stay, raw and risk-adjusted. Negative excess = shorter than expected |
| `deaths`, `mortality_pct`, `expected_deaths`, `mortality_oe` | In-hospital mortality, raw and risk-adjusted |
| `total_charges`, `total_costs`, `markup` | Money. Markup = charges ÷ costs |
| `avg_cost_per_stay`, `cost_per_day` | Cost efficiency |
| `charge_index`, `cost_index` | Charges (or costs) ÷ expected for the hospital's case mix. 1.5 = 50% above the state average for the same patients |
| `pct_emergency_dept`, `pct_left_ama`, `pct_discharged_home`, `pct_out_of_state` | Patient flow |
| `pct_medicare`, `pct_medicaid`, `pct_private`, `pct_self_pay` | Payer mix |

### Other objects

| Object | Grain | Columns |
|---|---|---|
| `analytics.discharges` (view) | one row per stay (2,196,737) | All fact columns with descriptions joined in, plus `region`, `peer_group`, `age_group_order`, `los_band`, `is_death`, `is_left_ama`, `is_discharged_home`, `payer_group`, `has_valid_charges`. Redacted stays show `region = 'Redacted'` |
| `analytics.drg_kpis` | one row per DRG (336) | `stays`, `pct_of_stays`, `bed_days`, `pct_of_bed_days`, `avg_los`, `median_los`, `deaths`, `mortality_pct`, `pct_major_extreme`, `pct_emergency_dept`, `hospitals`, `total_charges`, `total_costs`, `markup`, `median_charge`, `avg_cost` |
| `analytics.payer_kpis` | one row per payer group (6) | `stays`, `pct_of_stays`, `pct_of_costs`, `avg_los`, `los_oe`, `avg_severity`, `mortality_pct`, `pct_left_ama`, `pct_emergency_dept`, `avg_cost` |
| `analytics.region_kpis` | one row per region (8) | `hospitals`, `stays`, `bed_days`, `avg_los`, `los_oe`, `mortality_pct`, `total_charges`, `total_costs`, `markup`, `cost_per_day`, `pct_medicare`, `pct_medicaid`, `pct_private`. Excludes redacted stays |
| `analytics.hospital_drg_prices` | hospital × DRG × severity with 20+ stays | `stays`, `median_charge`, `median_cost`, `state_median_charge`, `price_ratio` (hospital median ÷ state median) |
| `analytics.statewide_kpis` | one row | `stays`, `hospitals`, `bed_days`, `avg_los`, `median_los`, `deaths`, `mortality_pct`, `total_charges`, `total_costs`, `markup`, `median_charge`, `avg_cost_per_stay`, `pct_emergency_dept`, `pct_government_payer` |
| `analytics.hospital_peer_group` | one row per hospital | `stays`, `top_mdc_pct`, `pct_pediatric`, `pct_cancer`, `pct_end_of_life`, `peer_group` |
| `analytics.los_norms` | DRG × severity | `stays`, `mean_los` |
| `analytics.mortality_norms` | DRG × risk of mortality | `stays`, `death_rate` |
| `analytics.charge_norms` | DRG × severity | `stays`, `mean_charges`, `mean_costs` |
| `analytics.pbi_discharge_summary` | hospital × DRG × MDC × severity × payer group × age group (450,445 rows) | Power BI fact table. Counts and sums: `stays`, `bed_days`, `expected_bed_days`, `long_stays`, `long_stay_bed_days`, `deaths`, `deaths_risk_rated`, `expected_deaths`, `left_ama`, `discharged_home`, `hospice`, `ed_stays`, `priced_stays`, `priced_bed_days`, `total_charges`, `total_costs`, `expected_charges`, `expected_costs`. Any ratio is SUM(observed) ÷ SUM(expected) over the filtered rows |

## Glossary

- **SPARCS:** Statewide Planning and Research Cooperative System. New York State's all-payer database of every hospital discharge.
- **CCSR:** Clinical Classifications Software Refined, from AHRQ (the US Agency for Healthcare Research and Quality). It groups tens of thousands of ICD-10 diagnosis and procedure codes into a few hundred clinically meaningful categories.
- **APR-DRG:** All Patient Refined Diagnosis Related Groups. They group stays that use similar hospital resources, and they're the basis for how many payers reimburse hospitals.
- **MDC:** Major Diagnostic Category. The body system a DRG belongs to.
- **Severity of illness / risk of mortality:** APR-DRG subclasses from 1 (minor) to 4 (extreme). Use them to compare like with like across hospitals.
- **Health Service Area:** one of 8 New York regions (New York City, Long Island, Hudson Valley …).
- **Charges vs costs:** charges are the hospital's list prices, while costs are estimates of what the care actually cost the hospital. Charges divided by costs gives the markup.
