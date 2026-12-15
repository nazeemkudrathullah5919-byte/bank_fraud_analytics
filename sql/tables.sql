CREATE TABLE customers (
    customer_id      VARCHAR(10) PRIMARY KEY,
    age_group        VARCHAR(20),
    customer_segment VARCHAR(20),
    account_type     VARCHAR(20)
);

CREATE TABLE accounts (
    account_id   VARCHAR(10) PRIMARY KEY,
    customer_id  VARCHAR(10) REFERENCES customers(customer_id),
    opening_date DATE,
    account_type VARCHAR(20)
);

CREATE TABLE cards (
    card_id    VARCHAR(10) PRIMARY KEY,
    account_id VARCHAR(10) REFERENCES accounts(account_id),
    card_type  VARCHAR(20)
);

CREATE TABLE merchants (
    merchant_id       VARCHAR(10) PRIMARY KEY,
    merchant_category VARCHAR(40),
    location          VARCHAR(50)
);

CREATE TABLE transactions (
    transaction_id   VARCHAR(12) PRIMARY KEY,
    account_id       VARCHAR(10) REFERENCES accounts(account_id),
    merchant_id      VARCHAR(10) REFERENCES merchants(merchant_id),
    transaction_date TIMESTAMP,
    amount           NUMERIC(12,2),
    transaction_type VARCHAR(20),
    channel          VARCHAR(20)
);

CREATE TABLE fraud_alerts (
    alert_id       VARCHAR(12) PRIMARY KEY,
    transaction_id VARCHAR(12) REFERENCES transactions(transaction_id),
    alert_type     VARCHAR(40),
    alert_status   VARCHAR(20),
    alert_date     TIMESTAMP
);

SELECT 'customers' t, COUNT(*) FROM customers
UNION ALL SELECT 'accounts', COUNT(*) FROM accounts
UNION ALL SELECT 'cards', COUNT(*) FROM cards
UNION ALL SELECT 'merchants', COUNT(*) FROM merchants
UNION ALL SELECT 'transactions', COUNT(*) FROM transactions
UNION ALL SELECT 'fraud_alerts', COUNT(*) FROM fraud_alerts;

SELECT 'null channel' AS check_name, COUNT(*) AS issues
FROM transactions WHERE channel IS NULL
UNION ALL
SELECT 'zero or negative amount', COUNT(*)
FROM transactions WHERE amount <= 0
UNION ALL
SELECT 'duplicate postings (extra rows)', COUNT(*)
FROM (SELECT ROW_NUMBER() OVER (
          PARTITION BY account_id, merchant_id, transaction_date, amount, transaction_type
          ORDER BY transaction_id) AS rn
      FROM transactions) d
WHERE rn > 1
UNION ALL
SELECT 'account opened after first transaction', COUNT(*)
FROM (SELECT a.account_id
      FROM accounts a JOIN transactions t ON t.account_id = a.account_id
      GROUP BY a.account_id, a.opening_date
      HAVING MIN(t.transaction_date) < a.opening_date) x
UNION ALL
SELECT 'alerts with no matching transaction', COUNT(*)
FROM fraud_alerts f LEFT JOIN transactions t ON t.transaction_id = f.transaction_id
WHERE t.transaction_id IS NULL
UNION ALL
SELECT 'alert dated before its transaction', COUNT(*)
FROM fraud_alerts f JOIN transactions t ON t.transaction_id = f.transaction_id
WHERE f.alert_date < t.transaction_date;

SELECT MIN(transaction_date) AS first_txn,
       MAX(transaction_date) AS last_txn,
       MIN(amount) AS min_amount,
       MAX(amount) AS max_amount,
       ROUND(AVG(amount), 2) AS avg_amount,
       COUNT(DISTINCT account_id) AS active_accounts
FROM transactions;

SELECT alert_status, COUNT(*) AS alerts,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM fraud_alerts
GROUP BY alert_status
ORDER BY alerts DESC;

CREATE VIEW v_transactions_clean AS
SELECT transaction_id, account_id, merchant_id, transaction_date,
       amount, transaction_type,
       COALESCE(channel, 'Unknown') AS channel
FROM (
    SELECT t.*,
           ROW_NUMBER() OVER (
               PARTITION BY account_id, merchant_id, transaction_date, amount, transaction_type
               ORDER BY transaction_id) AS rn
    FROM transactions t
    WHERE amount > 0
) x
WHERE rn = 1;

SELECT COUNT(*) FROM v_transactions_clean;