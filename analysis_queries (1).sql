use bioprocess_analytics;

-- =====================================================================
-- Q1. How big is the problem? Which failure categories and stages lose the most batches and money?
-- =====================================================================
select failure_category,
       failed_stage,
       count(*)                                                    as batches,
       round(100 * count(*) / sum(count(*)) over (), 1)            as pct_of_failures,
       round(sum(total_cost) / 100000, 2)                          as material_cost_lakh
from batches
where final_outcome = 'rejected'
group by failure_category, failed_stage
order by batches desc;

-- =====================================================================
-- Q2. Is the failure rate getting worse over time, and in which months did it spike?
-- =====================================================================
select date_format(start_ts, '%Y-%m')                              as month,
       count(*)                                                    as batches,
       sum(final_outcome = 'rejected')                             as rejected,
       round(100 * avg(final_outcome = 'rejected'), 1)             as fail_pct
from batches
group by date_format(start_ts, '%Y-%m')
order by month;

-- =====================================================================
-- Q3. Do some fermenters fail more than their twin? (fermentation-stage failures only)
-- =====================================================================
select r.stage,
       r.equipment_id,
       count(distinct r.batch_id)                                                          as batches,
       sum(b.failure_category in ('LOW_OD','OD_SETPOINT_MISMATCH','CONTAMINATION'))        as fermentation_failures,
       round(100 * avg(b.failure_category in ('LOW_OD','OD_SETPOINT_MISMATCH','CONTAMINATION')), 1) as fail_pct
from fermentation_runs r
join batches b on b.batch_id = r.batch_id
group by r.stage, r.equipment_id
order by r.stage, r.equipment_id;

-- =====================================================================
-- Q4. Does shift or operator matter? (failure rate by shift, then by operator)
-- =====================================================================
select b.shift_id,
       o.operator_name,
       count(*)                                                    as batches,
       sum(b.final_outcome = 'rejected')                           as rejected,
       round(100 * avg(b.final_outcome = 'rejected'), 1)           as fail_pct,
       sum(b.failure_category = 'CONTAMINATION')                   as contaminated,
       sum(b.failure_category = 'LOW_HARVEST_YIELD')               as low_harvest
from batches b
join operators o on o.operator_id = b.operator_id
group by b.shift_id, o.operator_name
order by b.shift_id, fail_pct desc;

-- =====================================================================
-- Q5. Is dissolved oxygen drifting on any production fermenter? (monthly DO, hour 16 onward)
-- =====================================================================
select date_format(r.start_ts, '%Y-%m')                            as month,
       r.equipment_id,
       count(distinct r.run_id)                                    as runs,
       round(avg(p.do_pct), 1)                                     as avg_do_pct,
       sum(p.do_pct < 30)                                          as readings_below_30
from fermentation_runs r
join process_data p on p.run_id = r.run_id
where r.stage = 'prod_500L' and p.hour_mark >= 16
group by date_format(r.start_ts, '%Y-%m'), r.equipment_id
order by month, r.equipment_id;

-- =====================================================================
-- Q6. Does overdue preventive maintenance explain OD/setpoint failures? (days since last PM at batch time)
-- =====================================================================
with prod as (
    select r.batch_id, r.equipment_id,
           datediff(date(r.start_ts),
                    (select max(m.pm_date) from maintenance m
                     where m.equipment_id = r.equipment_id
                       and m.pm_type = 'preventive'
                       and m.pm_date <= date(r.start_ts))) as days_since_pm
    from fermentation_runs r
    where r.stage = 'prod_500L'
)
select case when days_since_pm <= 90  then '1) 0-90 days'
            when days_since_pm <= 120 then '2) 91-120 days'
            else '3) over 120 days' end                            as pm_age_band,
       count(*)                                                    as batches,
       sum(b.failure_category = 'OD_SETPOINT_MISMATCH')            as od_setpoint_failures,
       round(100 * avg(b.failure_category = 'OD_SETPOINT_MISMATCH'), 1) as pct
from prod
join batches b on b.batch_id = prod.batch_id
group by pm_age_band
order by pm_age_band;

