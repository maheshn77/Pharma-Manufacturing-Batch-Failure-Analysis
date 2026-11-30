USE bioprocess_analytics;
-- Dashboard views (MySQL 8). Load these two views into Power BI; no DAX columns needed.
DROP VIEW IF EXISTS vw_batch;
CREATE OR REPLACE VIEW vw_batch AS
SELECT
  b.batch_id, b.wcb_lot, b.start_ts,
  DATE_FORMAT(b.start_ts,'%Y-%m-01') AS month_start,
  b.shift_id, b.operator_id, b.final_outcome, b.failure_category, b.failed_stage,
  b.total_cost,
  CASE WHEN b.final_outcome='rejected' THEN 1 ELSE 0 END AS is_rejected,
  CASE WHEN b.final_outcome='rejected' THEN b.total_cost ELSE 0 END AS wasted_cost,
  CASE WHEN b.failure_category='LOW_OD' THEN 1 ELSE 0 END AS is_low_od,
  CASE WHEN b.failure_category='LOW_PURITY' THEN 1 ELSE 0 END AS is_low_purity,
  CASE WHEN b.failure_category='OD_SETPOINT_MISMATCH' THEN 1 ELSE 0 END AS is_od_mismatch,
  CASE WHEN b.failure_category='CONTAMINATION' THEN 1 ELSE 0 END AS is_contamination,
  sd.equipment_id AS seed_unit,
  pr.equipment_id AS prod_unit,
  yl.lot_id AS yeast_lot,
  cl.enterokinase_lot_id AS ek_lot,
  cl.conversion_pct,
  sf.final_od AS flask_od,
  COALESCE(CASE WHEN o12.od600 < s12.min_od THEN 1 ELSE 0 END,0) AS od_h12_flag,
  COALESCE(CASE WHEN o24.od600 < s24.min_od THEN 1 ELSE 0 END,0) AS od_h24_flag,
  COALESCE(g.gram24,0) AS gram_h24_flag,
  CASE WHEN COALESCE(o12.od600 < s12.min_od,0)=1 OR COALESCE(o24.od600 < s24.min_od,0)=1 THEN 1 ELSE 0 END AS od_h12_24_flag,
  CASE WHEN b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH') THEN 1 ELSE 0 END AS ferm_od_fail,
  CASE WHEN b.failure_category='CONTAMINATION' AND b.failed_stage='prod_500L' THEN 1 ELSE 0 END AS prod_gram_fail,
  CASE WHEN b.failure_category IN ('LOW_OD','OD_SETPOINT_MISMATCH') OR (b.failure_category='CONTAMINATION' AND b.failed_stage='prod_500L') THEN 1 ELSE 0 END AS ferm_any_fail,
  CASE WHEN pr.equipment_id IS NOT NULL THEN 1 ELSE 0 END AS in_prod,
  CASE WHEN cl.conversion_pct IS NOT NULL THEN 1 ELSE 0 END AS has_cleavage,
  CASE WHEN yl.lot_id='YE-2509-4' THEN 1 ELSE 0 END AS is_ye_bad,
  CASE WHEN cl.enterokinase_lot_id='ENT-2602-5' THEN 1 ELSE 0 END AS is_ek_bad,
  CASE WHEN sd.equipment_id='FERM-100L-02' THEN 1 ELSE 0 END AS is_seed02,
  ROUND(dv.d,2) AS prod_do_avg,
  ip.s AS iptg_cost,
  CASE WHEN cl.conversion_pct < 90 THEN 1 ELSE 0 END AS conv_flag,
  CASE WHEN COALESCE(o12.od600 < s12.min_od,0)=1 OR COALESCE(o24.od600 < s24.min_od,0)=1
         OR COALESCE(g.gram24,0)=1 THEN 1 ELSE 0 END AS ew_flag,
  CASE WHEN pr.equipment_id='FERM-500L-02' AND pr.start_ts >= '2026-03-01' AND pr.start_ts < '2026-08-16' THEN 1 ELSE 0 END AS in_do_window,
  CASE
    WHEN yl.lot_id='YE-2509-4' THEN 'Yeast lot YE-2509-4'
    WHEN cl.enterokinase_lot_id='ENT-2602-5' THEN 'Enterokinase lot ENT-2602-5'
    WHEN pr.equipment_id='FERM-500L-02' AND pr.start_ts >= '2026-03-01' AND pr.start_ts < '2026-08-16' THEN 'FERM-500L-02 DO drift'
    WHEN sd.equipment_id='FERM-100L-02' THEN 'FERM-100L-02 seed unit'
    ELSE 'Unexposed' END AS exposure_group,
  CASE WHEN yl.lot_id='YE-2509-4' OR cl.enterokinase_lot_id='ENT-2602-5'
         OR (pr.equipment_id='FERM-500L-02' AND pr.start_ts >= '2026-03-01' AND pr.start_ts < '2026-08-16')
         OR sd.equipment_id='FERM-100L-02' THEN 0 ELSE 1 END AS is_unexposed
