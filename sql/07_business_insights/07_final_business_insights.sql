-- ============================================================================
-- Project: Banking Risk & Financial Intelligence
-- Module: 07 - Final Business Insights
-- File: 07_final_business_insights.sql
-- Database: MySQL 8.0.43
-- ============================================================================
--
-- Prerequisites:
--   Module 04 - Enterprise Financial Data Modeling
--   Module 05 - Production SQL & Automation
--   Module 06 - Testing, Audit & Governance
--
-- Analytical schema:
--   banking_financial_dw
--
-- Objectives:
--   - Executive financial KPIs
--   - Monthly cashflow trends
--   - Account segmentation
--   - Loan portfolio analysis
--   - Point-in-time credit features
--   - Financial-stress risk proxy
--   - Transaction anomaly candidates
--   - District-level financial performance
--   - Executive summary outputs for GitHub / BI
--
-- IMPORTANT:
-- "Risk proxy" is a transparent portfolio heuristic, not a validated
-- credit-scoring model or a production lending decision rule.
-- Loan-status categories are reported exactly as stored in the source data.
-- ============================================================================

USE banking_financial_dw;


-- ============================================================================
-- 07.1 Clean Previous Business Insight Views
-- ============================================================================

DROP VIEW IF EXISTS vw_executive_financial_kpis;
DROP VIEW IF EXISTS vw_monthly_financial_trends;
DROP VIEW IF EXISTS vw_account_segmentation;
DROP VIEW IF EXISTS vw_account_segment_summary;
DROP VIEW IF EXISTS vw_loan_portfolio_summary;
DROP VIEW IF EXISTS vw_credit_risk_features_90d;
DROP VIEW IF EXISTS vw_loan_risk_proxy;
DROP VIEW IF EXISTS vw_transaction_anomaly_candidates;
DROP VIEW IF EXISTS vw_district_financial_performance;


-- ============================================================================
-- 07.2 Executive Financial KPI Snapshot
-- ============================================================================

CREATE VIEW vw_executive_financial_kpis AS
SELECT
    (SELECT COUNT(*)
     FROM fact_transactions) AS total_transactions,

    (SELECT COUNT(DISTINCT account_key)
     FROM fact_transactions) AS active_accounts,

    ROUND(
        (SELECT SUM(amount)
         FROM fact_transactions),
        2
    ) AS transaction_volume,

    ROUND(
        (SELECT SUM(
            CASE
                WHEN cashflow_direction = 'INFLOW' THEN amount
                ELSE 0
            END
        )
         FROM fact_transactions),
        2
    ) AS total_inflow,

    ROUND(
        (SELECT SUM(
            CASE
                WHEN cashflow_direction = 'OUTFLOW' THEN amount
                ELSE 0
            END
        )
         FROM fact_transactions),
        2
    ) AS total_outflow,

    ROUND(
        (SELECT SUM(signed_amount)
         FROM fact_transactions),
        2
    ) AS net_cashflow,

    ROUND(
        (SELECT AVG(balance)
         FROM fact_transactions),
        2
    ) AS avg_transaction_balance,

    (SELECT COUNT(*)
     FROM fact_loans) AS total_loans,

    ROUND(
        (SELECT SUM(loan_amount)
         FROM fact_loans),
        2
    ) AS loan_portfolio_amount,

    ROUND(
        (SELECT AVG(loan_amount)
         FROM fact_loans),
        2
    ) AS avg_loan_amount,

    ROUND(
        (SELECT AVG(monthly_payment)
         FROM fact_loans),
        2
    ) AS avg_monthly_payment,

    ROUND(
        (SELECT SUM(scheduled_total)
         FROM fact_loans),
        2
    ) AS scheduled_loan_total;

SELECT *
FROM vw_executive_financial_kpis;


-- ============================================================================
-- 07.3 Monthly Financial Trends
-- ============================================================================

