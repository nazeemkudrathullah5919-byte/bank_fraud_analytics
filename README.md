# Banking Transaction & Fraud Risk Analytics

## Business scenario
A digital bank is seeing an increase in suspicious transactions. This project analyses
transaction behaviour and fraud-risk patterns to help the fraud monitoring team
prioritise investigations.

> **Scope note:** This is fraud-risk **pattern analysis**, not a fraud detection model.
> No machine learning model was built or validated. Risk levels are transparent business rules.

## Tools
PostgreSQL · SQL (CTEs, window functions) · Power BI (DAX, calculated columns) · Python (data generation only)

## Data
- **Synthetic dataset**, generated with Python (`generate_banking_data.py`, fixed seed 42)
- 6 tables: `customers`, `accounts`, `cards`, `merchants`, `transactions`, `fraud_alerts`
- 120,850 raw transactions, Jan 2023 – Dec 2024, amounts in INR
- Alerts come from **rule-based monitoring** (rapid succession, location mismatch, high amount,
  risky merchant, unusual hours) plus a small share of customer-reported cases
- Alert status (Confirmed / Rejected / Pending) is **simulated**

| Table | Rows |
|---|---|
| customers | 5,000 |
| accounts | 6,249 |
| cards | 5,048 |
| merchants | 850 |
| transactions | 120,850 |
| fraud_alerts | 1,513 |

Additions to the brief's column list: `merchant_id` in transactions, `alert_date` in
fraud_alerts, and transaction location taken from the merchant's `location`.

## Project structure
```
fraud_project/
├── data/                         # 6 CSV files
├── images/                       # dashboard screenshots
├── generate_banking_data.py      # synthetic data generator
├── analysis.sql                  # 12 business questions (+ one supplementary query)
├── fraud_dashboard.pbix          # Power BI report
├── fraud_risk_theme_green.json   # Power BI theme
└── README.md
```

## How to reproduce
1. Run `python generate_banking_data.py` (or use the CSVs in `data/`).
2. Create a PostgreSQL database `bank_fraud` and create the 6 tables.
3. Load the CSVs with `\copy` (customers, accounts, cards, merchants, transactions, fraud_alerts).
4. Create the clean view `v_transactions_clean` (see Data quality checks), then the reporting views
   `v_fact_transactions`, `v_account_activity` and `v_customer_activity`.
5. Run `analysis.sql` one query at a time.
6. Open `fraud_dashboard.pbix` (Import mode: the data is stored inside the file; refreshing needs the database).

## Data quality checks
Data problems were checked before analysis. The raw table is never modified; cleaning rules
live in the view `v_transactions_clean`.

| Issue | Rows found | How handled |
|---|---|---|
| Missing channel | 180 | Labelled "Unknown" (kept, so value is preserved) |
| Zero-amount transactions | 25 | Excluded from analysis |
| Duplicate postings | 40 | Kept first posting, removed the rest |
| Account opened after first transaction | 15 | Flagged, not removed |

Raw transactions: **120,850**. After cleaning (`v_transactions_clean`): **120,785**
(65 rows removed: 25 zero-amount rows + 40 duplicate postings).

```sql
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
```

## SQL analysis
All 12 business questions are in [`analysis.sql`](analysis.sql). Results:

| # | Question | Result |
|---|---|---|
| Q1 | Total transaction volume | 120,785 transactions |
| Q2 | Total transaction value | ₹830.86 million (gross: inflows and outflows combined) |
| Q3 | Average transaction amount | about ₹6,879 |
| Q4 | Channels by transaction value | UPI 28.4%, Mobile App 17.4%, Card 17.1%, Net Banking 15.9%, Branch 11.1%, ATM 9.9%, Unknown 0.1% |
| Q5 | Merchant categories with most alerts | Gaming & Betting (406), Crypto & Forex (281), Peer Transfer (185) |
| Q6 | % of transactions that generated alerts | 1.25% (1,513 of 120,785) |
| Q7 | Largest transactions | Top transaction ₹14.88 lakh (Card purchase, Travel). The largest are mostly Card purchases at Travel, Jewellery and Crypto & Forex merchants |
| Q7b | Do large transactions get alerted? (supplementary) | 428 transactions of ₹1 lakh or more, 347 not alerted; 102 of ₹2 lakh or more, 42 not alerted (35 of them deposits); excluding deposits, 7 of 66 not alerted |
| Q8 | Accounts with unusually frequent transactions | 40 accounts had 5 or more transactions within 15 minutes; 18 of them reached 10 |
| Q9 | Customers active in multiple locations in short periods | 7 customers had 3 or more location switches within 60 minutes (25, 11, 9, 8, 6, 3, 3) |
| Q10 | Monthly fraud alert trend | 50 to 87 alerts a month; peaks in Mar 2023 (87), Jan 2024 (82) and Aug 2023 (79); no clear upward trend |
| Q11 | Alert rate by transaction type | Purchase 2.03%, Transfer 0.71%, Cash Withdrawal 0.64%, Deposit 0.50%, Bill Payment 0.32% |
| Q12 | Alert status split (confirmed / rejected / pending) | Rejected 63.8% (965), Confirmed 29.0% (439), Pending 7.2% (109) |

**Fraud definition used in the dashboard:** a "fraud transaction" is a transaction with a
**confirmed** alert: 439 transactions, a fraud rate of about 0.36% (439 of 120,785), worth
₹11.28 million (about 1.36% of total value). Alerts only show suspicion; confirmed alerts are
the closest available measure of fraud in this dataset.

## Power BI dashboard
Four pages, built on three SQL views (`v_fact_transactions`, `v_account_activity`, `v_customer_activity`)
and a custom green theme.

| Page | Contents | Screenshot |
|---|---|---|
| 1. Executive Risk Overview | 7 KPI cards, monthly transaction volume, monthly fraud trend, fraud by channel and by transaction type, alert status donut, 6 slicers | ![Page 1](images/dashboard_page1.png) |
| 2. Transaction Behavior Analysis | 6 KPI cards (total transactions, average and highest amount, alert rate, high-value share, fraud amount), transaction value by type and channel, volume by hour, transactions by day of week, alerts by hour, 3 slicers | ![Page 2](images/dashboard_page2.png) |
| 3. Fraud Risk Analysis | Alerts, alert rate and confirmed share cards, alerts by alert type and merchant category, alert-rate matrix (transaction type by channel), monthly alerts vs fraud, alert status donut | ![Page 3](images/dashboard_page3.png) |
| 4. Customer & Geographic Risk | 5 KPI cards, customer risk distribution, fraud by city, top 10 customers by fraud amount, fraud rate by customer segment, customer risk profile table | ![Page 4](images/dashboard_page4.png) |

### Definitions used in the dashboard
- **High-value share (percentile-based):** the share of transactions above the 90th percentile of amounts (₹14,889), which is about 10% of transactions. The thresholds come from the data (median ₹2,671, 90th percentile ₹14,889, 99th percentile ₹59,555) rather than arbitrary values.
- **Customer risk level (rule-based):** one point each for any confirmed fraud, 3 or more alerts, and 3 or more location switches within 60 minutes. 0 = Low, 1 = Medium, 2 = High, 3 = Critical. High-risk customers = High or Critical.

### Key DAX measures
```
Fraud Transactions = CALCULATE(COUNTROWS(v_fact_transactions), v_fact_transactions[is_fraud] = 1)
Fraud Rate % = DIVIDE([Fraud Transactions], [Total Transactions])
Fraud Amount = CALCULATE(SUM(v_fact_transactions[amount]), v_fact_transactions[is_fraud] = 1)
Alert Rate % = DIVIDE([Alerts], [Total Transactions])
Confirmed Share of Alerts % = DIVIDE([Fraud Transactions], [Alerts])
Customers with Fraud = CALCULATE(DISTINCTCOUNT(v_fact_transactions[customer_id]), v_fact_transactions[is_fraud] = 1)
```

## Key insights
**Volume and value**
1. **UPI carries the most transaction value (28.4%)**, driven by volume (41,628 transactions). Branch transactions are few but large: about 3% of transactions but 11% of value.
2. Activity is steady: about 5,000 transactions a month and about 17,000 on each day of the week, with no weekly pattern.