FROM batches b
LEFT JOIN fermentation_runs sd ON sd.batch_id=b.batch_id AND sd.stage='seed_100L'
LEFT JOIN fermentation_runs pr ON pr.batch_id=b.batch_id AND pr.stage='prod_500L'
LEFT JOIN (SELECT batch_id, MIN(lot_id) AS lot_id FROM material_consumption WHERE lot_id LIKE 'YE-%' GROUP BY batch_id) yl ON yl.batch_id=b.batch_id
LEFT JOIN cleavage cl ON cl.batch_id=b.batch_id
LEFT JOIN (SELECT run_id, AVG(do_pct) AS d FROM process_data WHERE hour_mark>=16 GROUP BY run_id) dv ON dv.run_id=pr.run_id
LEFT JOIN (SELECT batch_id, SUM(cost) AS s FROM material_consumption WHERE stage='induction' GROUP BY batch_id) ip ON ip.batch_id=b.batch_id
LEFT JOIN shake_flask sf ON sf.batch_id=b.batch_id
LEFT JOIN od_readings o12 ON o12.run_id=pr.run_id AND o12.hour_mark=12
LEFT JOIN od_spec s12 ON s12.stage='prod_500L' AND s12.hour_mark=12
LEFT JOIN od_readings o24 ON o24.run_id=pr.run_id AND o24.hour_mark=24
LEFT JOIN od_spec s24 ON s24.stage='prod_500L' AND s24.hour_mark=24
LEFT JOIN (SELECT run_id, MAX(CASE WHEN result='contaminated' THEN 1 ELSE 0 END) AS gram24
           FROM contamination_tests WHERE hour_mark=24 AND test_type='gram_stain' GROUP BY run_id) g ON g.run_id=pr.run_id;

DROP VIEW IF EXISTS vw_do_monthly;
CREATE OR REPLACE VIEW vw_do_monthly AS
SELECT r.equipment_id, DATE_FORMAT(r.start_ts,'%Y-%m-01') AS month_start,
       COUNT(DISTINCT r.run_id) AS runs, ROUND(AVG(p.do_pct),2) AS avg_do_pct
FROM process_data p JOIN fermentation_runs r ON r.run_id=p.run_id
WHERE r.stage='prod_500L' AND p.hour_mark>=16
GROUP BY r.equipment_id, DATE_FORMAT(r.start_ts,'%Y-%m-01');

-- ---------- Early-warning rules (live) ----------
DROP VIEW IF EXISTS vw_rules;
CREATE OR REPLACE VIEW vw_rules AS
SELECT r.*, ROUND(100.0*caught/targets,0) AS sensitivity_pct, ROUND(100.0*(negatives-false_alarms)/negatives,0) AS specificity_pct FROM (
SELECT 'OD below spec at hour 12' AS rule_name,
  SUM(CASE WHEN (is_low_od=1 OR is_od_mismatch=1) AND od_h12_flag=1 THEN 1 ELSE 0 END) AS caught,
  SUM(CASE WHEN is_low_od=1 OR is_od_mismatch=1 THEN 1 ELSE 0 END) AS targets,
  SUM(CASE WHEN NOT (is_low_od=1 OR is_od_mismatch=1) AND od_h12_flag=1 THEN 1 ELSE 0 END) AS false_alarms,
  SUM(CASE WHEN NOT (is_low_od=1 OR is_od_mismatch=1) THEN 1 ELSE 0 END) AS negatives
FROM vw_batch WHERE prod_unit IS NOT NULL
UNION ALL
SELECT 'OD below spec at hour 12 or 24',
  SUM(CASE WHEN (is_low_od=1 OR is_od_mismatch=1) AND (od_h12_flag=1 OR od_h24_flag=1) THEN 1 ELSE 0 END),
  SUM(CASE WHEN is_low_od=1 OR is_od_mismatch=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN NOT (is_low_od=1 OR is_od_mismatch=1) AND (od_h12_flag=1 OR od_h24_flag=1) THEN 1 ELSE 0 END),
  SUM(CASE WHEN NOT (is_low_od=1 OR is_od_mismatch=1) THEN 1 ELSE 0 END)
FROM vw_batch WHERE prod_unit IS NOT NULL
UNION ALL
SELECT 'Gram stain positive at hour 24',
  SUM(CASE WHEN is_contamination=1 AND failed_stage='prod_500L' AND gram_h24_flag=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN is_contamination=1 AND failed_stage='prod_500L' THEN 1 ELSE 0 END),
  SUM(CASE WHEN NOT (is_contamination=1 AND failed_stage='prod_500L') AND gram_h24_flag=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN NOT (is_contamination=1 AND failed_stage='prod_500L') THEN 1 ELSE 0 END)
FROM vw_batch WHERE prod_unit IS NOT NULL
UNION ALL
SELECT 'OD rule (12/24) or gram stain 24 - all fermentation failures',
  SUM(CASE WHEN (is_low_od=1 OR is_od_mismatch=1 OR (is_contamination=1 AND failed_stage='prod_500L')) AND ew_flag=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN is_low_od=1 OR is_od_mismatch=1 OR (is_contamination=1 AND failed_stage='prod_500L') THEN 1 ELSE 0 END),
  SUM(CASE WHEN NOT (is_low_od=1 OR is_od_mismatch=1 OR (is_contamination=1 AND failed_stage='prod_500L')) AND ew_flag=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN NOT (is_low_od=1 OR is_od_mismatch=1 OR (is_contamination=1 AND failed_stage='prod_500L')) THEN 1 ELSE 0 END)
FROM vw_batch WHERE prod_unit IS NOT NULL
UNION ALL
SELECT 'Cleavage conversion below 90%',
  SUM(CASE WHEN is_low_purity=1 AND conv_flag=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN is_low_purity=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN is_low_purity=0 AND conv_flag=1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN is_low_purity=0 THEN 1 ELSE 0 END)
FROM vw_batch WHERE conversion_pct IS NOT NULL) r;