CREATE VIEW vw_monthly_financial_trends AS
SELECT
    m.calendar_year,
    m.calendar_month,
    m.year_month_label,
    m.active_accounts,
    m.transaction_count,
    ROUND(m.total_inflow, 2) AS total_inflow,
    ROUND(m.total_outflow, 2) AS total_outflow,
    ROUND(m.net_cashflow, 2) AS net_cashflow,
    ROUND(m.avg_balance, 2) AS avg_balance,

    ROUND(
        LAG(m.net_cashflow) OVER (
            ORDER BY m.year_month_label
        ),
        2
    ) AS previous_month_net_cashflow,

    ROUND(
        m.net_cashflow
        - LAG(m.net_cashflow) OVER (
            ORDER BY m.year_month_label
        ),
        2
    ) AS net_cashflow_change,

    ROUND(
        100 *
        (
            m.net_cashflow
            - LAG(m.net_cashflow) OVER (
                ORDER BY m.year_month_label
            )
        )
        /
        NULLIF(
            ABS(
                LAG(m.net_cashflow) OVER (
                    ORDER BY m.year_month_label
                )
            ),
            0
        ),
        2
    ) AS net_cashflow_change_pct

FROM (
    SELECT
        calendar_year,
        calendar_month,
        year_month_label,
        COUNT(DISTINCT account_key) AS active_accounts,
        SUM(transaction_count) AS transaction_count,
        SUM(total_inflow) AS total_inflow,
        SUM(total_outflow) AS total_outflow,
        SUM(net_cashflow) AS net_cashflow,
        AVG(avg_balance) AS avg_balance
    FROM mart_account_monthly
    GROUP BY
        calendar_year,
        calendar_month,
        year_month_label
) m;

SELECT *
FROM vw_monthly_financial_trends
ORDER BY year_month_label;


-- ============================================================================
-- 07.4 Account-Level Financial Segmentation
-- ============================================================================

CREATE VIEW vw_account_segmentation AS
SELECT
    ranked.account_key,
    ranked.transaction_count,
    ROUND(ranked.total_inflow, 2) AS total_inflow,
    ROUND(ranked.total_outflow, 2) AS total_outflow,
    ROUND(ranked.net_cashflow, 2) AS net_cashflow,
    ROUND(ranked.avg_balance, 2) AS avg_balance,
    ranked.balance_quintile,
    ranked.inflow_quintile,
    ranked.activity_quintile,

    CASE
        WHEN ranked.net_cashflow < 0
             AND ranked.balance_quintile <= 2
        THEN 'CASHFLOW_STRESS'

        WHEN ranked.balance_quintile >= 4
             AND ranked.inflow_quintile >= 4
        THEN 'HIGH_VALUE'

        WHEN ranked.activity_quintile >= 4
             AND ranked.balance_quintile <= 2
        THEN 'HIGH_ACTIVITY_LOW_BALANCE'

        WHEN ranked.inflow_quintile >= 4
        THEN 'HIGH_INFLOW'

        ELSE 'STANDARD'
    END AS account_segment

FROM (
    SELECT
        base.*,

        NTILE(5) OVER (
            ORDER BY base.avg_balance
        ) AS balance_quintile,

        NTILE(5) OVER (
            ORDER BY base.total_inflow
        ) AS inflow_quintile,

        NTILE(5) OVER (
            ORDER BY base.transaction_count
        ) AS activity_quintile

    FROM (
        SELECT
            account_key,
            SUM(transaction_count) AS transaction_count,
            SUM(total_inflow) AS total_inflow,
            SUM(total_outflow) AS total_outflow,
            SUM(net_cashflow) AS net_cashflow,
            AVG(avg_balance) AS avg_balance
        FROM mart_account_monthly
        GROUP BY account_key
    ) base
) ranked;

SELECT *
FROM vw_account_segmentation
ORDER BY
    balance_quintile DESC,
    inflow_quintile DESC,
    activity_quintile DESC;


-- ============================================================================
-- 07.5 Account Segment Summary
-- ============================================================================

