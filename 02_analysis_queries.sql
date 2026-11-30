USE bioprocess_analytics;

-- =====================================================================
-- Q1. How big is the problem? Which failure categories and stages lose the most batches and money?
-- =====================================================================
SELECT failure_category,
       failed_stage,
       COUNT(*)                                                    AS batches,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)            AS pct_of_failures,
       ROUND(SUM(total_cost) / 100000, 2)                          AS material_cost_lakh
FROM batches
WHERE final_outcome = 'rejected'
GROUP BY failure_category, failed_stage
ORDER BY batches DESC;

-- =====================================================================
-- Q2. Is the failure rate getting worse over time, and in which months did it spike?
-- =====================================================================
SELECT DATE_FORMAT(start_ts, '%Y-%m')                              AS month,
       COUNT(*)                                                    AS batches,
       SUM(final_outcome = 'rejected')                             AS rejected,
       ROUND(100 * AVG(final_outcome = 'rejected'), 1)             AS fail_pct
FROM batches
GROUP BY DATE_FORMAT(start_ts, '%Y-%m')
ORDER BY month;

-- =====================================================================
-- Q3. Do some fermenters fail more than their twin? (fermentation-stage failures only)
-- =====================================================================
SELECT r.stage,
       r.equipment_id,
       COUNT(DISTINCT r.batch_id)                                                          AS batches,
       SUM(b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH','CONTAMINATION'))        AS fermentation_failures,
       ROUND(100 * AVG(b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH','CONTAMINATION')), 1) AS fail_pct
FROM fermentation_runs r
JOIN batches b ON b.batch_id = r.batch_id
GROUP BY r.stage, r.equipment_id
ORDER BY r.stage, r.equipment_id;

-- =====================================================================
-- Q4. Does shift or operator matter? (failure rate by shift, then by operator)
-- =====================================================================
SELECT b.shift_id,
       o.operator_name,
       COUNT(*)                                                    AS batches,
       SUM(b.final_outcome = 'rejected')                           AS rejected,
       ROUND(100 * AVG(b.final_outcome = 'rejected'), 1)           AS fail_pct,
       SUM(b.failure_category = 'CONTAMINATION')                   AS contaminated,
       SUM(b.failure_category = 'LOW_HARVEST_YIELD')               AS low_harvest
FROM batches b
JOIN operators o ON o.operator_id = b.operator_id
GROUP BY b.shift_id, o.operator_name
ORDER BY b.shift_id, fail_pct DESC;

-- =====================================================================
-- Q5. Is dissolved oxygen drifting on any production fermenter? (monthly DO, hour 16 onward)
-- =====================================================================
SELECT DATE_FORMAT(r.start_ts, '%Y-%m')                            AS month,
       r.equipment_id,
       COUNT(DISTINCT r.run_id)                                    AS runs,
       ROUND(AVG(p.do_pct), 1)                                     AS avg_do_pct,
       SUM(p.do_pct < 30)                                          AS readings_below_30
FROM fermentation_runs r
JOIN process_data p ON p.run_id = r.run_id
WHERE r.stage = 'prod_500L' AND p.hour_mark >= 16
GROUP BY DATE_FORMAT(r.start_ts, '%Y-%m'), r.equipment_id
ORDER BY month, r.equipment_id;

-- =====================================================================
-- Q6. Does overdue preventive maintenance explain OD/setpoint failures? (days since last PM at batch time)
-- =====================================================================
WITH prod AS (
    SELECT r.batch_id, r.equipment_id,
           DATEDIFF(DATE(r.start_ts),
                    (SELECT MAX(m.pm_date) FROM maintenance m
                     WHERE m.equipment_id = r.equipment_id
                       AND m.pm_type = 'preventive'
                       AND m.pm_date <= DATE(r.start_ts))) AS days_since_pm
    FROM fermentation_runs r
    WHERE r.stage = 'prod_500L'
)
SELECT CASE WHEN days_since_pm <= 90  THEN '1) 0-90 days'
            WHEN days_since_pm <= 120 THEN '2) 91-120 days'
            ELSE '3) over 120 days' END                            AS pm_age_band,
       COUNT(*)                                                    AS batches,
       SUM(b.failure_category = 'OD_SETPOINT_MISMATCH')            AS od_setpoint_failures,
       ROUND(100 * AVG(b.failure_category = 'OD_SETPOINT_MISMATCH'), 1) AS pct
FROM prod
JOIN batches b ON b.batch_id = prod.batch_id
GROUP BY pm_age_band
ORDER BY pm_age_band;

-- =====================================================================
-- Q7. Is a specific yeast extract lot or supplier behind the low-OD batches?
-- =====================================================================
SELECT l.lot_id, s.supplier_name, l.received_date, l.assay_value,
       COUNT(DISTINCT c.batch_id)                                  AS batches,
       SUM(b.failure_category = 'LOW_OD')                          AS low_od_batches,
       ROUND(100 * AVG(b.failure_category = 'LOW_OD'), 1)          AS low_od_pct
FROM material_consumption c
JOIN material_lots l ON l.lot_id = c.lot_id
JOIN materials m     ON m.material_id = l.material_id
JOIN suppliers s     ON s.supplier_id = l.supplier_id
JOIN batches b       ON b.batch_id = c.batch_id
WHERE m.material_name = 'Yeast extract' AND c.stage = 'prod_500L'
GROUP BY l.lot_id, s.supplier_name, l.received_date, l.assay_value
ORDER BY l.received_date;

-- =====================================================================
-- Q8. Does enzyme (enterokinase) lot activity drive cleavage conversion and downstream purity failures?
-- =====================================================================
SELECT cl.enterokinase_lot_id,
       l.assay_value                                               AS lot_assay,
       COUNT(*)                                                    AS batches,
       ROUND(AVG(cl.conversion_pct), 1)                            AS avg_conversion_pct,
       SUM(cl.conversion_pct < 90)                                 AS below_90_pct,
       SUM(b.failure_category = 'LOW_PURITY')                      AS low_purity_batches
FROM cleavage cl
JOIN material_lots l ON l.lot_id = cl.enterokinase_lot_id
JOIN batches b       ON b.batch_id = cl.batch_id
GROUP BY cl.enterokinase_lot_id, l.assay_value, l.received_date
ORDER BY l.received_date;

-- =====================================================================
-- Q9. Does IEX resin ageing (cycle number) reduce purity and recovery? Where is the cut-off?
-- =====================================================================
SELECT CASE WHEN resin_cycle_no <= 50 THEN '1) cycles 1-50'
            WHEN resin_cycle_no <= 75 THEN '2) cycles 51-75'
            ELSE '3) cycles 76-90' END                             AS resin_age,
       COUNT(*)                                                    AS runs,
       ROUND(AVG(purity_pct), 2)                                   AS avg_iex_purity,
       ROUND(AVG(recovery_pct), 1)                                 AS avg_recovery,
       ROUND(AVG(hcp_ppm), 0)                                      AS avg_hcp_ppm
FROM chromatography
WHERE step = 'IEX'
GROUP BY resin_age
ORDER BY resin_age;

-- =====================================================================
-- Q10a. Is contamination concentrated on one 100 L fermenter, and does shift add to it?
-- =====================================================================
SELECT r.equipment_id                                              AS seed_100L_fermenter,
       b.shift_id,
       COUNT(*)                                                    AS batches,
       SUM(b.failure_category = 'CONTAMINATION')                   AS contaminated,
       ROUND(100 * AVG(b.failure_category = 'CONTAMINATION'), 1)   AS contamination_pct
FROM fermentation_runs r
JOIN batches b ON b.batch_id = r.batch_id
WHERE r.stage = 'seed_100L'
GROUP BY r.equipment_id, b.shift_id
ORDER BY r.equipment_id, b.shift_id;

-- Q10b. Can OD alone detect contamination? (hour-30 OD of clean vs contaminated production runs, against the spec max)
SELECT ct.result,
       COUNT(*)                                                    AS runs,
       ROUND(AVG(ct.od_at_test), 2)                                AS avg_od_at_30h,
       SUM(ct.od_at_test > s.max_od)                               AS above_spec_max
FROM contamination_tests ct
JOIN fermentation_runs r ON r.run_id = ct.run_id
JOIN od_spec s           ON s.stage = r.stage AND s.hour_mark = ct.hour_mark
WHERE r.stage = 'prod_500L' AND ct.hour_mark = 30 AND ct.test_type = 'gram_stain'
GROUP BY ct.result;

-- =====================================================================
-- Q11. Could we have caught fermentation failures early? (OD at hour 16 below spec minimum)
-- =====================================================================
WITH early AS (
    SELECT r.batch_id,
           MAX(o.od600 < s.min_od) AS od16_below_spec
    FROM fermentation_runs r
    JOIN od_readings o ON o.run_id = r.run_id
    JOIN od_spec s     ON s.stage = r.stage AND s.hour_mark = o.hour_mark
    WHERE r.stage = 'prod_500L' AND o.hour_mark = 16
    GROUP BY r.batch_id
)
SELECT e.od16_below_spec,
       COUNT(*)                                                                    AS batches,
       SUM(b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH'))                AS od_related_failures,
       ROUND(100 * AVG(b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH')), 1) AS failure_pct,
       ROUND(100 * SUM(b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH'))
             / SUM(SUM(b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH'))) OVER (), 1) AS pct_of_all_od_failures
FROM early e
JOIN batches b ON b.batch_id = e.batch_id
GROUP BY e.od16_below_spec;

-- =====================================================================
-- Q12. What is it worth? Material cost lost per failure category and the saving if the top causes are cut by 60%
-- =====================================================================
WITH loss AS (
    SELECT failure_category, COUNT(*) AS batches, SUM(total_cost) AS cost
    FROM batches
    WHERE final_outcome = 'rejected'
    GROUP BY failure_category
)
SELECT failure_category,
       batches,
       ROUND(cost / 100000, 2)                                     AS cost_lakh,
       ROUND(100 * cost / SUM(cost) OVER (), 1)                    AS pct_of_loss,
       ROUND(100 * SUM(cost) OVER (ORDER BY cost DESC) / SUM(cost) OVER (), 1) AS cumulative_pct,
       ROUND(0.6 * cost / 100000, 2)                               AS saving_at_60pct_cut_lakh
FROM loss
ORDER BY cost DESC;