-- =====================================================================
-- Q7. Is a specific yeast extract lot or supplier behind the low-OD batches?
-- =====================================================================
select l.lot_id, s.supplier_name, l.received_date, l.assay_value,
       count(distinct c.batch_id)                                  as batches,
       sum(b.failure_category = 'LOW_OD')                          as low_od_batches,
       round(100 * avg(b.failure_category = 'LOW_OD'), 1)          as low_od_pct
from material_consumption c
join material_lots l on l.lot_id = c.lot_id
join materials m     on m.material_id = l.material_id
join suppliers s     on s.supplier_id = l.supplier_id
join batches b       on b.batch_id = c.batch_id
where m.material_name = 'Yeast extract' and c.stage = 'prod_500L'
group by l.lot_id, s.supplier_name, l.received_date, l.assay_value
order by l.received_date;

-- =====================================================================
-- Q8. Does enzyme (enterokinase) lot activity drive cleavage conversion and downstream purity failures?
-- =====================================================================
select cl.enterokinase_lot_id,
       l.assay_value                                               as lot_assay,
       count(*)                                                    as batches,
       round(avg(cl.conversion_pct), 1)                            as avg_conversion_pct,
       sum(cl.conversion_pct < 90)                                 as below_90_pct,
       sum(b.failure_category = 'LOW_PURITY')                      as low_purity_batches
from cleavage cl
join material_lots l on l.lot_id = cl.enterokinase_lot_id
join batches b       on b.batch_id = cl.batch_id
group by cl.enterokinase_lot_id, l.assay_value, l.received_date
order by l.received_date;

-- =====================================================================
-- Q9. Does IEX resin ageing (cycle number) reduce purity and recovery? Where is the cut-off?
-- =====================================================================
select case when resin_cycle_no <= 50 then '1) cycles 1-50'
            when resin_cycle_no <= 75 then '2) cycles 51-75'
            else '3) cycles 76-90' end                             as resin_age,
       count(*)                                                    as runs,
       round(avg(purity_pct), 2)                                   as avg_iex_purity,
       round(avg(recovery_pct), 1)                                 as avg_recovery,
       round(avg(hcp_ppm), 0)                                      as avg_hcp_ppm
from chromatography
where step = 'IEX'
group by resin_age
order by resin_age;

-- =====================================================================
-- Q10a. Is contamination concentrated on one 100 L fermenter, and does shift add to it?
-- =====================================================================
select r.equipment_id                                              as seed_100l_fermenter,
       b.shift_id,
       count(*)                                                    as batches,
       sum(b.failure_category = 'CONTAMINATION')                   as contaminated,
       round(100 * avg(b.failure_category = 'CONTAMINATION'), 1)   as contamination_pct
from fermentation_runs r
join batches b on b.batch_id = r.batch_id
where r.stage = 'seed_100L'
group by r.equipment_id, b.shift_id
order by r.equipment_id, b.shift_id;

-- Q10b. Can OD alone detect contamination? (hour-30 OD of clean vs contaminated production runs, against the spec max)
select ct.result,
       count(*)                                                    as runs,
       round(avg(ct.od_at_test), 2)                                as avg_od_at_30h,
       sum(ct.od_at_test > s.max_od)                               as above_spec_max
from contamination_tests ct
join fermentation_runs r on r.run_id = ct.run_id
join od_spec s           on s.stage = r.stage and s.hour_mark = ct.hour_mark
where r.stage = 'prod_500L' and ct.hour_mark = 30 and ct.test_type = 'gram_stain'
group by ct.result;

