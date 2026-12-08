# Polymer-Injection-Molding-Manufacturing-Analytics

![Python](https://img.shields.io/badge/Python-3.10%2B-blue?logo=python&logoColor=white)
![MySQL](https://img.shields.io/badge/MySQL-8.0%2B-4479A1?logo=mysql&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-DAX%20%7C%20Star%20Schema-F2C811?logo=powerbi&logoColor=black)
![Domain](https://img.shields.io/badge/Domain-Polymer%20Manufacturing%20%26%20OEE-1B9E77)

An end-to-end Manufacturing Analytics portfolio project combining **Polymer Engineering domain physics** with **Production Data Analytics**. Using 24 months of realistic MES-style injection molding data (6 presses, 3 shifts, 5 polymer grades, 8 multi-cavity molds, INR ₹ industrial benchmarks), this pipeline audits raw SCADA/MES quality issues, loads a normalized **Constellation Star Schema** into MySQL, solves 9 advanced manufacturing SQL problems, and delivers a **3-page interactive Power BI Executive Dashboard** uncovering **₹ 45.72 Lakhs/year** in actionable cost savings.

## 📌 Business Problem & Objectives
Mid-sized polymer injection molding plants routinely struggle to bridge shop-floor telemetry with P&L impact—especially when production output, defect logs, and downtime events live in disconnected systems. This project answers five core plant leadership questions:
1. **Production Efficiency (OEE):** Where are Availability, Performance, and Quality losses preventing presses from hitting the 80% world-class OEE benchmark?
2. **Defect & Scrap Economics:** Which defects drive the largest **net INR loss** after accounting for polymer-specific regrind salvage rules?
3. **Reliability Engineering:** Which presses drive unplanned downtime Pareto losses, and what are their exact **MTBF** and **MTTR**?
4. **Root-Cause Isolation:** How do we separate **machine decay**, **tooling wear**, **operator shift discipline**, and **environmental/resin moisture** statistically?
5. **Unit Economics (INR):** What is the true all-in **Cost per Good Unit (₹)** across Hydraulic, Hybrid, and All-Electric presses (Net Resin + Indian ToD Energy + Labor + Overhead)?

## 🏗️ End-to-End Architecture & Repository Structure

```text
polymer-injection-molding-analytics/
├── data/
│   ├── raw/                        # 10 raw MES CSVs (~2.5% injected SCADA/handover messiness)
│   └── cleaned/                    # 10 validated Star Schema CSVs + data_cleaning_audit_log.csv
├── scripts/
│   ├── 01_generate_molding_data.py # Synthetic MES generator (5 anomalies + INR cost benchmarks)
│   ├── 02_data_cleaning.py         # Physics-based cleaning, reconciliation & FK integrity checks
│   ├── 03_eda_and_visuals.py       # Hypothesis testing (Mann-Whitney U, Spearman) & 300-DPI charts
│   └── 04_load_to_mysql.py         # Explicit MySQL DDL (PKs, FKs, Indexes) & SQLAlchemy load
├── sql/
│   ├── 05_business_queries.sql     # 9 advanced manufacturing SQL queries (CTEs, Windows, Pareto)
│   ├── 06_powerbi_views.sql        # 3 fan-out-safe Power BI Semantic Layer Views
│   └── 07_executive_roi_summary.sql# Conservative annualized INR ROI extractor
├── powerbi/
    └── Polymer_Molding_MES_Dashboard.pbix
```

## ⭐ Normalized MES Constellation Star Schema (MySQL)
To prevent fan-out double-counting across different operational grains, the warehouse separates 3 Fact Tables linked exclusively through 7 Conformed Dimensions (18 single-direction 1:* relationships in Power BI):

| Table Type | Tables | Grain / Analytical Role |
| :--- | :--- | :--- |
| **Fact Tables (3)** | `runs`, `defects`, `downtime` | Shift-run output & telemetry · Granular defect scrap & regrind · Timestamped downtime incidents |
| **Dimensions (7)** | `dim_date`, `dim_machines`, `dim_shifts`, `dim_polymers`, `dim_molds`, `dim_defect_codes`, `dim_dt_codes` | Indian seasonal calendar · Press specs & overhead · ToD power & labor rates · Hygroscopic limits & ₹/kg · Cavity/cycle specs |


## 🔍 Key Analytical Findings & Quantified Business Impact
| # | Operational Finding | Diagnostic Evidence | Conservative Savings (₹/Yr) |
| :--- | :--- | :--- | :--- |
| 1 | **IMM-03 Overdue PM Decay** | Dynamic SQL `MAX() OVER()` PM tracking shows scrap and cycle slowdown surge sharply after Day 10–14 post-PM alongside Hydraulic Leak breakdowns. | **₹ 3.45 Lakhs** |
| 2 | **Monsoon Moisture → Splay Crisis** | Hygroscopic `PA66-GF30` & `PC` moisture breaches drove a 4–6× jump in **non-regrindable** Splay (Spearman *r* = [0.XX]), while PP/HDPE remained flat. | **₹ 7.86 Lakhs** |
| 3 | **Night-Shift Cooling Cuts & SMED Drag** | Shift C ran faster cycles (`CT Ratio < 1.00`) causing a +2.3% Warping/Sink Mark penalty, while Mold Changeovers averaged **+32% over standard**. | **₹ 9.69 Lakhs** |
| 4 | **MOLD-04 Parting-Line Tooling Wear** | Monthly 3-month rolling Flash % climbed linearly across H2 2025 on **every press** running `MOLD-04` (Hydraulic & Electric), isolating tooling wear from press health. | **₹ 3.01 Lakhs** |
| 5 | **Hydraulic vs. All-Electric Unit-Cost Gap** | Hydraulic presses consumed ~0.88 kWh/kg vs. ~0.48 kWh/kg on All-Electric presses; shifting 35% of shared-mold volume unlocks immediate unit-cost savings. | **₹ 21.71 Lakhs** |


## 📊 3-Page Interactive Power BI Executive Dashboard
Connected directly to MySQL Semantic Views (vw_fact_*) in Import Mode with custom DAX measures for Weighted OEE, Dynamic 80/20 Pareto Curves, Fan-Out-Safe MTBF/MTTR, MoM OEE Variance, and Net INR Cost per Good Unit (excluding regrind double-counting):

Page 1 — Executive Plant Overview & OEE Command Center: Weighted OEE scorecard, 24-month trend vs. 65%/80% benchmarks, OEE vs. kWh/kg press scatter plot, and INR cost-pillar breakdown by part.
![Page 1](https://github.com/adityakamat-99/Polymer-Injection-Molding-Manufacturing-Analytics/blob/main/Power%20BI/Executive%20Plant%20Overview%20%26%20OEE.png)

Page 2 — Quality Engineering & Root-Cause Diagnostics: Dynamic Net Scrap Cost Pareto, Monsoon Splay matrix by polymer, MOLD-04 Flash wear trend with custom cross-press hover tooltip, and Shift C cycle-cheating combo chart.
![Page 2](https://github.com/adityakamat-99/Polymer-Injection-Molding-Manufacturing-Analytics/blob/main/Power%20BI/Quality%20Engineering%2C%20Defect%20%26%20Root-Cause%20Diagnostics.png)

Page 3 — Maintenance Reliability, Downtime & Unit Cost Optimization: MTBF/MTTR reliability cards, Planned vs. Unplanned Downtime Pareto, IMM-03 Days-Since-PM decay curve, Shift SMED overruns, and Hydraulic vs. All-Electric ₹/Good Unit comparison matrix.
![Page 3](https://github.com/adityakamat-99/Polymer-Injection-Molding-Manufacturing-Analytics/blob/main/Power%20BI/Maintenance%20Reliability%20%26%20Downtime.png)

## 📄 Executive Deliverable
Read the full 1-page business case and 90-day implementation roadmap:
![Executive Recommendation Summary (PDF)](https://github.com/adityakamat-99/Polymer-Injection-Molding-Manufacturing-Analytics/blob/main/Summary/Executive%20Business%20Recommedation%20Summary.pdf)
