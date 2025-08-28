-- scripts/02_copy.sql
-- Purpose: Import CSV into staging and build the cleaned DW tables in one run.
-- Prerequisites:
--   1) Run init/01_schema.sql once to create schemas and the empty staging table structure
--   2) Ensure the CSV file is available inside the Postgres container at '/import/online_retail.csv'
--      (e.g., docker exec p1_postgres mkdir -p /import && docker cp ./data.csv p1_postgres:/import/online_retail.csv)

-- 1) Import CSV into staging with proper date style and encoding handling
SET datestyle = 'MDY';
COPY stg.order_lines(
  invoice_no,
  stock_code,
  description,
  quantity,
  invoice_date,
  unit_price,
  customer_id,
  country
) FROM '/import/online_retail.csv'
WITH (
  FORMAT csv,
  HEADER true,
  DELIMITER ',',
  NULL '',
  ENCODING 'WIN1252'
);

-- 2) Build cleaned business table (DW) without touching staging
DROP TABLE IF EXISTS dw.order_lines CASCADE;
CREATE TABLE dw.order_lines AS
SELECT
  TRIM(invoice_no)  AS invoice_no,
  TRIM(stock_code)  AS stock_code,
  TRIM(description) AS description,
  quantity,
  invoice_date,
  unit_price,
  customer_id,
  TRIM(country)     AS country,
  (quantity * unit_price)::NUMERIC(14,4) AS line_amount,
  CAST(invoice_date AS DATE)             AS invoice_date_date
FROM stg.order_lines
WHERE unit_price >= 0
  AND quantity <> 0
  AND invoice_no IS NOT NULL
  AND stock_code IS NOT NULL
  AND description IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_dw_order_lines_date  ON dw.order_lines (invoice_date);
CREATE INDEX IF NOT EXISTS idx_dw_order_lines_cust  ON dw.order_lines (customer_id);
CREATE INDEX IF NOT EXISTS idx_dw_order_lines_stock ON dw.order_lines (stock_code);

-- 3) Recreate business views
CREATE OR REPLACE VIEW dw.v_sales AS
SELECT *
FROM dw.order_lines
WHERE quantity > 0
  AND (invoice_no IS NULL OR invoice_no NOT LIKE 'C%');

CREATE OR REPLACE VIEW dw.v_returns AS
SELECT *
FROM dw.order_lines
WHERE quantity < 0
   OR invoice_no LIKE 'C%';

-- 4) Rebuild date dimension from the DW table date range
DROP TABLE IF EXISTS dw.dim_date CASCADE;
CREATE TABLE dw.dim_date AS
SELECT
  d::date                        AS date_key,
  EXTRACT(YEAR  FROM d)::int     AS year,
  EXTRACT(MONTH FROM d)::int     AS month,
  EXTRACT(DAY   FROM d)::int     AS day,
  TO_CHAR(d, 'YYYY-MM')          AS year_month,
  TO_CHAR(d, 'Mon')              AS month_name,
  EXTRACT(DOW FROM d)::int       AS dow,
  CASE WHEN EXTRACT(DOW FROM d) IN (0,6)
       THEN 'weekend' ELSE 'weekday' END AS day_type
FROM generate_series(
  (SELECT MIN(invoice_date_date) FROM dw.order_lines)::timestamp,
  (SELECT MAX(invoice_date_date) FROM dw.order_lines)::timestamp,
  INTERVAL '1 day'
) AS d;

CREATE UNIQUE INDEX IF NOT EXISTS pk_dim_date ON dw.dim_date(date_key);
