# Data Quality Report — SPARCS 2024 Inpatient Discharges

**Source file:** `data/raw/sparcs_inpatient_2024.csv` (931 MB, 2,196,737 rows, 33 columns), downloaded with `scripts/download_data.py` from Health Data NY dataset [`sf4k-39ay`](https://health.data.ny.gov/d/sf4k-39ay).
The row count matches the count reported by the source API.

The checks below are reproducible: `sql/04_data_quality.sql` recomputes every number in this report from the loaded database.

## Summary

| Result | Checks |
|---|---|
| **PASS** (must be zero) | Every source row loaded into `fact_discharges` (2,196,737 → 2,196,737); every row is discharge year 2024; every code maps to exactly one description (enforced by dimension primary keys) |
| **NOTE** (kept, documented) | 15 known quirks of the source, listed below — none required dropping rows |

No rows were deleted. Where a value is unusable it is stored as `NULL` or flagged, so totals always reconcile to the published file.

## Findings and decisions

| # | Finding | Rows | % | Decision |
|---|---|---:|---:|---|
| 3 | Facility **redacted for confidentiality** (name = "Redacted for Confidentiality", no ID, county or region). 62% are pregnancy and childbirth stays, chiefly antepartum care and abortion. | 5,295 | 0.24% | Kept with `facility_id = NULL`. Excluded from hospital comparisons, included in statewide totals. |
| 4 | **Facility names are not unique**: Alice Hyde Medical Center, Wyoming County Community Hospital and BronxCare Hospital Center each appear under 2 facility IDs. | 3 names | – | Hospitals are keyed on `facility_id` (PFI). Always group by ID, not name. |
| 5 | **Exact duplicate rows** across all 33 columns. | 4,094 | 0.19% | Kept. The file has no patient or stay ID, so two identical rows can be two different patients (e.g. healthy newborns at the same hospital). |
| 6 | **Length of stay "120+"**: stays of 120 days or more are top-coded as text. | 2,404 | 0.11% | Stored as `120` with `los_is_capped = TRUE`. Means are slightly understated; medians are unaffected. |
| 7 | **Patient ZIP missing**. | 41,972 | 1.91% | `zip3` and `is_out_of_state` left `NULL`. |
| 8 | **Out-of-state patients** (ZIP = "OOS"). | 65,078 | 2.96% | `is_out_of_state = TRUE`, `zip3 = NULL`. |
| 9 | **Gender "U"** (unknown). | 385 | 0.02% | Kept as `U`; excluded from gender splits. |
| 10 | **Primary payer missing**. | 227 | 0.01% | Kept as `NULL`; reported as "Unknown" in payer mix. |
| 11 | **Secondary payer equals primary** (96% are Medicare or Medicaid). | 271,705 | 12.37% | Kept as published. Payer mix uses `payer_primary` only. |
| 12 | **Severity "Undetermined" (code 0)**: DRG 955 (invalid principal diagnosis) and 956 (ungroupable). MDC and medical/surgical are "Not Applicable" for these. | 456 | 0.02% | Kept with `severity_code = 0`; excluded from severity-adjusted metrics. |
| 13 | **No principal procedure** recorded. | 643,764 | 29.31% | Expected for medical stays (e.g. pneumonia treated with medication). `procedure_code = NULL`. |
| 14 | **Total charges under $100**, including two rows of $0 and values like `.06`. | 42 | 0.00% | Implausible for an inpatient stay. Exclude from charge and cost analysis. |
| 15 | **Estimated cost higher than charges**. | 36,059 | 1.64% | Plausible: costs are estimated from cost-to-charge ratios, not billed. Flag when computing markup (charges ÷ costs). |
| 16 | **Newborn admission with no birth weight** (source value "UNKN" or blank). | 147 | 0.01% | `birth_weight_grams = NULL`. |
| 17 | **Birth weight under 500 g or over 6,000 g** (range in file: 400 g – 9,000 g). | 100 | 0.00% | Kept; treat as outliers in any birth weight analysis. |

## Modelling findings

These came out of profiling and shaped the schema in `sql/02_core_schema.sql`:

- **DRG does not determine MDC.** For "pre-MDC" DRGs (001–011: transplants, tracheostomy, ECMO) and DRGs 950–956, the Major Diagnostic Category varies from stay to stay. MDC is therefore stored on `fact_discharges` with its own `dim_mdc` lookup, not on `dim_drg`.
- **Codes map 1:1 to descriptions** for CCSR diagnosis (478), CCSR procedure (320), APR-DRG (336, including medical/surgical type), MDC (26) and severity (5). The primary keys on the dimension tables enforce this on every load.
- **One facility ID → one name, county, region and operating certificate.** Operating certificate numbers are shared across facilities in the same hospital system (158 certificates for 205 facilities), so they are attributes, not keys.
- **Birth weight is not limited to newborn admissions.** 9,660 stays with a birth weight have another admission type (e.g. sick neonates admitted through the emergency department or transferred).

## What this data cannot answer

- **Dates.** The day and month were removed for de-identification, so there are no monthly or seasonal trends within 2024.
- **Patients.** There is no patient ID, so readmissions and repeat visits can't be tracked.
- **Doctors.** No attending physician is included, so there is no doctor-level analysis.
- **Payments.** `total_charges` is the hospital's list price and `total_costs` is an estimate. Neither is what insurers actually paid.
