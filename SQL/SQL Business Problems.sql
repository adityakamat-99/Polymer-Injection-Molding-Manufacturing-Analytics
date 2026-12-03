/*
QUESTION 1
How does each injection molding press perform on Availability, Performance,
Quality, and overall OEE over the 24-month period, and how do presses rank
against typical (65%) and world-class (80%) molding benchmarks?
*/
with machine_totals as (
select
	m.machine_id,
    m.machine_name,
    m.press_type,
    m.clamping_force_tons,
    sum(r.planned_production_min) as total_planned_min,
    sum(r.actual_runtime_min) as total_runtime,
    sum((r.ideal_cycle_time_sec*r.total_shots)/60.0) as total_ideal_runtime,
    sum(r.total_units_produced) as total_units,
    sum(r.good_units) as total_good_units,
    sum(r.energy_kwh) as total_energy_kwh,
    sum(r.resin_consumed_kg) as total_resin_kg
from runs as r
inner join dim_machines as m
on r.machine_id = m.machine_id
group by
	 m.machine_id,
    m.machine_name,
    m.press_type,
    m.clamping_force_tons
),
machine_perf as (
select
	machine_id,
    machine_name,
    press_type,
    clamping_force_tons,
    (total_runtime/total_planned_min) as availability,
    (total_ideal_runtime/total_runtime) as performance,
    (total_good_units/total_units) as quality,
    (total_energy_kwh/total_resin_kg) as sec_kwh_per_kg
from machine_totals
)
select
	rank() over(order by (availability*performance*quality) desc) as performace_rank,
	machine_id,
    machine_name,
    press_type,
    round(availability*100,2) as availability,
    round(performance*100,2) as performance,
    round(quality*100,2) as quality,
    round(sec_kwh_per_kg,2) as availability,
    round(availability*performance*quality * 100,2) as performance_index,
    case
		when (availability*performance*quality) >= 0.80 then "World Class (>= 80 %)"
        when (availability*performance*quality) >= 0.65 then "Normal (65-79 %)"
        else "Below Average (<= 60 %)"
	end as Benchmark_tier
from machine_perf;



/*
QUESTION 2
Which downtime reasons account for 80% of total lost machine hours across
the plant, and how much of that loss is unplanned breakdown vs. planned?
*/

with downtime_total as (
select
	c.downtime_code_id,
    c.downtime_reason,
    c.downtime_type,
    count(*) as total_incidents,
    round(sum(d.downtime_min)/60,1) as lost_hours,
    round(avg(d.downtime_min),1) as avg_downtime_duration
from downtime as d
inner join dim_dt_codes as c
on d.downtime_code_id = c.downtime_code_id
group by
	c.downtime_code_id,
    c.downtime_reason,
    c.downtime_type
)
select
	downtime_code_id,
    downtime_reason,
    downtime_type,
    total_incidents,
    lost_hours,
    avg_downtime_duration,
    round(lost_hours *100 / sum(lost_hours) over(),2) as pct_of_total,
    round(
		sum(lost_hours) over ( order by lost_hours desc rows between unbounded preceding and current row) * 100 / sum(lost_hours)over () ,2
        ) as cummulative_pct
from downtime_total
order by
	lost_hours desc;
    
/*
QUESTION 3
What are the Mean Time Between Failures (MTBF in operating hours) and Mean
Time To Repair (MTTR in minutes) for each press?
*/
with runtime_by_machine as(
select
	machine_id,
    round(sum(actual_runtime_min)/60,1) as total_operation_hours
from runs
group by
	machine_id
),
breakdowns_by_machine as (
select
	d.machine_id,
    count(*) as unplanned_failure_count,
    sum(d.downtime_min) as total_repair_min
from downtime as d
inner join dim_dt_codes as dc
on dc.downtime_code_id = d.downtime_code_id
where dc.downtime_type = 'Unplanned'
group by
	d.machine_id
)
select
	m.machine_id,
    m.machine_name,
    m.press_type,
    m.install_year,
    r.total_operation_hours,
    b.unplanned_failure_count,
    round(r.total_operation_hours / b.unplanned_failure_count, 1) as Operating_hours_to_failure_count,
    round(b.total_repair_min / b.unplanned_failure_count, 1) as Repair_Mins_to_failure_count
from dim_machines as m
inner join runtime_by_machine as r
on m.machine_id = r.machine_id
inner join breakdowns_by_machine as b
on m.machine_id = b.machine_id
order by
	Operating_hours_to_failure_count asc;
    
    