CREATE VIEW vw_account_segment_summary AS
SELECT
    account_segment,
    COUNT(*) AS accounts,

    ROUND(
        100 * COUNT(*)
        / NULLIF(SUM(COUNT(*)) OVER (), 0),
        2
    ) AS accounts_pct,

    ROUND(AVG(transaction_count), 2) AS avg_transactions,
    ROUND(AVG(total_inflow), 2) AS avg_total_inflow,
    ROUND(AVG(total_outflow), 2) AS avg_total_outflow,
    ROUND(AVG(net_cashflow), 2) AS avg_net_cashflow,
    ROUND(AVG(avg_balance), 2) AS avg_balance

FROM vw_account_segmentation
GROUP BY account_segment;

SELECT *
FROM vw_account_segment_summary
ORDER BY accounts DESC;


-- ============================================================================
-- 07.6 Loan Portfolio Summary by Source Status
-- ============================================================================

CREATE VIEW vw_loan_portfolio_summary AS
SELECT
    loan_status,
    COUNT(*) AS loans,

    ROUND(
        100 * COUNT(*)
        / NULLIF(SUM(COUNT(*)) OVER (), 0),
        2
    ) AS loans_pct,

    ROUND(SUM(loan_amount), 2) AS total_loan_amount,
    ROUND(AVG(loan_amount), 2) AS avg_loan_amount,
    ROUND(AVG(duration_months), 2) AS avg_duration_months,
    ROUND(AVG(monthly_payment), 2) AS avg_monthly_payment,
    ROUND(SUM(scheduled_total), 2) AS scheduled_total

FROM fact_loans
GROUP BY loan_status;

SELECT *
FROM vw_loan_portfolio_summary
ORDER BY total_loan_amount DESC;


-- ============================================================================
-- 07.7 Point-in-Time Credit Features - 90 Days Before Loan
-- Prevents post-loan data leakage.
-- ============================================================================

CREATE VIEW vw_credit_risk_features_90d AS
SELECT
    fl.loan_key,
    fl.loan_id,
    fl.account_key,
    loan_date.full_date AS loan_date,
    fl.loan_amount,
    fl.duration_months,
    fl.monthly_payment,
    fl.loan_status,

    COUNT(tx.trans_id) AS transactions_90d,

    ROUND(
        SUM(
            CASE
                WHEN tx.cashflow_direction = 'INFLOW' THEN tx.amount
                ELSE 0
            END
        ),
        2
    ) AS inflow_90d,

    ROUND(
        SUM(
            CASE
                WHEN tx.cashflow_direction = 'OUTFLOW' THEN tx.amount
                ELSE 0
            END
        ),
        2
    ) AS outflow_90d,

    ROUND(
        SUM(COALESCE(tx.signed_amount, 0)),
        2
    ) AS net_cashflow_90d,

    ROUND(AVG(tx.balance), 2) AS avg_balance_90d,
    ROUND(MIN(tx.balance), 2) AS min_balance_90d,
    ROUND(MAX(tx.balance), 2) AS max_balance_90d,
    ROUND(STDDEV_POP(tx.balance), 2) AS balance_volatility_90d,

    ROUND(
        fl.loan_amount
        /
        NULLIF(
            SUM(
                CASE
                    WHEN tx.cashflow_direction = 'INFLOW' THEN tx.amount
                    ELSE 0
                END
            ),
            0
        ),
        4
    ) AS loan_to_90d_inflow_ratio,

    ROUND(
        fl.monthly_payment
        /
        NULLIF(
            SUM(
                CASE
                    WHEN tx.cashflow_direction = 'INFLOW' THEN tx.amount
                    ELSE 0
                END
            ) / 3,
            0
        ),
        4
    ) AS payment_to_monthly_inflow_ratio,

    ROUND(
        STDDEV_POP(tx.balance)
        /
        NULLIF(ABS(AVG(tx.balance)), 0),
        4
    ) AS balance_volatility_ratio

FROM fact_loans fl

JOIN dim_date loan_date
    ON fl.date_key = loan_date.date_key

