# Inpatient Care in New York, 2024: Findings and Recommendations

**For:** hospital system leadership and the New York State Department of Health
**Based on:** all 2,196,737 inpatient stays at 205 New York hospitals in 2024 (SPARCS de-identified data)
**Supporting work:**
- [SQL analysis](sql_findings.md) (35 business questions)
- [Statistical analysis](statistical_findings.md) (which differences are real)
- [Analysis notebooks](../notebooks/)
- [Power BI dashboard](../dashboard/POWERBI_GUIDE.md)

---

## Executive summary

New York hospitals billed **$199 billion** for 2.2 million stays in 2024, against an estimated **$58 billion** cost of care. The analysis points to five things leadership can act on:

1. **Beds are lost to avoidable length of stay, not to volume.** 54 general hospitals keep patients longer than their case mix predicts. That adds up to **619,000 excess bed-days, about 1,700 beds occupied year-round.** Sepsis alone uses 1.47 million bed-days.
2. **Discharge barriers fall on Medicaid patients and the elderly.** With the same diagnosis and severity, Medicaid stays run **15% longer** than privately insured ones, and nearly half of patients aged 70+ need a nursing home or home health care when they leave.
3. **Prices are set locally, not by cost.** For the same stay, the priciest hospital charges **10–19×** the cheapest. Which hospital a patient goes to explains up to **77%** of the variation in what they're charged. Downstate hospitals charge **58–82% more** than Capital/Adirondacks hospitals with the same costs and case mix.
4. **Real quality outliers are few, and naming the wrong ones has a cost.** A naive comparison flags 80 hospitals for unusual mortality. After allowing for normal variation between hospitals, only **5** are confirmed.
5. **Uninsured patients fare worse in the same circumstances.** After adjusting for case mix, they have **46% higher odds of dying in hospital** and **3.6× the odds of leaving against medical advice.**

**Top three recommendations**
- **Length of stay:** run a length-of-stay program focused on sepsis and long-stay discharge planning at the 54 hospitals above their expected stay.
- **Post-acute placement:** fix post-acute placement and Medicaid authorization bottlenecks.
- **Insurance at admission:** screen every uninsured patient for coverage eligibility when they're admitted.

---

## About the analysis

