# SQL Analysis: Key Findings

35 business questions answered in SQL against the 2024 New York SPARCS inpatient data (2,196,737 hospital stays at 205 hospitals). Each question's query and full result are in [`sql/analysis/`](../sql/analysis/), with the finding written under the question.

| File | Theme | Questions |
|---|---|---|
| [00_peer_groups.sql](../sql/analysis/00_peer_groups.sql) | Which hospitals are fair to compare (built as `analytics.hospital_peer_group`) | peer groups |
| [01_overview.sql](../sql/analysis/01_overview.sql) | Volume, patients, conditions, regions | Q1–Q7 |
| [02_finance.sql](../sql/analysis/02_finance.sql) | Charges, costs, markup, price variation | Q8–Q13 |
| [03_operations.sql](../sql/analysis/03_operations.sql) | Length of stay, discharge, ED, patient flow | Q14–Q20 |
| [04_outcomes.sql](../sql/analysis/04_outcomes.sql) | Mortality and risk-adjusted performance | Q21–Q25 |
| [05_payer_mix.sql](../sql/analysis/05_payer_mix.sql) | Who pays, and whether it matters | Q26–Q30 |
| [06_hospital_benchmarking.sql](../sql/analysis/06_hospital_benchmarking.sql) | Rankings, concentration, scorecard | Q31–Q35 |

## Top 10 findings

1. **Hospital prices are mostly unrelated to cost.** For the same DRG at the same severity, the most expensive hospital's typical charge is **7.5x to 18.7x** the cheapest. A normal vaginal delivery ranges from **$5,710 to $75,783**. *(Q11)*
2. **Markup depends on geography.** Hospitals charge **3.4x** their costs statewide, but **4.3x** on Long Island against **2.2x** in Western NY. One hospital (Mount Sinai South Nassau) charges **7.2x** cost. *(Q9, Q10)*
3. **Sepsis is the single biggest problem.** It is the #1 illness by stays (7.5%), uses **1.47M bed-days** (twice the next condition), is **8.3% of all charges ($16.5B)** and causes **one in three in-hospital deaths**. *(Q4, Q5, Q8, Q22)*
4. **A few long stays fill the beds.** The **7.7%** of stays lasting 15+ days use **37%** of bed-days, and **31 of 336 DRGs** account for half of all bed-days. *(Q15, Q16)*
5. **Mental health and addiction take a large share of capacity.** Schizophrenia patients average **18.5 days**, and 4 of the top 10 conditions by bed-days are behavioral. A quarter of opioid-related stays end with the patient leaving **against medical advice**. *(Q4, Q5, Q18)*
6. **Hospital outcomes differ widely once case mix is accounted for.** Among comparable general hospitals, deaths range from **0.32x to 1.73x** what their case mix predicts. All four NYU Langone general hospitals rank in the top 5. *(Q24, Q35)*
7. **Safety-net hospitals keep patients longer.** Bellevue alone has **60,083 excess bed-days** against its case mix, and 4 of the 7 longest-stay hospitals are NYC Health + Hospitals facilities. This likely reflects discharge barriers rather than care quality. *(Q25)*
8. **Payer type shows up in outcomes.** In the same condition, severity and age band, Medicaid patients leave against advice **3x** as often as privately insured ones (9.3% vs 2.9%) and stay 0.7 days longer. *(Q29)*
9. **Older patients drive cost and post-acute demand.** Patients 50+ are 59% of stays but **69% of costs**. Only **39%** of patients 70+ go home without help, and 22% go to a nursing home. *(Q2, Q17)*
10. **Care is concentrated.** **36 hospitals (18%)** handle half of all stays. Some procedures are dominated by one center: Bellevue performs **19.4%** of the state's obesity surgery. *(Q32, Q33)*

## Method notes

- **Peer groups:** 25 specialty hospitals with 1,000+ stays are excluded from benchmarking (Q10, Q13, Q24, Q25, Q34, Q35). These are rehab, psychiatric, addiction, orthopedic, cancer, children's and palliative hospitals. Without the exclusion, a palliative-care hospital tops the mortality ranking at 11.7x expected and rehab hospitals look best with almost no deaths. The rule uses each hospital's own patient mix. It is built with the database in `sql/05_analytics_layer.sql`, and `00_peer_groups.sql` lists the excluded hospitals.
- **Risk adjustment:** expected deaths and expected bed-days use indirect standardization. Each stay is given the statewide average outcome for its DRG and its risk or severity class, and the hospital's total is compared with what it actually had. The O/E ratios are point estimates; confidence intervals and significance tests come later in the roadmap (statistics step).
- **Money:** charges are list prices, not payments. The 42 stays with charges under $100 are excluded from financial questions.
- **Volume thresholds:** hospital rankings require 1,000+ stays (2,000+ for risk-adjusted outcomes, 5,000+ for the scorecard) so that small hospitals don't produce extreme ratios by chance.

## Reproduce

After building the database (see the [README](../README.md)), run from the repository root:

```bash
psql -U postgres -d hospital_analytics -f sql/analysis/01_overview.sql   # 00 through 06
```

The same KPIs are available pre-computed in the `analytics` schema (see [data_dictionary.md](data_dictionary.md#analytics-layer)). For example, `analytics.hospital_kpis` holds each hospital's mortality and length-of-stay O/E.
