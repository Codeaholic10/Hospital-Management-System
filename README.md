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

> **Read the report:** [Findings and recommendations](docs/findings_and_recommendations.md), covering what the data shows and what a hospital system or the state should do about it, with sized impacts and a prioritized action plan.

## Key findings

From 35 SQL business questions ([full write-up](docs/sql_findings.md)):

- **Prices are mostly unrelated to cost.** For the same DRG at the same severity, the priciest hospital charges 7.5x–18.7x the cheapest. A normal delivery ranges from $5,710 to $75,783.
- **Sepsis is the single biggest problem:** the #1 illness by stays, 1.47M bed-days, $16.5B in charges and one in three in-hospital deaths.
- **A few long stays fill the beds.** The 7.7% of stays lasting 15+ days use 37% of all bed-days.
- **Real outliers are few.** Comparable general hospitals range from 0.32x to 1.73x their expected deaths, but after allowing for normal between-hospital variation only **5 of 144** are statistically confirmed mortality outliers ([statistical findings](docs/statistical_findings.md)).
- **Price is mostly pricing, not cost.** Which hospital you go to explains 36–77% of the variation in charges for the same stay, and costs explain only 41% of hospital charge levels.
- **Payer shows up in outcomes.** After adjusting for case mix, uninsured patients have 46% higher odds of dying in hospital (95% CI 29–65%) and 3.6x the odds of leaving against medical advice.

## Visual highlights

From the [analysis](notebooks/01_hospital_performance.ipynb) and [statistics](notebooks/02_statistical_analysis.ipynb) notebooks (all 15 charts are in [`reports/figures/`](reports/figures/)):

![For the same stay, the priciest hospital charges 10x to 19x the cheapest](reports/figures/05_price_variation.png)

![Overdispersion-adjusted funnel plot of risk-adjusted hospital mortality](reports/figures/12_mortality_funnel_adjusted.png)

![Adjusted effect of payer on length of stay, leaving against advice and death](reports/figures/15_payer_adjusted_effects.png)

![Hospitals with shorter stays also tend to have fewer deaths](reports/figures/09_efficiency_vs_mortality.png)

