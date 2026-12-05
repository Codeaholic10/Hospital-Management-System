# New York Hospital Inpatient Analytics

An end-to-end data analysis project on **real hospital data**: every inpatient stay in New York State in 2024, from the state's SPARCS all-payer database. The project uses PostgreSQL for the data model and analysis.

| | |
|---|---|
| Hospital stays | **2,196,737** |
| Hospitals | **205** across 8 regions |
| Total charges billed | **$199.1 B** |
| Estimated cost of care | **$58.0 B** |
| Average length of stay | **5.8 days** |
| Median charge per stay | **$47,244** |
| Primary payer | Medicare 42.3% · Medicaid 28.9% · Private 14.5% · Blue Cross/Blue Shield 9.3% |

## Business questions

The data supports the questions a hospital system's leadership or a state health department would ask:

- **Pricing and cost:** How much do charges for the same DRG and severity vary between hospitals? Which hospitals mark up costs the most?
- **Efficiency:** Which hospitals keep patients longer than the state average for the same condition and severity?
- **Outcomes:** What is the in-hospital mortality rate by condition, and which hospitals do better or worse than expected given their case mix?
- **Payer mix:** Which hospitals depend most on Medicare and Medicaid, and how does payer relate to cost and length of stay?
- **Patient flow:** How many admissions come through the emergency department, and where do patients go on discharge (home, nursing home, hospice)?
- **Demand:** Which conditions drive the most stays and the most cost, by age group and region?

## Project structure

```
├── scripts/
│   └── download_data.py        # downloads the raw file from Health Data NY (~931 MB)
├── data/raw/                   # raw CSV (git-ignored, recreated by the script)
├── sql/
│   ├── 00_build_database.sql   # runs everything below in order
│   ├── 01_staging.sql          # raw landing table, all TEXT
│   ├── 02_core_schema.sql      # star schema: 1 fact + 6 dimensions
│   ├── 03_transform.sql        # typing, cleaning, load, foreign keys, indexes
│   └── 04_data_quality.sql     # 17 automated data quality checks
├── docs/
│   ├── data_dictionary.md      # every table and column
│   └── data_quality_report.md  # what was found in the data and how it was handled
└── legacy/                     # the original synthetic-data version of this project
```

## Build the database

Requirements: PostgreSQL 15 or later, and Python 3.9 or later with `requests` (`pip install -r requirements.txt`). Run these from the repository root:

```bash
python scripts/download_data.py
createdb -U postgres hospital_analytics
psql -U postgres -d hospital_analytics -f sql/00_build_database.sql
```

The build takes about 3 minutes and ends by printing the data quality report.

## Data model

Raw CSV → `staging.stg_discharges` (TEXT, loaded exactly as published) → typed star schema:

```mermaid
erDiagram
    fact_discharges }o--o| dim_facility  : "facility_id"
    fact_discharges }o--|| dim_diagnosis : "diagnosis_code"
    fact_discharges }o--o| dim_procedure : "procedure_code"
    fact_discharges }o--|| dim_drg       : "drg_code"
    fact_discharges }o--|| dim_mdc       : "mdc_code"
    fact_discharges }o--|| dim_severity  : "severity_code"

    fact_discharges {
        bigint discharge_id PK
        int facility_id FK
        varchar age_group
        char gender
        varchar type_of_admission
        smallint length_of_stay
        varchar patient_disposition
        varchar payer_primary
        numeric total_charges
        numeric total_costs
    }
    dim_facility {
        int facility_id PK
        varchar facility_name
        varchar hospital_county
        varchar health_service_area
    }
    dim_drg {
        smallint drg_code PK
        varchar drg_description
        varchar medical_surgical
    }
```

See [docs/data_dictionary.md](docs/data_dictionary.md) for every column.

## Data quality

All 2,196,737 source rows load, and no rows are dropped. Problems are fixed with types, `NULL`s or flags, so totals always reconcile to the published file. Key findings, all detailed in [docs/data_quality_report.md](docs/data_quality_report.md):

- 5,295 stays (0.24%) have the hospital **redacted for confidentiality**. They're kept in statewide totals and excluded from hospital comparisons.
- **Facility names are not unique**: 3 names belong to 2 facility IDs each, so the model keys hospitals on ID.
- **DRG does not determine MDC** for transplant and other "pre-MDC" groups, so MDC is stored per stay.
- **Length of stay is top-coded** at "120+" (2,404 stays), and 42 stays have implausible charges under $100.

**Limitations:** the published file has no dates finer than the year, no patient IDs (so no readmissions) and no physician data. Charges are list prices, not payments.

## Roadmap

- [x] **1. Data foundation:** real public dataset, reproducible download, staging → star schema, data quality checks
- [ ] 2. SQL analysis: rewrite the business questions against the new model
- [ ] 3. Analytics views: hospital, DRG and payer KPIs (length of stay, mortality, markup, cost per stay)
- [ ] 4. Python notebook: exploration, hospital benchmarking, risk-adjusted outcomes
- [ ] 5. Statistics: price variation tests, length of stay and mortality models
- [ ] 6. Dashboard (Power BI or Tableau)
- [ ] 7. Findings and recommendations write-up

## Source and attribution

Data: **New York State Department of Health**, *Hospital Inpatient Discharges (SPARCS De-Identified): 2024*, Health Data NY, dataset [sf4k-39ay](https://health.data.ny.gov/d/sf4k-39ay). It's a de-identified public use file containing no protected health information. More at [health.ny.gov/statistics/sparcs](https://www.health.ny.gov/statistics/sparcs/).

The first version of this project used a small synthetic dataset. It's kept in [`legacy/`](legacy/).
