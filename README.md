
# Medicare Claims Analytics (DE-SynPUF): Utilization, Payments, and 30-Day Readmissions

## Executive summary

This project analyzes synthetic Medicare claims to answer three core questions:

1. How is inpatient utilization trending (LOS, volume)?
2. Where do program payments concentrate (by provider, year)?
3. What is the 30-day readmission rate overall and by segment?

It doubles as a data-engineering showcase: **Dockerized Postgres** for reproducibility, **ELT** layered into **staging → typed views → marts**, and a **star schema** feeding a Power BI model. The same patterns scale to real hospital/claims data.

> Dataset: **CMS DE-SynPUF Sample 1** (public, synthetic), years 2008–2010.
> Note: Synthetic; safe for public portfolios. Results are illustrative.


## Key business takeaways (from this dataset)

* Inpatient **LOS** and **payments** differ by year and provider.
* A basic **30-day readmission** metric (index discharge → next admit within 30 days) is feasible and highlights variation by segment.
* The ELT design lets analysts recompute metrics quickly as definitions evolve.



## What this repo demonstrates (for DE/BI roles)

* **Reproducible environment:** one command (`docker compose up -d`) starts the same Postgres for everyone.
* **ELT layering:** raw CSVs land 1:1 in **staging**; **typed semantic views** centralize safe casts; **marts** encode business logic (LOS, readmission).
* **Star schema for BI:** facts (`fact_inpatient_claims`, `fact_readmission`) + dimensions (`dim_beneficiary`, `dim_date`) → clean Power BI model, simple measures, better performance.
* **Auditable SQL:** transformations live in version control; business rules are transparent.



## KPIs and precise definitions

* **Length of Stay (LOS):** `GREATEST(1, clm_thru_dt - clm_from_dt + 1)` days.
* **Total Payments:** sum of claim payment amount (`clm_pmt_amt`).
* **30-day Readmission:** for each inpatient stay, flag 1 if the **next** admission for the same beneficiary starts within 30 days after discharge; else 0.
* **Readmission Rate:** average of `readmit_30d` across index stays.

SQL smoke tests you can run:

```sql
-- Average LOS and total payments by year
SELECT EXTRACT(YEAR FROM clm_from_dt)::int AS year,
       COUNT(*) AS ip_claims,
       ROUND(AVG(los_days),2) AS avg_los,
       ROUND(SUM(clm_pmt_amt)::numeric,2) AS total_payments
FROM mart.fact_inpatient_claims
GROUP BY 1 ORDER BY 1;

-- Overall 30-day readmission rate
SELECT ROUND(AVG(readmit_30d)::numeric,4) AS readmit_rate
FROM mart.fact_readmission;
```



## Architecture at a glance

```
+---------------------+           +------------------+           +-----------------+           +-------------------+
|  data/raw/desynpuf  |  ---->    |  desyn.* (stg)   |  ---->    |  desyn_vw.*     |  ---->    |  mart.*            |
|  CSVs (DE-SynPUF)   |  1:1 load |  TEXT columns    |  casts    |  typed views    |  modeling |  facts & dims      |
+---------------------+           +------------------+           +-----------------+           +-------------------+
                                                                                                        |
                                                                                                        v
                                                                                               Power BI (model + DAX)
```

* **Staging (`desyn.*`)**: fast, lossless loads with TEXT columns.
* **Typed views (`desyn_vw.*`)**: safe date/number casts and standardized names.
* **Marts (`mart.*`)**: business grain + calculations (LOS, readmission) exposed as star schema.



## Why Docker + marts + star schema matter to the business

* **Trust & repeatability:** Docker guarantees the same DB version and data shape. Stakeholders can rerun results exactly.
* **Speed to insight:** typed views centralize data cleaning; marts encode reusable business rules, so analysts build visuals instead of rewriting SQL.
* **Performance & scale:** facts/dims with proper keys/indexes make BI fast and predictable; adding new facts (Outpatient, PDE) doesn’t break existing reports.
* **Governance:** a single semantic layer reduces metric drift and ensures consistent KPIs across teams.



## Reproduce locally

### Prerequisites

* Docker Desktop (Mac)
* Power BI Desktop (Windows via Parallels)
* Git

### 1) Start Postgres

```bash
cd db
docker compose up -d
```

### 2) Load DE-SynPUF CSVs into staging

Place unzipped CSVs under `data/raw/desynpuf/`, then run the provided loader scripts (see repo history). Example:

```bash
# From repo root
bash db/tools/make_table_from_csv_clean.sh data/raw/desynpuf/DE1_0_2008_to_2010_Inpatient_Claims_Sample_1.csv inpatient_raw
# ...repeat for beneficiary_2008/9/10, outpatient_raw, carrier_raw (A then B), pde_raw
```

### 3) Create typed views and marts

```bash
docker exec -i hc_pg psql -U hc_user -d hc -v ON_ERROR_STOP=1 -f - < data/sql/10_views.sql
docker exec -i hc_pg psql -U hc_user -d hc -v ON_ERROR_STOP=1 -f - < data/sql/20_marts.sql
```

### 4) Connect Power BI Desktop (If you are running a VM inside a MAC)

* Server: `10.211.55.2` (Parallels shared network; adjust if needed)
* Port: `5432`
* Database: `hc`
* Username/Password: `hc_user / hc_pass`
* Import these tables: `mart.fact_inpatient_claims`, `mart.fact_readmission`, `mart.dim_beneficiary`, `mart.dim_date`.

### 5) Power BI model

Relationships:

* `fact_inpatient_claims[beneficiary_id]` → `dim_beneficiary[beneficiary_id]` (1:\*).
* `dim_date[date_key]` → `fact_inpatient_claims[clm_from_dt]` (1:\*).
* Optionally a second, inactive relationship from `dim_date[date_key]` → `fact_inpatient_claims[clm_thru_dt]` for LOS analyses.

Starter DAX:

```DAX
TotalPayments = SUM(mart_fact_inpatient_claims[clm_pmt_amt])
AvgLOS = AVERAGE(mart_fact_inpatient_claims[los_days])
ReadmissionRate = AVERAGE(mart_fact_readmission[readmit_30d])
Readmissions = SUM(mart_fact_readmission[readmit_30d])
```



## Data model (star schema)

* **Facts**

  * `mart.fact_inpatient_claims`: `beneficiary_id`, `clm_id`, `clm_from_dt`, `clm_thru_dt`, `los_days`, `clm_pmt_amt`, `primary_payer_paid_amt`, `bene_blood_deduct_amt`, `prvdr_num`, `drg_cd` (placeholder for now).
  * `mart.fact_readmission`: same keys + `next_admit_dt`, `readmit_30d`.
* **Dimensions**

  * `mart.dim_beneficiary`: beneficiary snapshot (sex, race, geography).
  * `mart.dim_date`: daily calendar with `year, quarter, month, day, yyyymm`.



## Quality checks

* Row counts align with expected ranges per file after load.
* Typed views: no cast errors; blank strings become NULLs.
* Readmission logic verified by spot-checking beneficiary timelines.
* BI measures match SQL outputs for the same filters.



## Performance

Add basic indexes (optional but recommended):

```sql
CREATE INDEX IF NOT EXISTS ix_inp_bene_date ON desyn_vw.inpatient (desynpuf_id, clm_from_dt);
CREATE INDEX IF NOT EXISTS ix_fact_inp_bene_date ON mart.fact_inpatient_claims (beneficiary_id, clm_from_dt);
CREATE INDEX IF NOT EXISTS ix_fact_readmit_bene_date ON mart.fact_readmission (beneficiary_id, clm_from_dt);
```

If your BI uses live/DirectQuery, consider materialized tables for heavy aggregations.



## Limitations

* DE-SynPUF is synthetic and older (2008–2010). Insights are illustrative, not a reflection of real-world performance.
* Current inpatient view omits DRG because column naming varies; add it once confirmed (e.g., `drg_cd` vs `ms_drg_cd`).
* Payer mix beyond Medicare isn’t applicable in DE-SynPUF.



## Roadmap

* Add DRG to inpatient view and mart.
* Extend marts to **Outpatient** and **PDE** for cross-setting utilization.
* Provider and region dimensions; HRR aggregates.
* Publish a Power BI report PDF and thumbnails under `bi/powerbi/`.



## Repo structure

```
data/
  raw/desynpuf/                 # CSVs (not tracked if large)
  sql/
    10_views.sql                # typed semantic views
    20_marts.sql                # facts & dims (star schema)
db/
  docker-compose.yml            # Postgres service
  tools/                        # CSV→table loaders (clean headers)
docs/
  ...                           # screenshots, dictionary, notes
bi/powerbi/
  ...                           # PBIX, images
```



This repo shows end-to-end ownership: **ingest → modeling → BI** with explicit business definitions and reproducibility. The same blueprint applies to hospital discharges, payer claims, or pharmacy data at larger scale. Reviewers can clone the repo, run two commands, and get the same results—then open Power BI and explore a clean model with meaningful healthcare KPIs.