/*
QUESTION 4
How do IMM-03's scrap rate, cycle time, and net INR scrap cost degrade as
days since its last Planned PM exceed the 14-day specification?
*/
with pm_events as(
select distinct
	dt.run_id,
    d.full_date as pm_date
from downtime as dt
inner join dim_date as d
on d.date_key = dt.date_key
where
	dt.machine_id = 'IMM-03'
    and
    dt.downtime_code_id = 'DT-03'
),
run_net_scrap as (
select
	d.run_id,
    sum(
		d.scrap_weight_kg*p.resin_cost_per_kg_inr*
		case when dc.regrindable_flag = 1 then (1- p.regrind_salvage_pct) else 1 end
        ) as net_scrap_cost
from defects as d
inner join dim_polymers as p 
on d.polymer_id = p.polymer_id
inner join dim_defects as dc
on dc.defect_code_id = d.defect_code_id
where d.machine_id = 'IMM-03'
group by
d.run_id
),
imm03_timeline as(
select
	r.run_id,
    d.full_date,
    r.shift_id,
    r.actual_avg_cycle_time_sec,
    r.ideal_cycle_time_sec,
    r.total_units_produced,
    r.rejected_units,
    coalesce(s.net_scrap_cost , 0) as net_scrap_cost,
    max(pm.pm_date) over ( order by d.full_date asc, r.shift_id asc
    rows between unbounded preceding and current row) as last_pm_date
from runs as r
inner join dim_date as d on r.date_key = d.date_key
left join pm_events as pm on r.run_id = pm.run_id
left join run_net_scrap as s on r.run_id = s.run_id
where r.machine_id = 'IMM-03'
),
imm03_bucketed as(
select
	run_id,
    datediff(full_date,last_pm_date) as days_since_pm,
    case
		when datediff(full_date,last_pm_date) <= 10 then 'Healthy'
        when datediff(full_date,last_pm_date) <= 14 then 'Warning'
        else 'Overdue PM'
	end as pm_zone,
    actual_avg_cycle_time_sec / ideal_cycle_time_sec as ct_ratio,
    total_units_produced,
    rejected_units,
    net_scrap_cost
from imm03_timeline
where last_pm_date is not null
)
select
	pm_zone,
    count(*) as shift_runs,
    round(avg(ct_ratio), 3) as avg_cycletime_ratio,
    round(sum(rejected_units)*100/sum(total_units_produced),2) as weight_scrap_pct,
    round(sum(net_scrap_cost) ,2) as total_scrap_inr,
    round(avg(net_scrap_cost) ,2) as avg_scrap_inr
from imm03_bucketed
group by
	pm_zone
order by
	pm_zone;
    
    
/*
QUESTION 5
Which defect modes drive the highest net financial loss in INR after
accounting for regrind salvage rules (e.g., Splay/Burn Marks cannot be reground)?
*/
with defect_financials as(
select
	dc.defect_code_id,
    dc.defect_name,
    dc.defect_category,
    case
		when dc.regrindable_flag = 1 then'Yes' else 'No: Discard' end as Regrindable,
	sum(d.defect_qty) as total_defect_units,
    round(sum(d.scrap_weight_kg),1) as total_scrap_kg,
    round(sum(d.scrap_weight_kg*p.resin_cost_per_kg_inr),0) as gross_scrap_inr,
    round(sum(
		case
			when dc.regrindable_flag = 1
            then d.scrap_weight_kg * p.resin_cost_per_kg_inr*p.regrind_salvage_pct
            else 0
		end
	),0) as regrind_credit_inr
from defects as d
inner join dim_defects as dc on d.defect_code_id = dc.defect_code_id
inner join dim_polymers as p on d.polymer_id = p.polymer_id
group by
	dc.defect_code_id,
    dc.defect_name,
    dc.defect_category,
    dc.regrindable_flag
),
net_ranked as (
select*,
	(gross_scrap_inr - regrind_credit_inr) as net_scrap_loss_inr
from defect_financials
)
select
	defect_code_id,
    defect_name,
    defect_category,
    Regrindable,
    total_defect_units,
    total_scrap_kg,
    gross_scrap_inr,
    regrind_credit_inr,
    net_scrap_loss_inr,
    round(net_scrap_loss_inr * 100 / sum(net_scrap_loss_inr) over(), 2) as pct_loss,
    round(
		sum(net_scrap_loss_inr) 
        over(order by net_scrap_loss_inr desc
        rows between unbounded preceding and current row
        )* 100 /sum(net_scrap_loss_inr) over (), 2
        ) as cummulative_loss_pct
from net_ranked
order by net_scrap_loss_inr desc;


