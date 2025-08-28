-- queries/03_business_queries.sql
-- 1) Monthly revenue (sales only, excluding returns/cancellations)
WITH sales AS (
  SELECT * FROM dw.v_sales
)
SELECT
  d.year,
  d.month,
  d.year_month,
  SUM(s.line_amount) AS revenue
FROM sales s
LEFT JOIN dw.dim_date d ON d.date_key = s.invoice_date_date
GROUP BY d.year, d.month, d.year_month
ORDER BY d.year, d.month;

-- 2) Top 10 products by revenue
WITH sales AS (SELECT * FROM dw.v_sales)
SELECT
  stock_code,
  COALESCE(NULLIF(description, ''), stock_code) AS product_name,
  SUM(line_amount) AS total_revenue,
  SUM(quantity)    AS total_qty,
  COUNT(DISTINCT invoice_no) AS num_invoices
FROM sales
GROUP BY stock_code, COALESCE(NULLIF(description, ''), stock_code)
ORDER BY total_revenue DESC
LIMIT 10;

-- 3) Repeat buyers (customers with >1 distinct invoice)
WITH customer_invoices AS (
  SELECT customer_id, COUNT(DISTINCT invoice_no) AS invoices
  FROM dw.v_sales
  WHERE customer_id IS NOT NULL
  GROUP BY customer_id
)
SELECT COUNT(*) AS repeat_buyers
FROM customer_invoices
WHERE invoices > 1;

-- 4) Average Order Value (AOV)
WITH order_totals AS (
  SELECT invoice_no, SUM(line_amount) AS order_value
  FROM dw.v_sales
  GROUP BY invoice_no
)
SELECT AVG(order_value) AS avg_order_value
FROM order_totals;

-- 5) Revenue by country (Top 10)
WITH sales AS (SELECT * FROM dw.v_sales)
SELECT country, SUM(line_amount) AS revenue
FROM sales
GROUP BY country
ORDER BY revenue DESC
LIMIT 10;

-- 6) Simple cohort: first purchase month vs. revenue in period
-- (Basic version — can be extended)
WITH first_purchase AS (
  SELECT customer_id, MIN(invoice_date_date) AS first_date
  FROM dw.v_sales
  WHERE customer_id IS NOT NULL
  GROUP BY customer_id
), sales AS (
  SELECT s.*, fp.first_date
  FROM dw.v_sales s
  JOIN first_purchase fp USING (customer_id)
)
SELECT
  TO_CHAR(first_date, 'YYYY-MM') AS cohort_month,
  TO_CHAR(invoice_date_date, 'YYYY-MM') AS activity_month,
  SUM(line_amount) AS revenue
FROM sales
GROUP BY cohort_month, activity_month
ORDER BY cohort_month, activity_month;

-- 7) Create a materialized view for monthly revenue (optional)
DROP MATERIALIZED VIEW IF EXISTS dw.mv_monthly_revenue;
CREATE MATERIALIZED VIEW dw.mv_monthly_revenue AS
SELECT
  d.year,
  d.month,
  d.year_month,
  SUM(s.line_amount) AS revenue
FROM dw.v_sales s
LEFT JOIN dw.dim_date d ON d.date_key = s.invoice_date_date
GROUP BY d.year, d.month, d.year_month;

-- To refresh later:
--   REFRESH MATERIALIZED VIEW dw.mv_monthly_revenue;

-- 8) Performance tips: EXPLAIN ANALYZE example
-- EXPLAIN ANALYZE
-- SELECT country, SUM(line_amount)
-- FROM dw.v_sales
-- GROUP BY country;