-- =====================================================================
-- Q11. Could we have caught fermentation failures early? (OD at hour 16 below spec minimum)
-- =====================================================================
with early as (
    select r.batch_id,
           max(o.od600 < s.min_od) as od16_below_spec
    from fermentation_runs r
    join od_readings o on o.run_id = r.run_id
    join od_spec s     on s.stage = r.stage and s.hour_mark = o.hour_mark
    where r.stage = 'prod_500L' and o.hour_mark = 16
    group by r.batch_id
)
select e.od16_below_spec,
       count(*)                                                                    as batches,
       sum(b.failure_category in ('LOW_OD','OD_SETPOINT_MISMATCH'))                as od_related_failures,
       round(100 * avg(b.failure_category in ('LOW_OD','OD_SETPOINT_MISMATCH')), 1) as failure_pct,
       round(100 * sum(b.failure_category in ('LOW_OD','OD_SETPOINT_MISMATCH'))
             / sum(sum(b.failure_category in ('LOW_OD','OD_SETPOINT_MISMATCH'))) over (), 1) as pct_of_all_od_failures
from early e
join batches b on b.batch_id = e.batch_id
group by e.od16_below_spec;

-- =====================================================================
-- Q12. What is it worth? Material cost lost per failure category and the saving if the top causes are cut by 60%
-- =====================================================================
with loss as (
    select failure_category, count(*) as batches, sum(total_cost) as cost
    from batches
    where final_outcome = 'rejected'
    group by failure_category
)
select failure_category,
       batches,
       round(cost / 100000, 2)                                     as cost_lakh,
       round(100 * cost / sum(cost) over (), 1)                    as pct_of_loss,
       round(100 * sum(cost) over (order by cost desc) / sum(cost) over (), 1) as cumulative_pct,
       round(0.6 * cost / 100000, 2)                               as saving_at_60pct_cut_lakh
from loss
order by cost desc;

-- =====================================================================
-- q13. how much of the loss is explained by the two flagged lots? (distinct batches, no double counting)
-- =====================================================================
with exposed as (
    select distinct batch_id, 'YE-2509-4 (yeast extract)' as lot, 'LOW_OD' as target_failure
    from material_consumption
    where lot_id = 'YE-2509-4' and stage = 'prod_500L'
    union all
    select distinct batch_id, 'ENT-2602-5 (enterokinase)', 'LOW_PURITY'
    from cleavage
    where enterokinase_lot_id = 'ENT-2602-5'
)
select e.lot,
       count(*)                                                              as exposed_batches,
       sum(b.final_outcome = 'rejected')                                     as rejected,
       sum(b.failure_category = e.target_failure)                            as attributable_failures,
       round(100 * avg(b.failure_category = e.target_failure), 1)            as attributable_pct_of_exposed,
       round(sum(case when b.failure_category = e.target_failure then b.total_cost else 0 end) / 100000, 2) as attributable_loss_lakh,
       round(100 * sum(case when b.failure_category = e.target_failure then b.total_cost else 0 end)
             / (select sum(total_cost) from batches where final_outcome = 'rejected'), 1)                   as pct_of_total_loss
from exposed e
join batches b on b.batch_id = e.batch_id
group by e.lot
order by attributable_loss_lakh desc;

-- =====================================================================
-- q14. batches exposed to a flagged lot vs the rest: reject rate and yield of the batches that still passed
-- =====================================================================
with exposed as (
    select batch_id from material_consumption where lot_id = 'YE-2509-4' and stage = 'prod_500L'
    union
    select batch_id from cleavage where enterokinase_lot_id = 'ENT-2602-5'
)
select case when e.batch_id is not null then 'exposed to a flagged lot' else 'not exposed' end as grp,
       count(*)                                                              as batches,
       sum(b.final_outcome = 'rejected')                                     as rejected,
       round(100 * avg(b.final_outcome = 'rejected'), 1)                     as reject_pct,
       round(avg(case when b.final_outcome = 'released' then a.api_yield_g end), 1) as avg_released_yield_g
from batches b
left join exposed e     on e.batch_id = b.batch_id
left join api_release a on a.batch_id = b.batch_id
group by case when e.batch_id is not null then 'exposed to a flagged lot' else 'not exposed' end
order by grp;

