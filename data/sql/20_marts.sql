-- 20_marts.sql
-- Purpose: star-ish marts for analytics & KPIs.
-- Includes: dim_beneficiary, dim_date, fact_inpatient_claims, fact_readmission.
-- Note: DRG is set to NULL for now (we’ll add it once we confirm the column name in inpatient_raw).

CREATE SCHEMA IF NOT EXISTS mart;

-- Dimension: Beneficiary (latest snapshot)
CREATE OR REPLACE VIEW mart.dim_beneficiary AS
SELECT
  desynpuf_id       AS beneficiary_id,
  bene_birth_dt,
  bene_death_dt,
  bene_sex_ident_cd AS sex,
  bene_race_cd      AS race,
  sp_state_code     AS state_code,
  bene_county_cd    AS county_code
FROM desyn_vw.beneficiary_latest;

-- Dimension: Date (continuous calendar across inpatient/outpatient claim dates)
CREATE OR REPLACE VIEW mart.dim_date AS
WITH all_dates AS (
  SELECT clm_from_dt AS d FROM desyn_vw.inpatient WHERE clm_from_dt IS NOT NULL
  UNION ALL
  SELECT clm_from_dt AS d FROM desyn_vw.outpatient WHERE clm_from_dt IS NOT NULL
),
bounds AS (
  SELECT MIN(d) AS start_dt, MAX(d) AS end_dt FROM all_dates
),
gen AS (
  SELECT generate_series((SELECT start_dt FROM bounds),
                         (SELECT end_dt   FROM bounds),
                         interval '1 day')::date AS d
)
SELECT
  d AS date_key,
  EXTRACT(YEAR    FROM d)::int AS year,
  EXTRACT(QUARTER FROM d)::int AS quarter,
  EXTRACT(MONTH   FROM d)::int AS month,
  EXTRACT(DAY     FROM d)::int AS day,
  TO_CHAR(d, 'YYYY-MM')        AS yyyymm
FROM gen;

-- Fact: Inpatient claims (LOS & payments)
CREATE OR REPLACE VIEW mart.fact_inpatient_claims AS
SELECT
  i.desynpuf_id AS beneficiary_id,
  i.clm_id,
  i.clm_from_dt,
  i.clm_thru_dt,
  GREATEST(1, (i.clm_thru_dt - i.clm_from_dt + 1))::int AS los_days,
  NULL::text   AS drg_cd,  -- placeholder; add when DRG col name is confirmed
  i.prvdr_num,
  i.clm_pmt_amt,
  COALESCE(i.primary_payer_paid_amt, 0) AS primary_payer_paid_amt,
  COALESCE(i.bene_blood_deduct_amt, 0)  AS bene_blood_deduct_amt
FROM desyn_vw.inpatient i;

-- Fact: 30-day readmissions (basic index->readmit pairing)
CREATE OR REPLACE VIEW mart.fact_readmission AS
WITH ordered AS (
  SELECT
    beneficiary_id,
    clm_id,
    clm_from_dt,
    clm_thru_dt,
    los_days,
    drg_cd,
    prvdr_num,
    clm_pmt_amt,
    LEAD(clm_from_dt) OVER (PARTITION BY beneficiary_id ORDER BY clm_from_dt) AS next_admit_dt
  FROM mart.fact_inpatient_claims
)
SELECT
  *,
  CASE WHEN next_admit_dt IS NOT NULL
         AND next_admit_dt <= clm_thru_dt + INTERVAL '30 days'
       THEN 1 ELSE 0 END AS readmit_30d
FROM ordered;