- **Data.** New York's de-identified inpatient discharge file for 2024 has one row per hospital stay, with diagnosis, DRG, severity, length of stay, discharge destination, payer, charges and estimated costs. It has no patient IDs, doctors or exact dates.
- **Fair comparison.** Hospitals are compared with what their own patients would be *expected* to experience statewide: the same DRG and severity for length of stay and charges, and the same DRG and risk of mortality for deaths. 25 specialty hospitals (rehab, psychiatric, cancer, children's, palliative) are kept out of benchmarking.
- **Real vs. noise.** Outliers are called only beyond overdispersion-adjusted 99.8% limits (Spiegelhalter method). Effects are reported with 95% confidence intervals.
- **Charges are list prices, not payments.** Dollar figures describe what hospitals bill, not what insurers or patients actually pay.

---

## 1. Capacity: a short list of conditions fills the beds

![Stays of 15+ days are 8% of admissions but 37% of bed-days](../reports/figures/03_long_stays_bed_days.png)

**What we found**
- **Long stays use most of the beds.** Stays of 15+ days are **7.7% of admissions but 37% of bed-days**, and **31 of 336 DRGs** account for half of all bed-days.
- **Sepsis is the largest single condition.** It accounts for 163,590 stays, **1.47 million bed-days** (twice the next condition), **$6.7 billion** in estimated cost and **one in three in-hospital deaths**.
- **Avoidable days are concentrated.** 54 of 144 general hospitals stay longer than their case mix predicts, for **619,000 excess bed-days**. Spread over a year, that's roughly **1,700 beds**, equal to several large hospitals.
- **Shorter stays don't cost lives.** Hospitals with shorter risk-adjusted stays also tend to have fewer deaths (r = 0.30, 95% CI 0.13–0.45).

**Recommendations**
- **Target sepsis first.** Early-recognition protocols (sepsis bundles) and daily discharge-readiness reviews for sepsis patients. *Cutting sepsis stays by one day frees about 164,000 bed-days, roughly 450 beds a year.*
- **Escalate long stays.** Review every stay that reaches day 10, since that's where 15+ day stays begin to accumulate bed-days.
- **Benchmark against the right peers.** Each of the 54 hospitals should track its own LOS O/E (observed vs. expected length of stay) monthly. *Closing half the gap returns about 850 beds of capacity without building any.*

## 2. Discharge barriers: Medicaid patients and the elderly wait longest

![Adjusted effect of payer on length of stay, leaving against advice and death](../reports/figures/15_payer_adjusted_effects.png)

**What we found**
- **Medicaid and Medicare stays run longer.** With the same DRG, severity, age, sex and admission route, Medicaid stays are **15% longer** than privately insured ones (rate ratio 1.15, 95% CI 1.14–1.16), and Medicare stays 8% longer. Medicaid stays alone exceed expectations by **153,000 bed-days**, about 420 beds.
- **Two hospitals are confirmed length-of-stay outliers.** After the statistical adjustment, **Kings County Hospital Center** (+45,000 excess bed-days) and **South Brooklyn Health** (+28,000) remain outliers. Both are NYC Health + Hospitals safety-net facilities. The longest risk-adjusted stays overall are at safety-net hospitals, which also carry the highest Medicaid shares.
- **The elderly need placement.** **46%** of patients aged 70+ leave to a skilled nursing home or home health care, against 23% of patients overall.

This pattern points to **waits for placement and authorization**, not slower clinical care.

**Recommendations**
- **Line up post-acute care earlier.** Create preferred-provider agreements with nursing homes and home-health agencies that guarantee placement within 24–48 hours of medical readiness, starting with the confirmed outlier hospitals.
- **Speed up Medicaid approvals.** Measure Medicaid managed-care authorization time for post-acute care and set a turnaround standard. *This is a state and payer lever.*
- **Report delays separately.** Record "medically ready, awaiting placement" days as their own category, so discharge delay can be told apart from clinical length of stay.

## 3. Prices: the same care at very different prices

![For the same stay, the priciest hospital charges 10x to 19x the cheapest](../reports/figures/05_price_variation.png)

**What we found**
- **Prices vary 10–19× for the same stay.** For the same DRG at moderate severity, the priciest hospital's typical charge is **10–19×** the cheapest. A moderate-severity vaginal delivery ranges from **$5,710 to $75,783** (state median $31,488). Seven hospitals charge 1.5× the median or more, and 48 charge two-thirds or less.
- **The hospital matters more than the patient.** Which hospital a patient goes to explains **36–77%** of the variation in charges, more than it explains costs.
- **Costs explain less than half.** Across hospitals, costs explain only **41%** of charge levels. At equal cost, size and case mix, **Hudson Valley (+82%), Long Island (+81%) and NYC (+58%)** hospitals charge far more than Capital/Adirondacks. Hospitals twice as large charge 10% more.

**Recommendations**
- **For the state and payers:** publish a case-mix-adjusted **charge index** per hospital (it's in the dashboard), and pilot **reference pricing** for predictable, plannable services such as deliveries and joint replacements.
- **For hospital systems:** review the chargemaster at hospitals with a charge index above 1.5. List prices far above peers create risk to reputation and to self-pay patients without adding revenue from negotiated contracts.
- **Note on scope:** these are charges, not payments. Before acting on price levels, link this analysis to claims or price-transparency files to measure negotiated rates.

## 4. Quality: few real outliers, so name them carefully

![Overdispersion-adjusted funnel plot of risk-adjusted hospital mortality](../reports/figures/12_mortality_funnel_adjusted.png)

**What we found**
- **Most apparent outliers are noise.** A naive comparison puts **80 of 144** general hospitals outside the 99.8% limits for mortality. Hospitals simply differ more than a basic statistical model assumes, through coding depth, do-not-resuscitate rates and local population health. Allowing for that leaves **5 confirmed outliers**.
- **Fewer deaths than expected:** NYU Langone Hospital-Brooklyn (0.32×), NYU Langone Hospitals (0.33×), Glen Cove Hospital (0.38×) and NYU Langone Hospital-Suffolk (0.41×).
- **More deaths than expected:** **Niagara Falls Memorial Medical Center**, with 107 deaths against 48 expected (2.25×).

**Recommendations**
- **Review Niagara Falls Memorial,** looking at clinical care and coding together. Patient deaths, palliative-care coding and transfer patterns should all be checked before drawing conclusions.
- **Learn from the low-mortality hospitals, and verify first.** Study the NYU Langone hospitals for practices others can adopt, but first check whether more thorough coding (which makes patients look sicker on paper) explains part of their advantage.
- **Adjust public scorecards.** Any public or board-level hospital scorecard should use overdispersion-adjusted limits. Naive limits would wrongly label about 75 hospitals.

## 5. Equity: who pays changes what happens

**What we found** (all compared with privately insured patients, adjusting for case mix and demographics)
- **Leaving against medical advice:** odds are **3.6×** higher for uninsured patients (95% CI 3.3–4.0) and **2.8×** for Medicaid patients. Opioid-related stays have the highest rate: **25%** of patients leave against advice.
- **Dying in hospital:** uninsured patients have **46% higher odds** (95% CI 29–65%). That's roughly **190 more deaths** among 34,786 uninsured stays than private-insurance odds would give (range 140–240).

Part of the death gap may come from how payer is recorded: survivors are often enrolled in Medicaid during the stay, so patients who die early are more likely to stay "self-pay". It is a warning signal to investigate, not proof of cause.

**Recommendations**
- **Check coverage at admission.** Screen uninsured patients for presumptive Medicaid eligibility, and engage financial counselling before discharge planning begins.
- **Offer addiction care in hospital.** Run inpatient addiction consult services, with medication for opioid use disorder started in hospital, to cut against-advice discharges among substance-use patients.
- **Track it like a quality measure.** Treat the against-advice discharge rate by payer as a quality metric (it's in the dashboard, page 3), and link hospital records to post-discharge outcomes to test whether the uninsured death gap is real.

## 6. Behavioral health takes a large, slow-moving share of beds

**What we found**
- **A large share of beds:** mental health and substance-use stays (MDC 19–20) account for **12.6% of all bed-days**, 1.61 million in total.
- **Long stays:** mental-health stays average **13.9 days**. Schizophrenia stays average **18.5 days**, more than three times the 5.8-day average for all stays.
- **Among the biggest users:** four of the top ten conditions by bed-days are behavioral.

**Recommendations**
- **Expand step-down options.** Invest in community crisis-stabilisation and step-down beds, so psychiatric patients who are clinically ready can leave acute beds.
- **Track psychiatric delays separately.** Measure "awaiting community placement" days for psychiatric patients separately, as for post-acute placement in section 2.

---

## Prioritized action plan

| # | Action | Owner | Expected impact | Effort | KPI to track (dashboard) |
|---|---|---|---|---|---|
| 1 | Sepsis pathway and daily discharge-readiness review | Hospital CMOs | Up to ~450 beds/yr from −1 day per sepsis stay | Medium | `LOS O/E` with Body system = infectious diseases, page 3 |
| 2 | Post-acute placement agreements; Medicaid authorization standard | Hospital systems, NYS DOH, Medicaid plans | Part of 153,000 Medicaid excess bed-days (~420 beds) | Medium | `LOS O/E` by payer, page 3 |
| 3 | LOS benchmarking at the 54 hospitals above expected | Hospital COOs | ~850 beds if half the gap closes | Low | `Excess Bed Days`, page 3 |
| 4 | Presumptive-eligibility screening for uninsured patients | Hospital finance and social work | Coverage for uninsured patients; tests the 1.46 death odds ratio | Low | `Left AMA %` and `Mortality %` by payer |
| 5 | Inpatient addiction consult services | Hospital behavioral health | Fewer of the 57,701 against-advice discharges (25% of opioid stays) | Medium | `Left AMA %` with Body system = alcohol/drug use, page 3 |
| 6 | Clinical and coding review at Niagara Falls Memorial | Hospital leadership, DOH | Resolves the one confirmed high-mortality outlier | Low | `Mortality O/E`, page 4 |
| 7 | Publish case-mix-adjusted charge index; pilot reference pricing | NYS DOH, payers | Price transparency for 10–19× variation | High | `Charge Index`, page 2 |
| 8 | Community step-down capacity for behavioral health | NYS OMH, counties | Releases part of 1.6 million behavioral bed-days | High | `Avg Length of Stay` with Body system = mental diseases, page 1 |

**Sequencing.** Actions 3, 4 and 6 are quick wins that use existing data and staff. Actions 1, 2 and 5 are the biggest capacity levers within a year. Actions 7 and 8 need policy decisions and funding.

---

## Limitations

- **Observational data.** The results show associations, not causes. Payer, for example, may stand in for social factors.
- **No patient IDs or dates.** Readmissions, seasonality and trends within 2024 can't be measured.
- **Administrative coding.** Risk adjustment relies on how thoroughly hospitals code their patients, which affects outcome comparisons.
- **Rough bed estimates.** Bed equivalents assume year-round occupancy (bed-days ÷ 365) and ignore staffing and case-type mix.
- **Charges and costs.** Charges are list prices, and costs are estimates derived from hospital cost reports.

## Next steps for the analysis

1. **Add earlier years** of SPARCS data (2018–2023) to separate trends from one-year effects.
2. **Use the identified file.** Link the limited-access SPARCS file, which has patient IDs, to measure readmissions and test the uninsured mortality gap.
3. **Add actual payments.** Join hospital price-transparency (negotiated rate) files, to move from charges to real prices.