-- =====================================================================
-- q15. how good is the od early-warning rule? (od below spec minimum at hour 12 / 16 / 24, production fermenter)
-- =====================================================================
with flags as (
    select r.batch_id, o.hour_mark,
           max(o.od600 < s.min_od) as below_spec
    from fermentation_runs r
    join od_readings o on o.run_id = r.run_id
    join od_spec s     on s.stage = r.stage and s.hour_mark = o.hour_mark
    where r.stage = 'prod_500L' and o.hour_mark in (12, 16, 24)
    group by r.batch_id, o.hour_mark
),
labelled as (
    select f.hour_mark, f.below_spec,
           (b.failure_category in ('LOW_OD', 'OD_SETPOINT_MISMATCH')) as od_failure
    from flags f
    join batches b on b.batch_id = f.batch_id
)
select hour_mark,
       sum(below_spec = 1 and od_failure = 1)                                         as caught,
       sum(below_spec = 0 and od_failure = 1)                                         as missed,
       sum(below_spec = 1 and od_failure = 0)                                         as false_alarms,
       sum(below_spec = 0 and od_failure = 0)                                         as correct_passes,
       round(100 * sum(below_spec = 1 and od_failure = 1) / nullif(sum(od_failure = 1), 0), 1) as sensitivity_pct,
       round(100 * sum(below_spec = 0 and od_failure = 0) / nullif(sum(od_failure = 0), 0), 1) as specificity_pct,
       sum(below_spec = 1 and od_failure = 1) * (30 - hour_mark)                      as fermenter_hours_freed
from labelled
group by hour_mark
order by hour_mark;

-- =====================================================================
-- q16. is the od-setpoint failure a fermenter problem? (days since last preventive maintenance, by fermenter)
-- =====================================================================
with prod as (
    select r.batch_id, r.equipment_id,
           datediff(date(r.start_ts),
                    (select max(m.pm_date) from maintenance m
                     where m.equipment_id = r.equipment_id
                       and m.pm_type = 'preventive'
                       and m.pm_date <= date(r.start_ts))) as days_since_pm
    from fermentation_runs r
    where r.stage = 'prod_500L'
)
select p.equipment_id,
       case when p.days_since_pm <= 90  then '1) 0-90 days'
            when p.days_since_pm <= 120 then '2) 91-120 days'
            else '3) over 120 days' end                                     as pm_age_band,
       count(*)                                                             as batches,
       sum(b.failure_category = 'OD_SETPOINT_MISMATCH')                     as od_setpoint_failures,
       round(100 * avg(b.failure_category = 'OD_SETPOINT_MISMATCH'), 1)     as pct
from prod p
join batches b on b.batch_id = p.batch_id
group by p.equipment_id,
         case when p.days_since_pm <= 90  then '1) 0-90 days'
              when p.days_since_pm <= 120 then '2) 91-120 days'
              else '3) over 120 days' end
order by p.equipment_id, pm_age_band;

-- =====================================================================
-- q17. does shift matter once the two flagged lots are removed? (stats test in analysis_stats.py)
-- =====================================================================
with exposed as (
    select batch_id from material_consumption where lot_id = 'YE-2509-4' and stage = 'prod_500L'
    union
    select batch_id from cleavage where enterokinase_lot_id = 'ENT-2602-5'
)
select b.shift_id,
       count(*)                                           as batches,
       sum(b.final_outcome = 'rejected')                  as rejected,
       round(100 * avg(b.final_outcome = 'rejected'), 1)  as fail_pct
from batches b
where b.batch_id not in (select batch_id from exposed)
group by b.shift_id
order by b.shift_id;

-- =====================================================================
-- q18. is the working cell bank a cause, or is it just the lots? (cell bank x lot exposure)
-- =====================================================================
with exposed as (
    select batch_id from material_consumption where lot_id = 'YE-2509-4' and stage = 'prod_500L'
    union
    select batch_id from cleavage where enterokinase_lot_id = 'ENT-2602-5'
)
select b.wcb_lot,
       case when e.batch_id is not null then 'exposed to flagged lot' else 'not exposed' end as lot_exposure,
       count(*)                                           as batches,
       sum(b.final_outcome = 'rejected')                  as rejected,
       round(100 * avg(b.final_outcome = 'rejected'), 1)  as reject_pct
