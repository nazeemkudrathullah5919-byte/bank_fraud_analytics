-- Q1. Total transaction volume
SELECT COUNT(*) AS total_transactions FROM v_transactions_clean;

-- Q2. Total transaction value (INR)
SELECT ROUND(SUM(amount), 2) AS total_value FROM v_transactions_clean;

-- Q3. Average transaction amount
SELECT ROUND(AVG(amount), 2) AS avg_amount FROM v_transactions_clean;

-- Q4. Which transaction channels have the highest transaction value?
-- ============================================================
SELECT channel,
       COUNT(*) AS transactions,
       ROUND(SUM(amount), 2) AS total_value,
       ROUND(100.0 * SUM(amount) / SUM(SUM(amount)) OVER (), 1) AS pct_of_value
FROM v_transactions_clean
GROUP BY channel
ORDER BY total_value DESC;


-- ============================================================
-- Q5. Which merchant categories have the highest number of fraud alerts?
-- ============================================================
SELECT m.merchant_category,
       COUNT(f.alert_id) AS alerts,
       COUNT(*) FILTER (WHERE f.alert_status = 'Confirmed') AS confirmed_alerts
FROM fraud_alerts f
JOIN v_transactions_clean t ON t.transaction_id = f.transaction_id
JOIN merchants m ON m.merchant_id = t.merchant_id
GROUP BY m.merchant_category
ORDER BY alerts DESC;


-- ============================================================
-- Q6. What percentage of transactions generated alerts?
-- ============================================================
SELECT COUNT(f.alert_id) AS alerted_transactions,
       COUNT(*) AS total_transactions,
       ROUND(100.0 * COUNT(f.alert_id) / COUNT(*), 2) AS alert_rate_pct
FROM v_transactions_clean t
LEFT JOIN fraud_alerts f ON f.transaction_id = t.transaction_id;


-- ============================================================
-- Q7. What are the largest transactions by amount?
-- (LEFT JOIN shows whether each large transaction was flagged)
-- ============================================================
SELECT t.transaction_id, t.account_id, t.transaction_date, t.amount,
       t.transaction_type, t.channel, m.merchant_category,
       f.alert_type, f.alert_status
FROM v_transactions_clean t
JOIN merchants m ON m.merchant_id = t.merchant_id
LEFT JOIN fraud_alerts f ON f.transaction_id = t.transaction_id
ORDER BY t.amount DESC
LIMIT 20;


-- ============================================================
-- Q8. Which accounts have unusually frequent transactions?
-- (5 or more transactions inside a 15-minute window)
-- ============================================================
WITH w AS (
    SELECT account_id, transaction_date,
           COUNT(*) OVER (
               PARTITION BY account_id
               ORDER BY transaction_date
               RANGE BETWEEN INTERVAL '15 minutes' PRECEDING AND CURRENT ROW
           ) AS txns_in_15min
    FROM v_transactions_clean
)
SELECT account_id,
       MAX(txns_in_15min) AS peak_txns_in_15min,
       COUNT(*) FILTER (WHERE txns_in_15min >= 5) AS txns_in_bursts
FROM w
GROUP BY account_id
HAVING MAX(txns_in_15min) >= 5
ORDER BY peak_txns_in_15min DESC, txns_in_bursts DESC
LIMIT 20;


-- ============================================================
-- Q9. Which customers have transactions across multiple locations
--     within short periods? (different location within 60 minutes)
-- ============================================================
WITH t AS (
    SELECT a.customer_id, c.transaction_date, m.location,
           LAG(m.location) OVER (PARTITION BY a.customer_id ORDER BY c.transaction_date) AS prev_location,
           LAG(c.transaction_date) OVER (PARTITION BY a.customer_id ORDER BY c.transaction_date) AS prev_time
    FROM v_transactions_clean c
    JOIN accounts a  ON a.account_id = c.account_id
    JOIN merchants m ON m.merchant_id = c.merchant_id
)
SELECT customer_id,
       COUNT(*) AS location_switches_within_60min,
       MIN(transaction_date) AS first_event,
       MAX(transaction_date) AS last_event
FROM t
WHERE prev_location <> location
  AND transaction_date - prev_time <= INTERVAL '60 minutes'
GROUP BY customer_id
ORDER BY location_switches_within_60min DESC
LIMIT 20;


-- ============================================================
-- Q10. What are the monthly fraud alert trends?
-- ============================================================
SELECT DATE_TRUNC('month', t.transaction_date)::date AS month,
       COUNT(f.alert_id) AS alerts,
       COUNT(*) FILTER (WHERE f.alert_status = 'Confirmed') AS confirmed
FROM fraud_alerts f
JOIN v_transactions_clean t ON t.transaction_id = f.transaction_id
GROUP BY 1
ORDER BY 1;


-- ============================================================
-- Q11. Which transaction types generate the highest alert rate?
-- ============================================================
SELECT t.transaction_type,
       COUNT(*) AS transactions,
       COUNT(f.alert_id) AS alerts,
       ROUND(100.0 * COUNT(f.alert_id) / COUNT(*), 2) AS alert_rate_pct