LEFT JOIN (
    SELECT
        ft.trans_id,
        ft.account_key,
        tx_date.full_date AS transaction_date,
        ft.amount,
        ft.signed_amount,
        ft.balance,
        ft.cashflow_direction
    FROM fact_transactions ft
    JOIN dim_date tx_date
        ON ft.date_key = tx_date.date_key
) tx
    ON fl.account_key = tx.account_key
   AND tx.transaction_date >= DATE_SUB(loan_date.full_date, INTERVAL 90 DAY)
   AND tx.transaction_date < loan_date.full_date

GROUP BY
    fl.loan_key,
    fl.loan_id,
    fl.account_key,
    loan_date.full_date,
    fl.loan_amount,
    fl.duration_months,
    fl.monthly_payment,
    fl.loan_status;

SELECT *
FROM vw_credit_risk_features_90d
ORDER BY loan_id;


-- ============================================================================
-- 07.8 Financial Stress Risk Proxy
-- Heuristic analytical proxy, NOT a validated credit-scoring model.
-- ============================================================================

CREATE VIEW vw_loan_risk_proxy AS
SELECT
    scored.loan_key,
    scored.loan_id,
    scored.account_key,
    scored.loan_date,
    scored.loan_amount,
    scored.loan_status,
    scored.transactions_90d,
    scored.inflow_90d,
    scored.outflow_90d,
    scored.net_cashflow_90d,
    scored.avg_balance_90d,
    scored.balance_volatility_90d,
    scored.loan_to_90d_inflow_ratio,
    scored.payment_to_monthly_inflow_ratio,
    scored.balance_volatility_ratio,
    scored.loan_burden_quintile,
    scored.payment_burden_quintile,
    scored.volatility_quintile,
    scored.cashflow_stress_quintile,

    (
        scored.loan_burden_quintile
        + scored.payment_burden_quintile
        + scored.volatility_quintile
        + scored.cashflow_stress_quintile
    ) AS risk_proxy_score,

    CASE
        WHEN (
            scored.loan_burden_quintile
            + scored.payment_burden_quintile
            + scored.volatility_quintile
            + scored.cashflow_stress_quintile
        ) >= 16
        THEN 'HIGH'

        WHEN (
            scored.loan_burden_quintile
            + scored.payment_burden_quintile
            + scored.volatility_quintile
            + scored.cashflow_stress_quintile
        ) >= 12
        THEN 'MEDIUM_HIGH'

        WHEN (
            scored.loan_burden_quintile
            + scored.payment_burden_quintile
            + scored.volatility_quintile
            + scored.cashflow_stress_quintile
        ) >= 8
        THEN 'MEDIUM'

        ELSE 'LOW'
    END AS risk_proxy_band

FROM (
    SELECT
        f.*,

        NTILE(5) OVER (
            ORDER BY f.loan_to_90d_inflow_ratio
        ) AS loan_burden_quintile,

        NTILE(5) OVER (
            ORDER BY f.payment_to_monthly_inflow_ratio
        ) AS payment_burden_quintile,

        NTILE(5) OVER (
            ORDER BY f.balance_volatility_ratio
        ) AS volatility_quintile,

        NTILE(5) OVER (
            ORDER BY f.net_cashflow_90d DESC
        ) AS cashflow_stress_quintile

    FROM vw_credit_risk_features_90d f

    WHERE f.transactions_90d > 0
      AND f.inflow_90d > 0
      AND f.loan_to_90d_inflow_ratio IS NOT NULL
      AND f.payment_to_monthly_inflow_ratio IS NOT NULL
      AND f.balance_volatility_ratio IS NOT NULL
) scored;

SELECT
    risk_proxy_band,
    COUNT(*) AS loans,
    ROUND(AVG(risk_proxy_score), 2) AS avg_risk_proxy_score,
    ROUND(AVG(loan_amount), 2) AS avg_loan_amount,
    ROUND(AVG(payment_to_monthly_inflow_ratio), 4) AS avg_payment_burden_ratio,
    ROUND(AVG(net_cashflow_90d), 2) AS avg_net_cashflow_90d