from batches b
left join exposed e on e.batch_id = b.batch_id
group by b.wcb_lot, case when e.batch_id is not null then 'exposed to flagged lot' else 'not exposed' end
order by b.wcb_lot, lot_exposure;

-- q18b. cell bank failure rate once the explained failures are set aside
-- (batches exposed to a flagged lot are dropped, and so are od-setpoint failures on fermenter 02)
with exposed as (
    select batch_id from material_consumption where lot_id = 'YE-2509-4' and stage = 'prod_500L'
    union
    select batch_id from cleavage where enterokinase_lot_id = 'ENT-2602-5'
)
select b.wcb_lot,
       count(*)                                           as batches,
       sum(b.final_outcome = 'rejected')                  as rejected,
       round(100 * avg(b.final_outcome = 'rejected'), 1)  as reject_pct
from batches b
join fermentation_runs r on r.batch_id = b.batch_id and r.stage = 'prod_500L'
where b.batch_id not in (select batch_id from exposed)
  and not (r.equipment_id = 'FERM-500L-02' and b.failure_category = 'OD_SETPOINT_MISMATCH')
group by b.wcb_lot
order by b.wcb_lot;

-- =====================================================================
-- q19. what do deviation investigations point to? (top root causes, with severity and batches lost)
-- =====================================================================
select d.root_cause,
       count(*)                                                          as deviations,
       count(distinct d.batch_id)                                        as batches,
       sum(d.severity = 'critical')                                      as critical,
       sum(d.severity = 'major')                                         as major,
       count(distinct case when b.final_outcome = 'rejected' then d.batch_id end) as rejected_batches
from deviations d
join batches b on b.batch_id = d.batch_id
group by d.root_cause
order by deviations desc
limit 12;

-- =====================================================================
-- q20. how fast are deviations closed? (days to close by severity)
-- =====================================================================
select severity,
       count(*)                                           as deviations,
       sum(closed_date is null)                           as still_open,
       round(avg(datediff(closed_date, opened_date)), 1)  as avg_days_to_close,
       max(datediff(closed_date, opened_date))            as max_days_to_close
from deviations
group by severity
order by field(severity, 'critical', 'major', 'minor');

-- =====================================================================
-- q21. where is equipment time lost? (downtime by reason)
-- =====================================================================
select reason,
       count(*)                                                       as events,
       round(sum(timestampdiff(hour, start_ts, end_ts)), 0)           as downtime_hours,
       round(avg(timestampdiff(hour, start_ts, end_ts)), 1)           as avg_hours_per_event,
       round(100 * sum(timestampdiff(hour, start_ts, end_ts))
             / sum(sum(timestampdiff(hour, start_ts, end_ts))) over (), 1) as pct_of_downtime
from downtime
where end_ts is not null
group by reason
order by downtime_hours desc;

-- =====================================================================
-- q22. does output drop even in batches that pass? (monthly first-pass yield and released-batch api yield)
-- =====================================================================
select date_format(b.start_ts, '%Y-%m')                                       as month,
       count(*)                                                               as batches,
       round(100 * avg(b.final_outcome = 'released'), 1)                      as first_pass_pct,
       round(avg(case when b.final_outcome = 'released' then a.api_yield_g end), 1) as avg_released_yield_g
from batches b
left join api_release a on a.batch_id = b.batch_id
group by date_format(b.start_ts, '%Y-%m')
order by month;

-- =====================================================================
-- q23. were low-assay lots stopped at goods-in? (every lot below 95% assay, its qc decision and what it did to batches)
-- =====================================================================
select m.material_name,
       l.lot_id,
       s.supplier_name,
       s.approval_status                                                          as supplier_status,
       l.assay_value,
       l.qc_status,
       count(distinct c.batch_id)                                                 as batches_exposed,
       count(distinct case when b.final_outcome = 'rejected' then c.batch_id end) as rejected_batches