-- ---------- Root-cause savings (live): excess failures over the rate on all other batches ----------
DROP VIEW IF EXISTS vw_root_cause_savings;
CREATE OR REPLACE VIEW vw_root_cause_savings AS
WITH t AS (SELECT COUNT(*) AS n, SUM(is_low_od) AS lo, SUM(is_od_mismatch) AS om, SUM(is_contamination) AS ct, SUM(is_low_purity) AS lp FROM vw_batch),
c AS (SELECT AVG(CASE WHEN failure_category='LOW_OD' THEN total_cost END) AS c_lo,
             AVG(CASE WHEN failure_category='LOW_PURITY' THEN total_cost END) AS c_lp,
             AVG(CASE WHEN failure_category='OD_SETPOINT_MISMATCH' THEN total_cost END) AS c_om,
             AVG(CASE WHEN failure_category='CONTAMINATION' THEN total_cost END) AS c_ct,
             AVG(CASE WHEN failure_category='LOW_HARVEST_YIELD' THEN total_cost END) AS c_hy
      FROM vw_batch WHERE is_rejected=1),
ye AS (SELECT COUNT(*) AS n, SUM(is_low_od) AS f FROM vw_batch WHERE yeast_lot='YE-2509-4'),
ek AS (SELECT COUNT(*) AS n, SUM(is_low_purity) AS f FROM vw_batch WHERE ek_lot='ENT-2602-5'),
cl AS (SELECT COUNT(*) AS n FROM vw_batch WHERE conversion_pct IS NOT NULL),
dr AS (SELECT COUNT(*) AS n, SUM(is_od_mismatch) AS f FROM vw_batch WHERE in_do_window=1),
sd AS (SELECT COUNT(*) AS n, SUM(is_contamination) AS f FROM vw_batch WHERE seed_unit='FERM-100L-02'),
ex AS (SELECT ye.f - ye.n*1.0*(t.lo-ye.f)/(t.n-ye.n) AS e_ye,
              ek.f - ek.n*1.0*(t.lp-ek.f)/(cl.n-ek.n) AS e_ek,
              dr.f - dr.n*1.0*(t.om-dr.f)/(t.n-dr.n) AS e_dr,
              sd.f - sd.n*1.0*(t.ct-sd.f)/(t.n-sd.n) AS e_ct,
              t.lo, t.om FROM t, ye, ek, cl, dr, sd),
ew AS (SELECT SUM(CASE WHEN (is_low_od=1 OR is_od_mismatch=1) AND od_h12_flag=1 THEN 1.0 ELSE 0 END)
              / NULLIF(SUM(CASE WHEN is_low_od=1 OR is_od_mismatch=1 THEN 1 ELSE 0 END),0) AS sens FROM vw_batch),
ip AS (SELECT AVG(s) AS iptg FROM (SELECT batch_id, SUM(cost) AS s FROM material_consumption WHERE stage='induction' GROUP BY batch_id) x)
SELECT 'Yeast lot' AS cause, ROUND(e_ye,1) AS failures_avoided, ROUND(e_ye*c_lo,0) AS inr_saved FROM ex, c
UNION ALL SELECT 'Enterokinase lot', ROUND(e_ek,1), ROUND(e_ek*c_lp,0) FROM ex, c
UNION ALL SELECT 'DO drift', ROUND(e_dr,1), ROUND(e_dr*c_om,0) FROM ex, c
UNION ALL SELECT 'Contamination', ROUND(e_ct,1), ROUND(e_ct*c_ct,0) FROM ex, c
UNION ALL SELECT 'Early warning (incremental)', 0, ROUND(((ex.lo-ex.e_ye)+(ex.om-ex.e_dr))*ew.sens*ip.iptg,0) FROM ex, ew, ip
UNION ALL SELECT 'Induction', 3, ROUND(3*c_hy,0) FROM c;