**Fraud and alerts**
3. About 1 in 80 transactions (1.25%) generates an alert, and **63.8% of alerts are rejected**, so most review effort goes on false positives (29.0% confirmed, 7.2% pending).
4. **Purchases carry the most fraud:** 321 of the 439 confirmed fraud transactions (73%), with the highest alert rate (2.03%). UPI and Card together account for about 73% of confirmed fraud. Card purchases are the highest-risk combination (2.39% alert rate).
5. **Gaming & Betting and Crypto & Forex generate about 45% of all alerts**; with Peer Transfer, the top three categories account for about 58%. The most common alert types are Risky Merchant (491), Rapid Succession (303) and Customer Reported (262).
6. **Confirmed fraud is rare but large:** 0.36% of transactions, but an average of ₹25.7K each, about 3.7 times the average transaction, and about 1.36% of total value.
7. **Overnight activity is concentrated risk:** the hours 00:00 to 04:59 hold only 5.3% of transactions but 38.6% of alerts.

**Accounts and customers**
8. **Velocity risk:** 40 accounts made 5 or more transactions within 15 minutes, and 18 of them reached 10.
9. **Location risk:** 7 customers switched location within an hour 3 or more times. The highest count (25) belongs to a customer with 1,713 transactions, so rate matters more than count: C00954 switched 9 times in only 26 transactions.
10. **Customers:** 4,932 customers have transactions; 310 (6.3%) have at least one confirmed fraud transaction, 63 are High or Critical risk, and the average fraud exposure per affected customer is about ₹36.4K. The largest single customer exposure is about ₹14.35 lakh.
11. **Segments and cities:** Mass Market holds 45% of customers and 45% of value, so value by segment simply follows segment size. Fraud rates are similar across segments (about 0.32% to 0.43%). Fraud counts follow transaction volume across cities, with Mumbai, Bengaluru and Delhi highest.

**Monitoring gap**
12. 428 transactions were ₹1 lakh or more. The high-amount alert rule starts at ₹2 lakh and excludes deposits, so 347 of the 428 had no alert. Of the 66 non-deposit transactions of ₹2 lakh or more, 7 (about 11%) had no alert, which is the real coverage gap (query Q7b).

## Recommendations
- Prioritise review of card and online purchases at gaming, betting and crypto merchants, especially overnight (00:00 to 04:59).
- Track alert rate per merchant category and city, not just counts, so high-volume areas do not dominate the queue.
- Investigate the 7 non-deposit transactions of ₹2 lakh or more that were not alerted, and consider a lower high-value threshold (for example ₹1 lakh) for non-deposit transactions.
- Prioritise accounts with repeated bursts (5 or more transactions in 15 minutes), customers with a high location-switching rate, and the 63 High and Critical risk customers.
- Review why about two-thirds of alerts are rejected; refining the rules could reduce false positives and free up investigator time.
- Review large Branch transactions as a separate high-value segment.

## Limitations
- Data is synthetic: patterns reflect how it was generated, not a real bank.
- Alert status is simulated, so confirmed-rate comparisons should not be over-interpreted.
- Alerts come from simple rules, not a predictive model, and show suspicion, not proven fraud. The customer risk level is rule-based, and confirmed fraud is one of its inputs, so Low risk means no confirmed fraud.
- **Recent months look low on confirmed fraud only because many alerts are still Pending** (24 in Nov 2024 and 33 in Dec 2024, against 1 to 2 a month before October). The drop in the fraud line at the end of the period is not a real decline.
- **Not available in this dataset:** transaction status (successful, failed, pending), international flag and device type. Failed-transaction analysis, a transaction status chart and fraud by device were therefore not built.
- The dashboard focuses on alert and fraud patterns by type, channel, merchant category, hour and customer. A rule-based risk classification of individual transactions was not included.
- Total transaction value is gross (it includes deposits alongside purchases and transfers), so it does not represent money lost.
- Q9 (multi-location activity) is sensitive to the time window and to how active a customer is: very active customers switch locations more often by coincidence.
- Alert counts by category are not rates; a category can rank high simply because it has many transactions.
- 68 of the 5,000 customers have no transactions and are excluded from customer analysis.
- The Power BI report uses Import mode, so it holds a snapshot of the data; refreshing it requires the PostgreSQL database.