FROM v_transactions_clean t
LEFT JOIN fraud_alerts f ON f.transaction_id = t.transaction_id
GROUP BY t.transaction_type
ORDER BY alert_rate_pct DESC;


-- ============================================================
-- Q12. What percentage of alerts are confirmed, rejected, or pending?
-- ============================================================
SELECT alert_status,
       COUNT(*) AS alerts,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM fraud_alerts
GROUP BY alert_status
ORDER BY alerts DESC;

-- ==================================================================

CREATE VIEW v_fact_transactions AS
SELECT t.transaction_id, t.account_id, a.customer_id,
       c.age_group, c.customer_segment, a.account_type,
       t.transaction_date,
       t.transaction_date::date AS txn_date,
       EXTRACT(HOUR FROM t.transaction_date)::int AS txn_hour,
       t.amount, t.transaction_type, t.channel,
       m.merchant_category, m.location,
       f.alert_id, f.alert_type, f.alert_status,
       CASE WHEN f.alert_id IS NOT NULL THEN 1 ELSE 0 END AS is_alerted,
       CASE WHEN f.alert_status = 'Confirmed' THEN 1 ELSE 0 END AS is_fraud,
       CASE WHEN t.amount < 1000   THEN '1. Under 1K'
            WHEN t.amount < 10000  THEN '2. 1K-10K'
            WHEN t.amount < 50000  THEN '3. 10K-50K'
            WHEN t.amount < 200000 THEN '4. 50K-2L'
            ELSE '5. 2L and above' END AS amount_band
FROM v_transactions_clean t
JOIN accounts  a ON a.account_id  = t.account_id
JOIN customers c ON c.customer_id = a.customer_id
JOIN merchants m ON m.merchant_id = t.merchant_id
LEFT JOIN fraud_alerts f ON f.transaction_id = t.transaction_id;
--======================================================================

CREATE VIEW v_account_activity AS
WITH w AS (
    SELECT account_id, customer_id, account_type, amount, is_alerted, is_fraud,
           COUNT(*) OVER (
               PARTITION BY account_id
               ORDER BY transaction_date
               RANGE BETWEEN INTERVAL '15 minutes' PRECEDING AND CURRENT ROW
           ) AS txns_in_15min
    FROM v_fact_transactions
)
SELECT account_id,
       MAX(customer_id)  AS customer_id,
       MAX(account_type) AS account_type,
       COUNT(*)          AS transactions,
       ROUND(SUM(amount), 2) AS total_value,
       SUM(is_alerted)   AS alerts,
       SUM(is_fraud)     AS confirmed_fraud,
       MAX(txns_in_15min) AS peak_txns_15min,
       CASE WHEN MAX(txns_in_15min) >= 5 THEN 'Burst' ELSE 'Normal' END AS velocity_flag
FROM w
GROUP BY account_id;
--===========================================================================
CREATE VIEW v_customer_activity AS
WITH seq AS (
    SELECT customer_id, transaction_date, location,
           LAG(location) OVER (PARTITION BY customer_id ORDER BY transaction_date) AS prev_location,
           LAG(transaction_date) OVER (PARTITION BY customer_id ORDER BY transaction_date) AS prev_time
    FROM v_fact_transactions
), sw AS (
    SELECT customer_id, COUNT(*) AS location_switches_60min
    FROM seq
    WHERE prev_location <> location
      AND transaction_date - prev_time <= INTERVAL '60 minutes'
    GROUP BY customer_id
)
SELECT f.customer_id,
       MAX(f.customer_segment) AS customer_segment,
       MAX(f.age_group)        AS age_group,
       COUNT(*)                AS transactions,
       ROUND(SUM(f.amount), 2) AS total_value,
       ROUND(AVG(f.amount), 2) AS avg_amount,
       MAX(f.amount)           AS max_amount,
       SUM(f.is_alerted)       AS alerts,
       SUM(f.is_fraud)         AS confirmed_fraud,
       COALESCE(MAX(sw.location_switches_60min), 0) AS location_switches_60min
FROM v_fact_transactions f
LEFT JOIN sw ON sw.customer_id = f.customer_id
GROUP BY f.customer_id;
--======================================================================

SELECT COUNT(*) FILTER (WHERE amount >= 100000) AS txns_1_lakh_plus,
       COUNT(*) FILTER (WHERE amount >= 100000 AND is_alerted = 0) AS not_alerted_1_lakh_plus,
       COUNT(*) FILTER (WHERE amount >= 200000) AS txns_2_lakh_plus,
       COUNT(*) FILTER (WHERE amount >= 200000 AND is_alerted = 0) AS not_alerted_2_lakh_plus
FROM v_fact_transactions;

--=======================================================================================
SELECT COUNT(*) FROM v_fact_transactions;

SELECT COUNT(*) FROM v_account_activity; 

SELECT COUNT(*) FROM v_customer_activity;  