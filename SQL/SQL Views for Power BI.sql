/*
VIEW 1: vw_fact_production_runs (Grain: 1 row per run_id)
WHY: Pre-computes all 4 INR cost pillars + dynamic Days Since Last PM +
Hygroscopic Moisture Spec Breach flag without losing shift-level grain.
*/

CREATE OR REPLACE VIEW vw_fact_production_runs AS
WITH pm_runs AS (
    -- Distinct runs containing a Planned PM (DT-03) event per machine
    SELECT DISTINCT
        dt.run_id,
        dt.machine_id,
        d.full_date AS pm_date
    FROM downtime AS dt
    INNER JOIN dim_date d ON dt.date_key = d.date_key
    WHERE dt.downtime_code_id = 'DT-03'
),
run_regrind AS (
    -- Pre-aggregate regrind salvage credit per run (prevents fan-out)
    SELECT
        dl.run_id,
        SUM(
            CASE
                WHEN dc.regrindable_flag = 1
                THEN dl.scrap_weight_kg * p.resin_cost_per_kg_inr * p.regrind_salvage_pct
                ELSE 0
            END
        ) AS regrind_credit_inr
    FROM defects AS dl
    INNER JOIN dim_defects dc ON dl.defect_code_id = dc.defect_code_id
    INNER JOIN dim_polymers p      ON dl.polymer_id = p.polymer_id
    GROUP BY dl.run_id
),
base_enriched AS (
    SELECT
        -- Foreign & Primary Keys for Power BI Star Schema relationships
        r.run_id,
        r.date_key,
        r.machine_id,
        r.shift_id,
        r.polymer_id,
        r.mold_id,

        -- Core Time, Volume & Process Telemetry
        r.planned_production_min,
        r.actual_runtime_min,
        r.planned_downtime_min,
        r.unplanned_downtime_min,
        r.ideal_cycle_time_sec,
        r.actual_avg_cycle_time_sec,
        ROUND((r.ideal_cycle_time_sec * r.total_shots) / 60.0, 2) AS ideal_runtime_min,
        r.total_shots,
        r.total_units_produced,
        r.good_units,
        r.rejected_units,
        r.resin_consumed_kg,
        r.energy_kwh,
        r.barrel_temp_c,
        r.mold_temp_c,
        r.resin_moisture_pct,

        -- Process Spec Compliance Flag (Powers Anomaly 2 slicers)
        CASE
            WHEN p.is_hygroscopic = 1 AND r.resin_moisture_pct > p.max_moisture_pct THEN 'Moisture Breach'
            WHEN p.is_hygroscopic = 1 THEN 'Within Spec'
            ELSE 'Non-Hygroscopic'
        END AS moisture_compliance_status,

        -- Dynamic Last PM Date per machine (Powers Anomaly 1 PM decay curves)
        d.full_date,
        m.pm_interval_days,
        MAX(pm.pm_date) OVER (
            PARTITION BY r.machine_id
            ORDER BY d.full_date ASC, r.shift_id ASC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS last_pm_date,

        -- INR Financial Cost Pillars (Zero resin double-counting!)
        ROUND(r.resin_consumed_kg * p.resin_cost_per_kg_inr, 2)             AS gross_resin_cost_inr,
        ROUND(COALESCE(rg.regrind_credit_inr, 0), 2)                        AS regrind_credit_inr,
        ROUND(
            (r.resin_consumed_kg * p.resin_cost_per_kg_inr)
            - COALESCE(rg.regrind_credit_inr, 0),
            2
        ) AS net_resin_cost_inr,
        ROUND(r.energy_kwh * s.energy_rate_inr_per_kwh, 2)                  AS energy_cost_inr,
        ROUND((r.planned_production_min / 60.0) * s.labor_rate_per_hr_inr, 2)    AS labor_cost_inr,
        ROUND((r.planned_production_min / 60.0) * m.hourly_overhead_rate_inr, 2) AS overhead_cost_inr
    FROM runs AS  r
    INNER JOIN dim_date d     ON r.date_key = d.date_key
    INNER JOIN dim_machines m ON r.machine_id = m.machine_id
    INNER JOIN dim_shifts s   ON r.shift_id = s.shift_id
    INNER JOIN dim_polymers p ON r.polymer_id = p.polymer_id
    LEFT JOIN pm_runs pm      ON r.run_id = pm.run_id
    LEFT JOIN run_regrind rg  ON r.run_id = rg.run_id
)
SELECT
    run_id,
    date_key,
    machine_id,
    shift_id,
    polymer_id,
    mold_id,
    planned_production_min,
    actual_runtime_min,
    planned_downtime_min,
    unplanned_downtime_min,
    ideal_cycle_time_sec,
    actual_avg_cycle_time_sec,
    ideal_runtime_min,
    total_shots,
    total_units_produced,
    good_units,
    rejected_units,
    resin_consumed_kg,
    energy_kwh,
    barrel_temp_c,
    mold_temp_c,
    resin_moisture_pct,
    moisture_compliance_status,
    DATEDIFF(full_date, last_pm_date) AS days_since_pm,
    CASE
        WHEN last_pm_date IS NULL THEN 'Pre-Baseline'
        WHEN DATEDIFF(full_date, last_pm_date) <= pm_interval_days THEN 'Within PM Spec'
        ELSE 'Overdue PM'
    END AS pm_compliance_status,
    gross_resin_cost_inr,
    regrind_credit_inr,
    net_resin_cost_inr,
    energy_cost_inr,
    labor_cost_inr,
    overhead_cost_inr,
    ROUND(net_resin_cost_inr + energy_cost_inr + labor_cost_inr + overhead_cost_inr, 2) AS total_mfg_cost_inr
FROM base_enriched;

/*
VIEW 2: vw_fact_defect_logs (Grain: 1 row per defect_log_id)
WHY: Gives Power BI instant access to Gross Scrap, Regrind Credit, and Net
Scrap Cost (INR) for every defect code without slow row-by-row DAX iterators.
*/

CREATE OR REPLACE VIEW vw_fact_defect_logs AS
SELECT
    dl.defect_log_id,
    dl.run_id,
    dl.date_key,
    dl.machine_id,
    dl.shift_id,
    dl.polymer_id,
    dl.mold_id,
    dl.defect_code_id,
    dl.defect_qty,
    dl.scrap_weight_kg,
    ROUND(dl.scrap_weight_kg * p.resin_cost_per_kg_inr, 2) AS gross_scrap_cost_inr,
    ROUND(
        CASE
            WHEN dc.regrindable_flag = 1
            THEN dl.scrap_weight_kg * p.resin_cost_per_kg_inr * p.regrind_salvage_pct
            ELSE 0
        END,
        2
    ) AS regrind_credit_inr,
    ROUND(
        dl.scrap_weight_kg * p.resin_cost_per_kg_inr *
        CASE WHEN dc.regrindable_flag = 1 THEN (1 - p.regrind_salvage_pct) ELSE 1 END,
        2
    ) AS net_scrap_cost_inr
FROM defects AS dl
INNER JOIN dim_polymers p      ON dl.polymer_id = p.polymer_id
INNER JOIN dim_defects dc ON dl.defect_code_id = dc.defect_code_id;


/*
VIEW 3: vw_fact_downtime_events (Grain: 1 row per downtime_id)
WHY: Adds mold-level SMED changeover benchmarks onto Mold Changeover (DT-01)
events so Power BI can chart Shift C changeover overruns effortlessly.
*/

CREATE OR REPLACE VIEW vw_fact_downtime_events AS
SELECT
    dt.downtime_id,
    dt.run_id,
    dt.date_key,
    dt.machine_id,
    dt.shift_id,
    r.mold_id,
    dt.downtime_code_id,
    dc.downtime_type,
    dt.downtime_start_ts,
    dt.downtime_end_ts,
    dt.downtime_min,
    -- Populate standard changeover benchmark only for Mold Changeover events
    CASE
        WHEN dt.downtime_code_id = 'DT-01' THEN m.standard_changeover_min
        ELSE NULL
    END AS standard_changeover_min,
    CASE
        WHEN dt.downtime_code_id = 'DT-01' THEN (dt.downtime_min - m.standard_changeover_min)
        ELSE NULL
    END AS changeover_variance_min
FROM downtime AS dt
INNER JOIN dim_dt_codes dc  ON dt.downtime_code_id = dc.downtime_code_id
INNER JOIN runs AS r ON dt.run_id = r.run_id
INNER JOIN dim_molds m            ON r.mold_id = m.mold_id;