/*
QUESTION 6
For moisture-sensitive engineering resins (PA66-GF30, PC, ABS), how sharply
do Splay rates and non-regrindable scrap costs spike when resin moisture
breaches spec, especially during Monsoon?
*/
with splay_by_run as(
select
	d.run_id,
    sum(d.defect_qty) as splay_units,
    sum(d.scrap_weight_kg * p.resin_cost_per_kg_inr) as splay_loss_inr
from defects as d
inner join dim_polymers as p on d.polymer_id = p.polymer_id
where d.defect_code_id = 'DEF-05'
group by
	d.run_id
),
hygro_runs as (
select
	p.polymer_code,
    d.season,
    case
		when r.resin_moisture_pct > p.max_moisture_pct then 'Breached Spec'
        else 'Within Spec'
	end as moisture_status,
    r.resin_moisture_pct,
    p.max_moisture_pct,
    r.total_units_produced,
    coalesce(sp.splay_units,0) as splay_units,
    coalesce(sp.splay_loss_inr,0) as splay_loss_inr
from runs as r
inner join dim_polymers as p on r.polymer_id = p.polymer_id
inner join dim_date as d on r.date_key = d.date_key
left join splay_by_run as sp on sp.run_id = r.run_id
where p.is_hygroscopic = 1
)
select
	polymer_code,
    season,
    moisture_status,
    count(*) as run_count,
    round(avg(resin_moisture_pct),4) as avg_moisture_pct,
    max(max_moisture_pct) as spec_limit_pct,
    round(sum(splay_units)*100/sum(total_units_produced),2) as weighted_splay_pct,
    round(sum(splay_loss_inr),0) as total_splay_loss
from hygro_runs
group by
	polymer_code,
    season,
    moisture_status
order by
	polymer_code,
    season,
    moisture_status;
    
    
    
/*
QUESTION 7
Is Shift C running abnormally fast cycles at the expense of cooling-related
defects (Warping & Sink Marks), and how much extra changeover downtime is
lost on Night Shift compared to standard mold changeover targets?
*/
with thermal_defects as(
select
	run_id,
    sum(defect_qty) as wrap_sink_units
from defects
where defect_code_id in ('DEF-03','DEF-04')
group by
	run_id
),
shift_prod_metrics as(
select
	r.shift_id,
    count(*) as total_runs,
    round(avg(r.actual_avg_cycle_time_sec/r.ideal_cycle_time_sec),3) as avg_ct_ratio,
    round(sum(coalesce(t.wrap_sink_units,0))*100/sum(r.total_units_produced),2) as warp_sink_pct,
    round(sum(r.rejected_units)*100 / sum(r.total_units_produced),2) as overall_scrap_pct
from runs as r
left join thermal_defects as t on r.run_id = t.run_id
group by
	r.shift_id
),
shift_changeovers as (
select
	dt.shift_id,
    count(*) as changeover_count,
    round(avg(dt.downtime_min),1) as avg_actual_co_min,
    round(avg(m.standard_changeover_min),1) as avg_std_co_min,
    round(avg(dt.downtime_min - m.standard_changeover_min),1) as avg_overrun_min,
    round(sum(greatest(0,dt.downtime_min-m.standard_changeover_min))/60 ,1) as excess_co_hours
from downtime as dt
inner join runs as r on r.run_id = dt.run_id
inner join dim_molds as m on r.mold_id = m.mold_id
where dt.downtime_code_id = 'DT-01'
group by
	dt.shift_id
)
select
	s.shift_id,
    s.shift_name,
    s.supervisor_name,
    p.avg_ct_ratio,
    p.warp_sink_pct,
    p.overall_scrap_pct,
    c.changeover_count,
    c.avg_actual_co_min,
    c.avg_std_co_min,
    c.avg_overrun_min,
    c.excess_co_hours
from dim_shifts as s
inner join shift_prod_metrics as p on s.shift_id = p.shift_id
inner join shift_changeovers as c on s.shift_id = c.shift_id
order by
	s.shift_id;
    
/*
QUESTION 7
Show the monthly Flash trend (with a 3-month rolling average) on MOLD-04
and prove whether the H2 2025 surge occurs across ALL presses running that
mold (tooling wear) or only one press (machine fault).
*/
with m4_flash_units as (
select
	run_id,
    sum(defect_qty) as Flash_units
from defects
where mold_id = 'MOLD-04' and
	defect_code_id = 'DEF-02'
group by
	run_id
),
m4_monthly as(
select
	d.year,
    d.month_num,
    date_format(min(d.full_date),'%Y-%m') as year_month_label,
    sum(r.total_units_produced) as total_units,
    sum(coalesce(f.Flash_units,0)) as Flash_units,
    sum(coalesce(f.Flash_units,0))*100/sum(r.total_units_produced) as flash_rate_pct
from runs as r
inner join dim_date as d on r.date_key = d.date_key
left join m4_flash_units as f on r.run_id = f.run_id
where r.mold_id = 'MOLD-04'
group by
	d.year,
    d.month_num
)
select
	year_month_label,
    total_units,
    Flash_units,
    round(flash_rate_pct ,2) as monthly_flash_pct,
    round(
    avg(flash_rate_pct) over(order by year, month_num rows between 2 preceding and current row),2) as rolling_3m_pct
from m4_monthly
order by
	year, month_num;