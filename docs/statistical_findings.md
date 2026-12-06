# Statistical Analysis: Key Findings

Which differences in the 2024 New York SPARCS data are real, and how big are they? The full analysis, code and charts are in [`notebooks/02_statistical_analysis.ipynb`](../notebooks/02_statistical_analysis.ipynb). With 2.2 million stays almost every difference is "statistically significant", so conclusions rest on effect sizes and 95% confidence intervals.

## H1. Real hospital outliers are few

Hospital outcomes vary far more than chance allows. The overdispersion factor φ is about 17 for mortality and about 150 for length of stay, so a chance-only funnel plot flags most hospitals. The **Spiegelhalter (2005)** method instead estimates the normal between-hospital spread (τ) and flags only hospitals beyond it at 99.8%.

| Measure | Outside 99.8%: chance only | Outside 99.8%: adjusted |
|---|---:|---:|
| In-hospital mortality | 80 of 144 | **5** |
| Length of stay | 125 of 144 | **6** |

**Confirmed mortality outliers**
- **Fewer deaths than expected:** NYU Langone Hospital-Brooklyn (O/E 0.32), NYU Langone Hospitals (0.33), Glen Cove Hospital (0.38) and NYU Langone Hospital-Suffolk (0.41).
- **More deaths than expected:** Niagara Falls Memorial Medical Center (107 deaths against 48 expected, O/E 2.25).

**Confirmed length-of-stay outliers**
- **Longer than expected:** Sisters of Charity Hospital St. Joseph Campus (1.55), St. Joseph's Medical Center (1.53), Kings County Hospital Center (1.35, about 45,000 excess bed-days) and South Brooklyn Health (1.35, about 28,000).
- **Shorter than expected:** Massena Hospital (0.52) and Jones Memorial Hospital (0.53).

![Overdispersion-adjusted mortality funnel](../reports/figures/12_mortality_funnel_adjusted.png)

## H2. Price variation is real, and mostly pricing rather than cost

- **Same stay, different hospital.** Within the same DRG at moderate severity, which hospital you go to explains **36–77%** of the variance in log charges (ω²), against 27–66% of log costs. Region alone explains 13–52%. Kruskal–Wallis p < 0.001 for all 8 DRGs.
- **Across hospitals.** A hospital's cost index explains only **41%** of its case-mix-adjusted charge index. Adding region, size, Medicaid share and severity raises R² to **0.72** (robust HC3 errors, n = 144).

| Factor (holding the others constant) | Effect on charges | 95% CI |
|---|---:|---|
| Hudson Valley vs Capital/Adirondacks | +82% | +40% to +136% |
| Long Island vs Capital/Adirondacks | +81% | +50% to +118% |
| New York City vs Capital/Adirondacks | +58% | +26% to +97% |
| Western NY vs Capital/Adirondacks | −18% | −31% to −2% |
| Hospital size ×2 | +10% | +5% to +15% |
| Medicaid share +10 points | −6% | −10% to −3% |
| Cost index +10% | +4% | +2% to +6% |

![Region charge premium](../reports/figures/14_region_charge_premium.png)

## H3. Payer matters, even with the same case mix

Grouped GLMs on all stays, with private insurance as the reference and quasi-likelihood errors. Length of stay is adjusted for DRG × severity (as an offset), age, sex, admission type and ED. The other two outcomes are adjusted for body system (MDC), age, sex, admission type and ED, and death also for APR risk of mortality.

| Payer | Length of stay (rate ratio) | Left against advice (odds ratio) | In-hospital death (odds ratio) |
|---|---|---|---|
| Medicare | 1.08 (1.07–1.09) | 1.86 (1.76–1.97) | 0.95 (0.91–0.99) |
| Medicaid | **1.15** (1.14–1.16) | **2.82** (2.68–2.96) | 0.93 (0.88–0.98) |
| Self-pay (uninsured) | 1.00 (0.97–1.02) | **3.60** (3.27–3.96) | **1.46** (1.29–1.65) |
| Other | 1.06 (1.04–1.08) | 1.44 (1.29–1.59) | 1.25 (1.15–1.35) |

The risk adjustment discriminates well: the DRG × risk-of-mortality norm used for expected deaths has AUC 0.95. **Caution on the death result:** payer is recorded at discharge, and survivors are often enrolled in Medicaid during the stay, so part of the uninsured gap may come from how payer is recorded.

![Payer adjusted effects](../reports/figures/15_payer_adjusted_effects.png)

## H4. Efficiency and safety go together

Across 129 general hospitals with 50+ expected deaths, risk-adjusted length of stay and mortality are positively correlated: **Pearson r = 0.30 (95% CI 0.13–0.45, p < 0.001)**, Spearman ρ = 0.29. Hospitals that discharge sooner than expected do not have more deaths; if anything, they have fewer.

## Limitations

- **Observational data:** the associations are not causal effects.
- **No patient IDs:** readmissions can't be tracked, and payer is recorded at discharge.
- **Money:** charges are list prices, and SPARCS costs are estimates derived from hospital cost reports, so they are not fully independent of charges.
- **Risk adjustment uses administrative codes only:** hospitals that code more thoroughly look sicker and score better.
