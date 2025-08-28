-- init/01_schema.sql
-- Database: ecommerce
-- Staging table mirrors the raw e-commerce dataset columns.
-- Adjust column names to match your CSV header (commonly from the Kaggle "Online Retail" dataset).
CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS dw;

-- Keep staging table persistent to avoid losing imported data on reruns
CREATE TABLE IF NOT EXISTS stg.order_lines (
  invoice_no    TEXT,
  stock_code    TEXT,
  description   TEXT,
  quantity      INTEGER,
  invoice_date  TIMESTAMP,
  unit_price    NUMERIC(12,4),
  customer_id   INTEGER,
  country       TEXT
);

-- Cleaned table (business-ready)
DROP TABLE IF EXISTS dw.order_lines CASCADE;
CREATE TABLE dw.order_lines AS
SELECT
  TRIM(invoice_no)       AS invoice_no,
  TRIM(stock_code)       AS stock_code,
  TRIM(description)      AS description,
  quantity,
  invoice_date,
  unit_price,
  customer_id,
  TRIM(country)          AS country,
  (quantity * unit_price)::NUMERIC(14,4) AS line_amount,
  CAST(invoice_date AS DATE)             AS invoice_date_date
FROM stg.order_lines
WHERE unit_price >= 0
  AND quantity <> 0
  AND invoice_no IS NOT NULL
  AND stock_code IS NOT NULL
  AND description IS NOT NULL;

-- Helpful indexes
CREATE INDEX IF NOT EXISTS idx_dw_order_lines_date ON dw.order_lines (invoice_date);
CREATE INDEX IF NOT EXISTS idx_dw_order_lines_cust ON dw.order_lines (customer_id);
CREATE INDEX IF NOT EXISTS idx_dw_order_lines_stock ON dw.order_lines (stock_code);

-- Views for common business rules
-- Some datasets encode cancellations with invoice numbers starting with 'C' and/or negative quantity.
-- v_sales filters to "positive sales" only.
CREATE OR REPLACE VIEW dw.v_sales AS
SELECT *
FROM dw.order_lines
WHERE quantity > 0
  AND (invoice_no IS NULL OR invoice_no NOT LIKE 'C%');

-- v_returns captures negative quantities or cancelled invoices.
CREATE OR REPLACE VIEW dw.v_returns AS
SELECT *
FROM dw.order_lines
WHERE quantity < 0
   OR invoice_no LIKE 'C%';

-- Date dimension (optional, useful for time-series grouping)
DROP TABLE IF EXISTS dw.dim_date CASCADE;
CREATE TABLE dw.dim_date AS
SELECT
  d::date                                     AS date_key,
  EXTRACT(YEAR  FROM d)::int                  AS year,
  EXTRACT(MONTH FROM d)::int                  AS month,
  EXTRACT(DAY   FROM d)::int                  AS day,
  TO_CHAR(d, 'YYYY-MM')                       AS year_month,
  TO_CHAR(d, 'Mon')                           AS month_name,
  EXTRACT(DOW FROM d)::int                    AS dow,
  CASE WHEN EXTRACT(DOW FROM d) IN (0,6) THEN 'weekend' ELSE 'weekday' END AS day_type
FROM generate_series(
  (SELECT MIN(invoice_date_date) FROM dw.order_lines)::timestamp,
  (SELECT MAX(invoice_date_date) FROM dw.order_lines)::timestamp,
  INTERVAL '1 day'
) AS d;
CREATE UNIQUE INDEX IF NOT EXISTS pk_dim_date ON dw.dim_date(date_key);