from material_lots l
join materials m                 on m.material_id = l.material_id
join suppliers s                 on s.supplier_id = l.supplier_id
left join material_consumption c on c.lot_id = l.lot_id
left join batches b              on b.batch_id = c.batch_id
where l.assay_value < 95
group by m.material_name, l.lot_id, s.supplier_name, s.approval_status, l.assay_value, l.qc_status
order by l.assay_value;

-- =====================================================================
-- q24. where does resin ageing start to hurt? (iex cycles in bands of 10)
-- =====================================================================
select floor((resin_cycle_no - 1) / 10) * 10 + 1                   as cycle_from,
       floor((resin_cycle_no - 1) / 10) * 10 + 10                  as cycle_to,
       count(*)                                                    as runs,
       round(avg(purity_pct), 2)                                   as avg_purity,
       round(avg(recovery_pct), 1)                                 as avg_recovery,
       round(avg(hcp_ppm), 0)                                      as avg_hcp_ppm
from chromatography
where step = 'IEX'
group by floor((resin_cycle_no - 1) / 10)
order by cycle_from;

-- =====================================================================
-- q25. would a post-cleavage conversion gate work? (hold if conversion is below a threshold)
-- =====================================================================
with thresholds as (
    select 88 as thr union all select 90 union all select 92 union all select 95
),
scored as (
    select cl.batch_id, cl.conversion_pct,
           (b.failure_category = 'LOW_PURITY') as low_purity
    from cleavage cl
    join batches b on b.batch_id = cl.batch_id
)
select t.thr                                                                   as hold_if_conversion_below,
       sum(s.conversion_pct < t.thr)                                           as batches_held,
       round(100 * avg(s.conversion_pct < t.thr), 1)                           as pct_of_batches_held,
       sum(s.conversion_pct < t.thr and s.low_purity = 1)                      as low_purity_caught,
       sum(s.low_purity = 1)                                                   as total_low_purity,
       round(100 * sum(s.conversion_pct < t.thr and s.low_purity = 1) / nullif(sum(s.low_purity = 1), 0), 1) as sensitivity_pct,
       round(100 * sum(s.conversion_pct < t.thr and s.low_purity = 1) / nullif(sum(s.conversion_pct < t.thr), 0), 1) as precision_pct
from thresholds t
cross join scored s
group by t.thr
order by t.thr;

-- =====================================================================
-- q26. non-overlapping savings: loss by category and the part explained by three drivers
--      (yeast extract lot, enterokinase lot, od-setpoint failures on fermenter 02)
-- =====================================================================
with tagged as (
    select b.batch_id, b.failure_category, b.total_cost,
           case
             when b.failure_category = 'LOW_OD'
              and exists (select 1 from material_consumption c
                          where c.batch_id = b.batch_id and c.lot_id = 'YE-2509-4' and c.stage = 'prod_500L')
                  then 'yeast extract lot YE-2509-4'
             when b.failure_category = 'LOW_PURITY'
              and exists (select 1 from cleavage cl
                          where cl.batch_id = b.batch_id and cl.enterokinase_lot_id = 'ENT-2602-5')
                  then 'enterokinase lot ENT-2602-5'
             when b.failure_category = 'OD_SETPOINT_MISMATCH'
              and exists (select 1 from fermentation_runs r
                          where r.batch_id = b.batch_id and r.stage = 'prod_500L' and r.equipment_id = 'FERM-500L-02')
                  then 'fermenter FERM-500L-02 setpoint drift'
             else 'not explained' end as driver
    from batches b
    where b.final_outcome = 'rejected'
)
select driver,
       count(*)                                                              as failed_batches,
       round(sum(total_cost) / 100000, 2)                                    as loss_lakh,
       round(100 * sum(total_cost) / sum(sum(total_cost)) over (), 1)        as pct_of_total_loss
from tagged
group by driver
order by loss_lakh desc;

-- =====================================================================
-- q27. is contamination seasonal? (failures by month and stage)
-- =====================================================================
select date_format(start_ts, '%Y-%m')   as month,
       failed_stage,
       count(*)                         as contamination_failures
from batches
where failure_category = 'CONTAMINATION'
group by date_format(start_ts, '%Y-%m'), failed_stage
order by month;