FROM vw_loan_risk_proxy
GROUP BY risk_proxy_band
ORDER BY
    FIELD(
        risk_proxy_band,
        'HIGH',
        'MEDIUM_HIGH',
        'MEDIUM',
        'LOW'
    );


-- ============================================================================
-- 07.9 Risk Proxy vs Source Loan Status
-- No undocumented status semantics are assumed.
-- ============================================================================

SELECT
    risk_proxy_band,
    loan_status,
    COUNT(*) AS loans,
    ROUND(AVG(risk_proxy_score), 2) AS avg_risk_proxy_score,
    ROUND(AVG(loan_amount), 2) AS avg_loan_amount
FROM vw_loan_risk_proxy
GROUP BY
    risk_proxy_band,
    loan_status
ORDER BY
    FIELD(
        risk_proxy_band,
        'HIGH',
        'MEDIUM_HIGH',
        'MEDIUM',
        'LOW'
    ),
    loan_status;


-- ============================================================================
-- 07.10 Highest Financial-Stress Loan Candidates
-- ============================================================================

SELECT
    loan_id,
    account_key,
    loan_date,
    loan_amount,
    loan_status,
    transactions_90d,
    inflow_90d,
    outflow_90d,
    net_cashflow_90d,
    avg_balance_90d,
    balance_volatility_90d,
    loan_to_90d_inflow_ratio,
    payment_to_monthly_inflow_ratio,
    balance_volatility_ratio,
    risk_proxy_score,
    risk_proxy_band
FROM vw_loan_risk_proxy
ORDER BY
    risk_proxy_score DESC,
    payment_to_monthly_inflow_ratio DESC,
    loan_amount DESC
LIMIT 50;


-- ============================================================================
-- 07.11 Transaction Anomaly Candidates
-- Business-rule signal only; not labelled as confirmed fraud.
-- ============================================================================

CREATE VIEW vw_transaction_anomaly_candidates AS
SELECT
    sequence_data.trans_id,
    sequence_data.account_key,
    sequence_data.full_date,
    sequence_data.amount,
    sequence_data.previous_amount,

    ROUND(
        sequence_data.amount
        / NULLIF(sequence_data.previous_amount, 0),
        2
    ) AS amount_ratio,

    sequence_data.balance,
    sequence_data.cashflow_direction,
    sequence_data.operation

FROM (
    SELECT
        ft.trans_id,
        ft.account_key,
        dd.full_date,
        ft.amount,
        ft.balance,
        ft.cashflow_direction,
        ft.operation,

        LAG(ft.amount) OVER (
            PARTITION BY ft.account_key
            ORDER BY
                dd.full_date,
                ft.trans_id
        ) AS previous_amount

    FROM fact_transactions ft
    JOIN dim_date dd
        ON ft.date_key = dd.date_key
) sequence_data

WHERE sequence_data.previous_amount IS NOT NULL
  AND sequence_data.previous_amount > 0
  AND sequence_data.amount >= sequence_data.previous_amount * 5;

SELECT *
FROM vw_transaction_anomaly_candidates
ORDER BY
    amount_ratio DESC,
    amount DESC
LIMIT 100;


-- ============================================================================
-- 07.12 Anomaly Candidate Summary
-- ============================================================================

SELECT
    COUNT(*) AS anomaly_candidates,
    COUNT(DISTINCT account_key) AS affected_accounts,
    ROUND(AVG(amount_ratio), 2) AS avg_amount_ratio,
    ROUND(MAX(amount_ratio), 2) AS max_amount_ratio,
    ROUND(SUM(amount), 2) AS anomaly_candidate_volume
FROM vw_transaction_anomaly_candidates;


-- ============================================================================
-- 07.13 District-Level Financial Performance
-- ============================================================================

