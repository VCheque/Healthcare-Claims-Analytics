-- 10_views.sql
-- Purpose: typed semantic views over desyn.* staging tables (which are TEXT-only).
-- Notes:
--   • Uses helpers to safely cast dates (YYYYMMDD) and numerics (blank -> NULL).
--   • Beneficiary views use sp_state_code + bene_county_cd (DE-SynPUF doesn’t have bene_state_cd).
--   • Inpatient view omits DRG for now (column label varies by vintage); we’ll add it later if present.
--   • PDE view matches your actual columns: desynpuf_id, pde_id, srvc_dt, prod_srvc_id,
--     qty_dspnsd_num, days_suply_num, ptnt_pay_amt, tot_rx_cst_amt.

CREATE SCHEMA IF NOT EXISTS desyn_vw;

-- Helpers ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION desyn_vw._as_date(txt text)
RETURNS date
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT CASE
           WHEN txt IS NULL OR btrim(txt) = '' THEN NULL::date
           ELSE to_date(txt, 'YYYYMMDD')
         END
$$;

CREATE OR REPLACE FUNCTION desyn_vw._as_num(txt text)
RETURNS numeric
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT NULLIF(btrim(txt), '')::numeric
$$;

-- Beneficiary snapshots --------------------------------------------------------

CREATE OR REPLACE VIEW desyn_vw.beneficiary_2008 AS
SELECT
  desynpuf_id,
  desyn_vw._as_date(bene_birth_dt) AS bene_birth_dt,
  desyn_vw._as_date(bene_death_dt) AS bene_death_dt,
  bene_sex_ident_cd,
  bene_race_cd,
  sp_state_code,
  bene_county_cd
FROM desyn.beneficiary_2008_raw;

CREATE OR REPLACE VIEW desyn_vw.beneficiary_2009 AS
SELECT
  desynpuf_id,
  desyn_vw._as_date(bene_birth_dt) AS bene_birth_dt,
  desyn_vw._as_date(bene_death_dt) AS bene_death_dt,
  bene_sex_ident_cd,
  bene_race_cd,
  sp_state_code,
  bene_county_cd
FROM desyn.beneficiary_2009_raw;

CREATE OR REPLACE VIEW desyn_vw.beneficiary_2010 AS
SELECT
  desynpuf_id,
  desyn_vw._as_date(bene_birth_dt) AS bene_birth_dt,
  desyn_vw._as_date(bene_death_dt) AS bene_death_dt,
  bene_sex_ident_cd,
  bene_race_cd,
  sp_state_code,
  bene_county_cd
FROM desyn.beneficiary_2010_raw;

-- Prefer the most recent snapshot per beneficiary (2010 -> 2009 -> 2008)
CREATE OR REPLACE VIEW desyn_vw.beneficiary_latest AS
WITH unioned AS (
  SELECT 2010 AS yr, * FROM desyn_vw.beneficiary_2010
  UNION ALL
  SELECT 2009 AS yr, * FROM desyn_vw.beneficiary_2009
  UNION ALL
  SELECT 2008 AS yr, * FROM desyn_vw.beneficiary_2008
),
ranked AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY desynpuf_id ORDER BY yr DESC) AS rn
  FROM unioned
)
SELECT * FROM ranked WHERE rn = 1;

-- Inpatient / Outpatient / Carrier -------------------------------------------

-- Inpatient (typed). DRG omitted for now (vintages vary: drg_cd / ms_drg_cd / etc).
CREATE OR REPLACE VIEW desyn_vw.inpatient AS
SELECT
  desynpuf_id,
  clm_id,
  desyn_vw._as_date(clm_from_dt) AS clm_from_dt,
  desyn_vw._as_date(clm_thru_dt) AS clm_thru_dt,
  prvdr_num,
  desyn_vw._as_num(clm_pmt_amt)  AS clm_pmt_amt,
  desyn_vw._as_num(nch_bene_blood_ddctbl_lblty_am) AS bene_blood_deduct_amt,
  desyn_vw._as_num(nch_prmry_pyr_clm_pd_amt)       AS primary_payer_paid_amt
FROM desyn.inpatient_raw;

-- Outpatient (typed subset we’ll use)
CREATE OR REPLACE VIEW desyn_vw.outpatient AS
SELECT
  desynpuf_id,
  clm_id,
  desyn_vw._as_date(clm_from_dt) AS clm_from_dt,
  desyn_vw._as_date(clm_thru_dt) AS clm_thru_dt,
  prvdr_num,
  desyn_vw._as_num(clm_pmt_amt)  AS clm_pmt_amt
FROM desyn.outpatient_raw;

-- Carrier (typed dates; add more columns later if needed)
CREATE OR REPLACE VIEW desyn_vw.carrier AS
SELECT
  desynpuf_id,
  clm_id,
  desyn_vw._as_date(clm_from_dt) AS clm_from_dt,
  desyn_vw._as_date(clm_thru_dt) AS clm_thru_dt
FROM desyn.carrier_raw;

-- PDE (based on your actual columns) ------------------------------------------

CREATE OR REPLACE VIEW desyn_vw.pde AS
SELECT
  desynpuf_id,
  pde_id,
  desyn_vw._as_date(srvc_dt)        AS srvc_dt,
  prod_srvc_id,
  desyn_vw._as_num(qty_dspnsd_num)  AS qty_dspnsd_num,
  desyn_vw._as_num(days_suply_num)  AS days_suply_num,
  desyn_vw._as_num(ptnt_pay_amt)    AS ptnt_pay_amt,
  desyn_vw._as_num(tot_rx_cst_amt)  AS tot_rx_cst_amt
FROM desyn.pde_raw;
