# Pharma Manufacturing Batch Failure Analysis: Somatropin (rhGH)

An end-to-end SQL and Power BI root-cause analysis of 346 synthetic somatropin (rhGH) manufacturing batches, uncovering why 1 in 4 batches failed (resulting in an INR 4.06M raw-material loss) and quantifying the financial impact of fixing those bottlenecks.

| Total Batches | Rejected Batches | Raw-Material Loss | Target Failure Rate | Projected Failure Rate | Projected Savings |
| :---: | :---: | :---: | :---: | :---: | :---: |
| 346 | 86 (24.9%) | INR 4.06M | < 15.0% | 9.7% | INR 2.47M – 2.77M |

> Data Note: All data is synthetic, generated to model a GMP E. coli recombinant human growth hormone (somatropin) process. The focus is on the analytical methodology rather than real-world figures. Cost calculations reflect raw materials only.

---

## The Problem

Between January 2025 and September 2026, the plant initiated 346 batches, of which 86 (24.9%) were rejected—writing off INR 4.06M in raw materials (~20% of total material spend).

Prior to this analysis:
- Root causes across process stages, equipment, raw-material lots, and operational settings were unknown.
- Failures were detected too late in the cycle (hour 30 of the fermentation run, or up to day 12 at final QC release).

Objective: Identify the primary drivers of batch failure and reduce the rejection rate below 15%.

---

## Methodology & Approach

1. Database Architecture: Designed a normalized 29-table MySQL schema modeling the full manufacturing lifecycle—warehouse (suppliers, materials, lots), seed and production fermentation, downstream purification, QC release, equipment logs, maintenance, and deviations.
2. Data Simulation: Generated 346 batches (39,009 rows) incorporating realistic bioprocess behavior alongside planted failure modes.
3. Hypothesis-Driven SQL: Authored 12 analytical queries (`sql/02_analysis_queries.sql`), each mapped directly to an operational question.
4. Statistical Validation: Verified every finding using Fisher’s exact and chi-square tests, screened all 131 material lots with Bonferroni multiple-testing correction, and controlled for overlapping failure windows.
5. Executive Reporting: Built a single-page Power BI dashboard powered by a denormalized SQL view (`vw_batch`).

---

## Key Findings

| # | Finding | Evidence |
| :-: | :--- | :--- |
| 1 | Failures spiked during two distinct windows | Failure rate jumped from a ~13% baseline (Jan–Sep 2025) to ~40% (Oct–Dec 2025) and ~45% (Mar–May 2026). |
| 2 | One yeast-extract lot drove the first spike | Lot `YE-2509-4` (87.5% assay vs. 98.8–99.3% normal) caused poor growth in 41% of batches (21/51) vs. ~2% on standard lots. |
| 3 | One enzyme lot caused low-purity failures | Lot `ENT-2602-5` (90.5% assay) caused purity failures in 37% of batches (14/38) vs. ~2% on other lots. Both defective lots came from the same supplier. |
| 4 | Missed maintenance broke oxygen control | Following a 6.5-month maintenance gap, `FERM-500L-02` failed to hold dissolved oxygen above the 30% setpoint (Mar–Aug 2026), causing 13 of 48 runs to fail. |
| 5 | Contamination clustered in one seed unit | Seed fermenter `FERM-100L-02` saw a 5.8% contamination rate (10 events) vs. 1.7% (3 events) on its twin (p = 0.05, suggestive). |
| 6 | Cell bank, shift, and operator were ruled out | Shift (p = 0.27) and operator had no impact; apparent cell-bank differences vanished after controlling for the four root causes above. |
| 7 | Simple early checks catch 95% of OD failures | Checking optical density (OD) against spec at hours 12 and 24 flags 42 of 44 OD failures early enough to intervene. |

> Multiple-Testing Control: Across a lot-by-lot screen of all 131 material lots using Bonferroni correction, only `YE-2509-4` and `ENT-2602-5` remained statistically significant. Every other lot that appeared "risky" simply overlapped with the failure spikes.

---

## Recommendations & Projected Impact

- Supplier Lot Gating: Gate complex-nitrogen and enzyme lots on assay results prior to release, and automatically quarantine any lot after two batch failures.
- In-Process Hold Rule: Place batches on hold post-cleavage whenever conversion falls below 90%.
- Preventive Maintenance & Alarms: Strictly enforce preventive-maintenance schedules and trigger automated alarms if dissolved oxygen drops below 30%.
- Seed Unit Overhaul: Replace seals and audit aseptic transfer procedures on suspect seed fermenter `FERM-100L-02`.
- Early OD Checkpoints: Check optical density (OD) at hours 12 and 24, and hold induction if readings fall out of spec.

Projected Business Impact:
- Failure Rate Reduction: Drops from 24.9% to ~9.7% (well below the 15% target).
- Cost Savings: Recovers ~INR 2.47M in raw materials over 20 months (rising to ~INR 2.77M with early-warning and induction holds).
- Unit Economics: Reduces raw-material cost per released batch by ~13%.

---

## Dashboard Overview

<img width="763" height="438" alt="DashBoard_updated" src="https://github.com/user-attachments/assets/50f8d7cc-0341-41ae-96cf-c91691f88bb9" />


---

## Limitations

- Synthetic Dataset: Failure modes were intentionally modeled to demonstrate analytical rigor; 100% specificity on early-warning rules is an artifact of synthetic data generation.
- Direct Material Costs Only: Excludes labor, utilities, equipment depreciation, and QC testing overhead—making financial savings a conservative lower bound.
- Sample Sizes: Subgroup comparisons rely on small event counts (10–40 events); the seed-fermenter contamination finding (p = 0.05) is suggestive rather than definitive.
- Deterministic Projections: Savings estimates assume corrective actions eliminate 100% of excess failures from identified root causes.

---

## Tech Stack

`MySQL 8` • `SQL (CTEs, Window Functions, Joins)` • `Power BI` • `DAX` • `Statistical Testing (Fisher Exact, Chi-Square, Bonferroni Correction)` 


©️ Mahesh Nagargoje