CREATE VIEW vw_district_financial_performance AS
SELECT
    activity.district_key,
    activity.accounts,
    activity.transaction_count,
    ROUND(activity.total_inflow, 2) AS total_inflow,
    ROUND(activity.total_outflow, 2) AS total_outflow,
    ROUND(activity.net_cashflow, 2) AS net_cashflow,
    ROUND(activity.avg_balance, 2) AS avg_balance,
    COALESCE(loans.loan_count, 0) AS loan_count,
    ROUND(COALESCE(loans.loan_amount, 0), 2) AS loan_amount

FROM (
    SELECT
        da.district_key,
        COUNT(DISTINCT ma.account_key) AS accounts,
        SUM(ma.transaction_count) AS transaction_count,
        SUM(ma.total_inflow) AS total_inflow,
        SUM(ma.total_outflow) AS total_outflow,
        SUM(ma.net_cashflow) AS net_cashflow,
        AVG(ma.avg_balance) AS avg_balance
    FROM mart_account_monthly ma
    JOIN dim_account da
        ON ma.account_key = da.account_key
    GROUP BY da.district_key
) activity

LEFT JOIN (
    SELECT
        da.district_key,
        COUNT(*) AS loan_count,
        SUM(fl.loan_amount) AS loan_amount
    FROM fact_loans fl
    JOIN dim_account da
        ON fl.account_key = da.account_key
    GROUP BY da.district_key
) loans
    ON activity.district_key = loans.district_key;

SELECT *
FROM vw_district_financial_performance
ORDER BY total_inflow DESC;


-- ============================================================================
-- 07.14 Top Districts by Financial Activity
-- ============================================================================

SELECT
    district_key,
    accounts,
    transaction_count,
    total_inflow,
    total_outflow,
    net_cashflow,
    avg_balance,
    loan_count,
    loan_amount
FROM vw_district_financial_performance
ORDER BY total_inflow DESC
LIMIT 20;


-- ============================================================================
-- 07.15 Executive Insight Summary
-- ============================================================================

SELECT
    'Total Transactions' AS metric,
    CAST(total_transactions AS CHAR) AS metric_value
FROM vw_executive_financial_kpis

UNION ALL

SELECT
    'Active Accounts',
    CAST(active_accounts AS CHAR)
FROM vw_executive_financial_kpis

UNION ALL

SELECT
    'Transaction Volume',
    CAST(transaction_volume AS CHAR)
FROM vw_executive_financial_kpis

UNION ALL

SELECT
    'Net Cashflow',
    CAST(net_cashflow AS CHAR)
FROM vw_executive_financial_kpis

UNION ALL

SELECT
    'Loan Portfolio Amount',
    CAST(loan_portfolio_amount AS CHAR)
FROM vw_executive_financial_kpis

UNION ALL

SELECT
    'High Risk Proxy Loans',
    CAST(
        (
            SELECT COUNT(*)
            FROM vw_loan_risk_proxy
            WHERE risk_proxy_band = 'HIGH'
        )
        AS CHAR
    )

UNION ALL

SELECT
    'Transaction Anomaly Candidates',
    CAST(
        (
            SELECT COUNT(*)
            FROM vw_transaction_anomaly_candidates
        )
        AS CHAR
    )

UNION ALL

SELECT
    'Governance Pass Rate %',
    CAST(
        (
            SELECT ROUND(
                100 * passed_tests / NULLIF(total_tests, 0),
                2
            )
            FROM governance_test_run
            ORDER BY test_run_id DESC
            LIMIT 1
        )
        AS CHAR
    );


-- ============================================================================
-- 07.16 Export-Ready Dataset - Executive KPIs
-- ============================================================================

SELECT *
FROM vw_executive_financial_kpis;


-- ============================================================================
-- 07.17 Export-Ready Dataset - Monthly Trends
-- ============================================================================

SELECT *
FROM vw_monthly_financial_trends
ORDER BY year_month_label;


-- ============================================================================
-- 07.18 Export-Ready Dataset - Account Segments
-- ============================================================================

SELECT *
FROM vw_account_segmentation
ORDER BY
    account_segment,
    total_inflow DESC;