![Stays of 15+ days are 8% of admissions but 37% of bed-days](reports/figures/03_long_stays_bed_days.png)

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
│   ├── download_data.py        # downloads the raw file from Health Data NY (~931 MB)
│   ├── export_powerbi_data.py  # exports the Power BI data model to dashboard/data/
│   └── build_powerbi_project.py # generates the Power BI project from the extracts and measures
├── data/raw/                   # raw CSV (git-ignored, recreated by the script)
├── sql/
│   ├── 00_build_database.sql   # runs everything below in order
│   ├── 01_staging.sql          # raw landing table, all TEXT
│   ├── 02_core_schema.sql      # star schema: 1 fact + 6 dimensions
│   ├── 03_transform.sql        # typing, cleaning, load, foreign keys, indexes
│   ├── 04_data_quality.sql     # 17 automated data quality checks
│   ├── 05_analytics_layer.sql  # analytics schema: peer groups, norms, KPI views
│   ├── 06_analytics_checks.sql # 19 reconciliation tests for the KPI views
│   └── analysis/               # 35 business questions, each with its finding
│       ├── 00_peer_groups.sql  # which hospitals are fair to compare, and why
│       ├── 01_overview.sql     # Q1-7   volume, patients, conditions, regions
│       ├── 02_finance.sql      # Q8-13  charges, costs, markup, price variation
│       ├── 03_operations.sql   # Q14-20 length of stay, discharge, ED, patient flow
│       ├── 04_outcomes.sql     # Q21-25 mortality, risk-adjusted performance
│       ├── 05_payer_mix.sql    # Q26-30 who pays, and whether it matters
│       └── 06_hospital_benchmarking.sql  # Q31-35 rankings, concentration, scorecard
├── notebooks/
│   ├── 01_hospital_performance.ipynb  # charts, hospital benchmarking, funnel plots
│   ├── 02_statistical_analysis.ipynb  # outlier tests, price variance, payer models
│   └── hospital_viz.py         # shared database access and chart style
├── dashboard/
│   ├── NY_Hospital_Analytics.pbix      # the Power BI report (data included)
│   ├── NY_Hospital_Analytics.pbip      # same report as a text-based project (+ .Report/, .SemanticModel/)
│   ├── POWERBI_GUIDE.md        # data model, measures, page specs, check values
│   ├── measures.dax            # 50 DAX measures
│   ├── power_query.m           # Power Query code to load each table
│   ├── hospital_theme.json     # report theme (validated palette)
│   ├── screenshots/            # one image per report page
│   └── data/                   # Parquet fact table + CSV dimensions
├── reports/figures/            # the notebooks' 15 charts as PNG
├── docs/
│   ├── data_dictionary.md      # every table and column
│   ├── data_quality_report.md  # what was found in the data and how it was handled
│   ├── findings_and_recommendations.md  # final report: findings, sized recommendations, action plan
│   ├── sql_findings.md         # top 10 findings and method notes
│   └── statistical_findings.md # which differences are real, with effect sizes
└── legacy/                     # the original synthetic-data version of this project
```

## Build the database

Requirements: PostgreSQL 15 or later, and Python 3.10 or later (`pip install -r requirements.txt`). Run these from the repository root:

```bash
python scripts/download_data.py
createdb -U postgres hospital_analytics
psql -U postgres -d hospital_analytics -f sql/00_build_database.sql
```

The build takes about 3 minutes. It prints the data quality report and the analytics reconciliation tests, all of which should PASS. Then run any analysis file:

```bash
psql -U postgres -d hospital_analytics -f sql/analysis/01_overview.sql   # 00 through 06
```

After reloading the data, recalculate the KPI views with `SELECT analytics.refresh_all();`.

To re-run the notebooks, set your database password in `PGPASSWORD` (and `PGHOST`, `PGPORT`, `PGUSER` or `PGDATABASE` if they differ from the defaults), then open them in Jupyter or run:

```bash
cd notebooks
jupyter nbconvert --to notebook --execute --inplace 01_hospital_performance.ipynb
jupyter nbconvert --to notebook --execute --inplace 02_statistical_analysis.ipynb
```

## Power BI dashboard

A 5-page Power BI report, [`dashboard/NY_Hospital_Analytics.pbix`](dashboard/), with these pages:
- executive overview
- prices and markup
- length of stay and patient flow
- hospital performance
- hospital detail

The fact table carries observed **and** expected values, so risk-adjusted measures (mortality O/E, LOS O/E, charge index) stay correct under any slicer. The report is also stored as a text-based Power BI project (`.pbip`: TMDL model and PBIR pages) **generated by code**, so every measure and visual can be reviewed in git and rebuilt:

```bash
python scripts/export_powerbi_data.py     # data extracts from the analytics schema
python scripts/build_powerbi_project.py   # Power BI project: model, 50 measures, 5 pages
```

![Power BI executive overview](dashboard/screenshots/01_executive_overview.png)

![Power BI hospital performance](dashboard/screenshots/04_hospital_performance.png)

The other pages are in [`dashboard/screenshots/`](dashboard/screenshots/), and the data model and measures are documented in the [dashboard guide](dashboard/POWERBI_GUIDE.md).

## Data model

The data moves through three layers:

| Layer | Schema | Contents |
|---|---|---|
| Raw | `staging` | `stg_discharges`: the CSV exactly as published, all TEXT |
| Core | `public` | Typed star schema: `fact_discharges` + 6 dimensions (below) |
| Analytics | `analytics` | Business definitions and KPIs for dashboards, notebooks and BI tools |

**Analytics layer**: each KPI is defined once, so every tool reports the same numbers:

| Object | Grain | Use it for |
|---|---|---|
| `analytics.discharges` | one row per stay | flat, labelled table for Power BI / Tableau / pandas |
| `analytics.hospital_kpis` | one row per hospital | volume, case mix, risk-adjusted LOS and mortality (O/E), markup, case-mix-adjusted charge index, payer mix |
| `analytics.drg_kpis` | one row per DRG | volume, bed-days, LOS, mortality, charges, markup |
| `analytics.payer_kpis` | one row per payer group | share of stays and costs, risk-adjusted LOS, mortality, AMA rate |
| `analytics.region_kpis` | one row per region | volume, LOS O/E, markup, cost per day, payer mix |
| `analytics.hospital_drg_prices` | hospital × DRG × severity | typical charge vs the state median (price ratio) |
| `analytics.statewide_kpis` | one row | headline numbers |
| `analytics.hospital_peer_group` | one row per hospital | general acute vs specialty classification |
| `analytics.pbi_discharge_summary` | hospital × DRG × MDC × severity × payer × age | Power BI fact table with observed and expected values, so O/E ratios work at any filter |
| `analytics.los_norms`, `mortality_norms`, `charge_norms` | DRG × severity / risk | statewide expected values used for risk adjustment |

**Core star schema:**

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
- [x] **2. SQL analysis:** 35 business questions across 6 themes, with risk-adjusted benchmarking and hospital peer groups
- [x] **3. Analytics layer:** `analytics` schema with KPI views by hospital, DRG, payer and region, risk-adjustment norms and 19 reconciliation tests
- [x] **4. Python notebook:** 11 charts covering demand, price variation, risk-adjusted mortality funnel plot, efficiency vs outcomes, payer equity and sepsis
- [x] **5. Statistics:** overdispersion-adjusted outlier detection, price variance decomposition and regression, payer-adjusted GLMs for length of stay, leaving against advice and death
- [x] **6. Power BI dashboard:** 5-page report (`.pbix`) generated as a Power BI project from code, with 50 DAX measures and a risk-adjusted data model; verified against the SQL check values
- [x] **7. Findings and recommendations:** [final report](docs/findings_and_recommendations.md) with six findings, sized recommendations and a prioritized action plan tied to dashboard KPIs

## Source and attribution

Data: **New York State Department of Health**, *Hospital Inpatient Discharges (SPARCS De-Identified): 2024*, Health Data NY, dataset [sf4k-39ay](https://health.data.ny.gov/d/sf4k-39ay). It's a de-identified public use file containing no protected health information. More at [health.ny.gov/statistics/sparcs](https://www.health.ny.gov/statistics/sparcs/).

The first version of this project used a small synthetic dataset. It's kept in [`legacy/`](legacy/).
