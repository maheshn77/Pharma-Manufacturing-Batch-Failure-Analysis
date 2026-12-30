# Pharma Batch Failure Analysis
### Somatropin (rhGH) – 346 Batches | Jan 2025 – Sep 2026

End-to-end manufacturing analytics project for recombinant human growth hormone (somatropin) produced in E. coli.  
The analysis identifies the root causes of batch failures, quantifies financial impact, and proposes early-warning rules and corrective actions.

---

## Business Problem

A biotech plant is rejecting 24.9% of batches (86 out of 346), writing off **INR 4.06M** in material cost over 21 months. Failures are detected late (often at day 10–12), and the plant cannot clearly link losses to specific lots, equipment, or process drifts.

**Core Question**  
Which stage, equipment, material lot, or setpoint drift is driving batch failures — and which early signals could have caught them before the batch was lost?

---

## Headline Results

| Metric                        | Value                          |
|-------------------------------|--------------------------------|
| Total batches                 | 346                            |
| Rejected batches              | 86 (24.9%)                     |
| Total material loss           | INR 4.06M                      |
| Projected recoverable loss    | INR 2.42M (59.6%)              |
| Top two causes                | Two supplier lots (45% of loss)|
| Top three causes combined     | 60% of total write-off         |

---

## Key Findings

**1. Two supplier lots caused 45% of the loss (INR 1.83M)**
- Yeast extract lot YE-2509-4 (assay 87.5%) → 21 LOW_OD failures
- Enterokinase lot ENT-2602-5 (assay 90.5%) → 14 LOW_PURITY failures

**2. Fermenter FERM-500L-02 drift explains the OD-setpoint failures**
- 13 of 16 OD_SETPOINT_MISMATCH failures occurred on this unit
- Strongly linked to overdue preventive maintenance (>90 days)

**3. Hour-16 OD check is a powerful early-warning rule**
- Catches 100% of OD-related failures with 0 false alarms
- Frees 616 fermenter hours by stopping bad batches 14 hours earlier

**4. Cell bank is not a root cause**  
Once the two flagged lots and the drifting fermenter are removed, all three Working Cell Banks show similar failure rates (~11%).

**5. Other signals**
- IEX resin performance drops after cycle 80 (HCP jumps to 206 ppm)
- Contamination is not seasonal; slight concentration on seed fermenter FERM-100L-02

---

## Recommendations (Ranked by ROI)

| Priority | Action                                      | Expected Impact              |
|----------|---------------------------------------------|------------------------------|
| 1        | Quarantine the two flagged lots + tighten assay gate (≥95%) and supplier approval check | INR 1.83M (45%)             |
| 2        | Enforce 90-day PM limit on production fermenters + inspect FERM-500L-02 | INR 0.59M (15%)             |
| 3        | Deploy hour-16 OD early-warning rule        | 44 failures caught early + 616 fermenter hours freed |
| 4        | Add post-cleavage conversion hold at 90%    | Catches 9 of 20 LOW_PURITY failures |
| 5        | Cap IEX resin at 80 cycles                  | Prevents late purity issues   |

**Combined non-overlapping savings: INR 2.42M (59.6% of total loss)**

---

## Dataset Overview

- 29 fully populated tables (synthetic data)
- 346 batches (HGH-25-0001 → HGH-26-0346)
- Full coverage of warehouse, equipment, upstream, downstream, deviations and QC

Key tables include: batches, material_lots, fermentation_runs, od_readings, process_data, cleavage, chromatography, deviations, etc.

---

## Approach

1. Data modelling and quality audit across 29 tables  
2. 27 structured SQL questions covering failure concentration, root causes, early warnings and financial impact  
3. Interactive Power BI dashboard  
4. Detailed written analysis with sensitivity/specificity calculations and non-overlapping savings logic

---

© Mahesh Nagargoje