-- ============================================================================
-- 07.19 Export-Ready Dataset - Loan Risk Proxy
-- ============================================================================

SELECT *
FROM vw_loan_risk_proxy
ORDER BY
    risk_proxy_score DESC,
    loan_amount DESC;


-- ============================================================================
-- 07.20 Export-Ready Dataset - Loan Portfolio
-- ============================================================================

SELECT *
FROM vw_loan_portfolio_summary
ORDER BY total_loan_amount DESC;


-- ============================================================================
-- 07.21 Final Business Insights Validation
-- ============================================================================

SELECT
    'Executive KPI View Available' AS validation_check,
    CASE
        WHEN (SELECT COUNT(*) FROM vw_executive_financial_kpis) = 1
        THEN 'PASS'
        ELSE 'FAIL'
    END AS validation_status

UNION ALL

SELECT
    'Monthly Financial Trends Available',
    CASE
        WHEN (SELECT COUNT(*) FROM vw_monthly_financial_trends) > 0
        THEN 'PASS'
        ELSE 'FAIL'
    END

UNION ALL

SELECT
    'Account Segmentation Coverage',
    CASE
        WHEN (SELECT COUNT(*) FROM vw_account_segmentation) > 0
        THEN 'PASS'
        ELSE 'FAIL'
    END

UNION ALL

SELECT
    'Loan Risk Proxy Available',
    CASE
        WHEN (SELECT COUNT(*) FROM vw_loan_risk_proxy) > 0
        THEN 'PASS'
        ELSE 'REVIEW'
    END

UNION ALL

SELECT
    'Transaction Anomaly View Available',
    CASE
        WHEN EXISTS (
            SELECT 1
            FROM information_schema.views
            WHERE table_schema = 'banking_financial_dw'
              AND table_name = 'vw_transaction_anomaly_candidates'
        )
        THEN 'PASS'
        ELSE 'FAIL'
    END;


-- ============================================================================
-- 07.22 Final Business Insights Conclusions
-- ============================================================================

/*
BUSINESS ANALYTICS LAYER
------------------------
The SQL project is closed with an executive analytical layer built
on top of the governed financial data warehouse.

EXECUTIVE KPIs
--------------
The module exposes:
- transaction volume
- active accounts
- inflows / outflows
- net cashflow
- average balances
- loan portfolio size
- average loan amount
- scheduled loan value

FINANCIAL TRENDS
----------------
Monthly cashflow performance includes:
- active accounts
- transaction counts
- inflows
- outflows
- net cashflow
- month-over-month change
- month-over-month percentage change

ACCOUNT SEGMENTATION
--------------------
Accounts are segmented using financial and behavioral quintiles:
- HIGH_VALUE
- HIGH_INFLOW
- HIGH_ACTIVITY_LOW_BALANCE
- CASHFLOW_STRESS
- STANDARD

CREDIT ANALYTICS
----------------
Point-in-time credit features use only transactions from the
90 days preceding each loan date.

This explicitly prevents post-loan data leakage.

RISK PROXY
----------
A transparent financial-stress proxy combines:
- loan burden
- payment burden
- balance volatility
- pre-loan net cashflow

The proxy is a portfolio analytical heuristic and is NOT presented
as a validated production credit score.

ANOMALY ANALYTICS
-----------------
Large transaction jumps are surfaced as ANOMALY CANDIDATES.
They are not labelled as confirmed fraud.

GEOGRAPHIC ANALYTICS
--------------------
District-level performance combines account activity, cashflow,
balances and loan exposure.

GOVERNANCE CONNECTION
---------------------
The executive summary also references the latest governance test
pass rate, connecting analytical outputs to data reliability.

MAIN LESSON
-----------
Advanced SQL creates value when technical capabilities are connected
to interpretable business questions.

This project demonstrates the full path from:
source data
-> profiling
-> advanced analytics
-> performance engineering
-> dimensional modeling
-> production SQL
-> governance
-> executive financial insights.
*/
