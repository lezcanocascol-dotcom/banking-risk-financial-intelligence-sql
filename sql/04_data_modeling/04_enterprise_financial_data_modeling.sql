-- ============================================================================
-- Project: Banking Risk & Financial Intelligence
-- Module: 04 - Enterprise Financial Data Modeling
-- File: 04_enterprise_financial_data_modeling.sql
-- Database: MySQL 8.0.43
-- ============================================================================
--
-- Objective:
-- Transform the operational banking schema (banking_financial_sql)
-- into an analytical data warehouse using dimensions, facts,
-- surrogate keys, a bridge table, SCD Type 2 and reconciliation checks.
--
-- Source:
-- banking_financial_sql
--
-- Target:
-- banking_financial_dw
-- ============================================================================


-- ============================================================================
-- 04.1 Create / Select Analytical Data Warehouse
-- ============================================================================

CREATE DATABASE IF NOT EXISTS banking_financial_dw
CHARACTER SET utf8mb4
COLLATE utf8mb4_0900_ai_ci;

USE banking_financial_dw;

-- The dataset spans more than 1,000 days.
-- Increase recursive CTE depth for Dim_Date generation.
SET SESSION cte_max_recursion_depth = 10000;


-- ============================================================================
-- 04.2 Clean Previous Analytical Objects
-- ============================================================================

DROP VIEW IF EXISTS vw_loan_portfolio;
DROP VIEW IF EXISTS vw_account_monthly_performance;

DROP TABLE IF EXISTS fact_loans;
DROP TABLE IF EXISTS fact_transactions;
DROP TABLE IF EXISTS dim_card;
DROP TABLE IF EXISTS bridge_account_client;
DROP TABLE IF EXISTS dim_account;
DROP TABLE IF EXISTS dim_client;
DROP TABLE IF EXISTS dim_district;
DROP TABLE IF EXISTS dim_date;

DROP PROCEDURE IF EXISTS sp_refresh_dim_account_scd2;


-- ============================================================================
-- 04.3 Dimension - Date
-- ============================================================================

CREATE TABLE dim_date (
    date_key INT PRIMARY KEY,
    full_date DATE NOT NULL UNIQUE,
    calendar_year SMALLINT NOT NULL,
    calendar_quarter TINYINT NOT NULL,
    calendar_month TINYINT NOT NULL,
    month_name VARCHAR(15) NOT NULL,
    year_month CHAR(7) NOT NULL,
    day_of_month TINYINT NOT NULL,
    day_of_week TINYINT NOT NULL,
    day_name VARCHAR(15) NOT NULL,
    is_weekend BOOLEAN NOT NULL
);

INSERT INTO dim_date (
    date_key,
    full_date,
    calendar_year,
    calendar_quarter,
    calendar_month,
    month_name,
    year_month,
    day_of_month,
    day_of_week,
    day_name,
    is_weekend
)
WITH RECURSIVE date_series AS (
    SELECT
        LEAST(
            (SELECT MIN(`date`) FROM banking_financial_sql.trans),
            (SELECT MIN(`date`) FROM banking_financial_sql.account),
            (SELECT MIN(`date`) FROM banking_financial_sql.loan)
        ) AS full_date

    UNION ALL

    SELECT
        full_date + INTERVAL 1 DAY
    FROM date_series
    WHERE full_date <
        GREATEST(
            (SELECT MAX(`date`) FROM banking_financial_sql.trans),
            (SELECT MAX(`date`) FROM banking_financial_sql.account),
            (SELECT MAX(`date`) FROM banking_financial_sql.loan)
        )
)
SELECT
    CAST(DATE_FORMAT(full_date, '%Y%m%d') AS UNSIGNED) AS date_key,
    full_date,
    YEAR(full_date) AS calendar_year,
    QUARTER(full_date) AS calendar_quarter,
    MONTH(full_date) AS calendar_month,
    MONTHNAME(full_date) AS month_name,
    DATE_FORMAT(full_date, '%Y-%m') AS year_month,
    DAY(full_date) AS day_of_month,
    DAYOFWEEK(full_date) AS day_of_week,
    DAYNAME(full_date) AS day_name,
    CASE
        WHEN DAYOFWEEK(full_date) IN (1, 7) THEN TRUE
        ELSE FALSE
    END AS is_weekend
FROM date_series;

SELECT
    MIN(full_date) AS first_date,
    MAX(full_date) AS last_date,
    COUNT(*) AS calendar_days
FROM dim_date;


-- ============================================================================
-- 04.4 Dimension - District
-- ============================================================================
--
-- The portfolio only requires a reliable district natural key.
-- We derive the key from account/client because those fields are already
-- normalized as district_id in the imported schema.
-- ============================================================================

CREATE TABLE dim_district (
    district_key INT AUTO_INCREMENT PRIMARY KEY,
    district_id INT NOT NULL,
    UNIQUE KEY uq_dim_district (district_id)
);

INSERT INTO dim_district (district_id)
SELECT district_id
FROM (
    SELECT district_id
    FROM banking_financial_sql.account

    UNION

    SELECT district_id
    FROM banking_financial_sql.client
) d
WHERE district_id IS NOT NULL;

SELECT *
FROM dim_district
ORDER BY district_id;


-- ============================================================================
-- 04.5 Dimension - Client
-- ============================================================================

CREATE TABLE dim_client (
    client_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    client_id INT NOT NULL,
    district_key INT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    UNIQUE KEY uq_dim_client_client_id (client_id),
    INDEX idx_dim_client_district (district_key),

    CONSTRAINT fk_dim_client_district
        FOREIGN KEY (district_key)
        REFERENCES dim_district(district_key)
);

INSERT INTO dim_client (
    client_id,
    district_key
)
SELECT
    c.client_id,
    d.district_key
FROM banking_financial_sql.client c
LEFT JOIN dim_district d
    ON c.district_id = d.district_id;

SELECT *
FROM dim_client
LIMIT 100;


-- ============================================================================
-- 04.6 Dimension - Account / SCD Type 2
-- ============================================================================

CREATE TABLE dim_account (
    account_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    account_id INT NOT NULL,
    district_key INT,
    frequency VARCHAR(50),
    open_date DATE,
    valid_from DATE NOT NULL,
    valid_to DATE NOT NULL,
    is_current BOOLEAN NOT NULL,
    row_hash CHAR(64) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    INDEX idx_dim_account_natural (account_id),
    INDEX idx_dim_account_current (account_id, is_current),
    INDEX idx_dim_account_district (district_key),

    CONSTRAINT fk_dim_account_district
        FOREIGN KEY (district_key)
        REFERENCES dim_district(district_key)
);

INSERT INTO dim_account (
    account_id,
    district_key,
    frequency,
    open_date,
    valid_from,
    valid_to,
    is_current,
    row_hash
)
SELECT
    a.account_id,
    d.district_key,
    a.frequency,
    a.`date` AS open_date,
    a.`date` AS valid_from,
    '9999-12-31' AS valid_to,
    TRUE AS is_current,
    SHA2(
        CONCAT_WS(
            '|',
            COALESCE(CAST(a.district_id AS CHAR), ''),
            COALESCE(a.frequency, ''),
            COALESCE(CAST(a.`date` AS CHAR), '')
        ),
        256
    ) AS row_hash
FROM banking_financial_sql.account a
LEFT JOIN dim_district d
    ON a.district_id = d.district_id;

SELECT
    account_id,
    frequency,
    valid_from,
    valid_to,
    is_current,
    LEFT(row_hash, 15) AS hash_preview
FROM dim_account
LIMIT 100;


-- ============================================================================
-- 04.7 SCD Type 2 Refresh Procedure
-- ============================================================================

DELIMITER $$

CREATE PROCEDURE sp_refresh_dim_account_scd2()
BEGIN

    -- Expire changed current versions.
    UPDATE dim_account da
    JOIN banking_financial_sql.account a
        ON da.account_id = a.account_id
    SET
        da.valid_to = CURRENT_DATE - INTERVAL 1 DAY,
        da.is_current = FALSE
    WHERE da.is_current = TRUE
      AND da.row_hash <> SHA2(
            CONCAT_WS(
                '|',
                COALESCE(CAST(a.district_id AS CHAR), ''),
                COALESCE(a.frequency, ''),
                COALESCE(CAST(a.`date` AS CHAR), '')
            ),
            256
      );

    -- Insert missing current versions.
    INSERT INTO dim_account (
        account_id,
        district_key,
        frequency,
        open_date,
        valid_from,
        valid_to,
        is_current,
        row_hash
    )
    SELECT
        a.account_id,
        d.district_key,
        a.frequency,
        a.`date`,
        CURRENT_DATE,
        '9999-12-31',
        TRUE,
        SHA2(
            CONCAT_WS(
                '|',
                COALESCE(CAST(a.district_id AS CHAR), ''),
                COALESCE(a.frequency, ''),
                COALESCE(CAST(a.`date` AS CHAR), '')
            ),
            256
        )
    FROM banking_financial_sql.account a
    LEFT JOIN dim_district d
        ON a.district_id = d.district_id
    LEFT JOIN dim_account da
        ON a.account_id = da.account_id
       AND da.is_current = TRUE
    WHERE da.account_key IS NULL;

END$$

DELIMITER ;


-- ============================================================================
-- 04.8 Bridge - Account / Client
-- ============================================================================
-- Grain: One row per disposition relationship.
-- ============================================================================

CREATE TABLE bridge_account_client (
    bridge_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    disp_id INT NOT NULL,
    account_key BIGINT NOT NULL,
    client_key BIGINT NOT NULL,
    relationship_type VARCHAR(30),

    UNIQUE KEY uq_bridge_disposition (disp_id),
    INDEX idx_bridge_account (account_key),
    INDEX idx_bridge_client (client_key),

    CONSTRAINT fk_bridge_account
        FOREIGN KEY (account_key)
        REFERENCES dim_account(account_key),

    CONSTRAINT fk_bridge_client
        FOREIGN KEY (client_key)
        REFERENCES dim_client(client_key)
);

INSERT INTO bridge_account_client (
    disp_id,
    account_key,
    client_key,
    relationship_type
)
SELECT
    d.disp_id,
    da.account_key,
    dc.client_key,
    d.type
FROM banking_financial_sql.disp d
JOIN dim_account da
    ON d.account_id = da.account_id
   AND da.is_current = TRUE
JOIN dim_client dc
    ON d.client_id = dc.client_id;

SELECT
    relationship_type,
    COUNT(*) AS relationships
FROM bridge_account_client
GROUP BY relationship_type
ORDER BY relationships DESC;


-- ============================================================================
-- 04.9 Dimension - Card
-- ============================================================================

CREATE TABLE dim_card (
    card_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    card_id INT NOT NULL,
    disp_id INT,
    account_key BIGINT,
    client_key BIGINT,
    card_type VARCHAR(50),
    issued_date DATE,

    UNIQUE KEY uq_dim_card (card_id),
    INDEX idx_dim_card_account (account_key),
    INDEX idx_dim_card_client (client_key),

    CONSTRAINT fk_dim_card_account
        FOREIGN KEY (account_key)
        REFERENCES dim_account(account_key),

    CONSTRAINT fk_dim_card_client
        FOREIGN KEY (client_key)
        REFERENCES dim_client(client_key)
);

INSERT INTO dim_card (
    card_id,
    disp_id,
    account_key,
    client_key,
    card_type,
    issued_date
)
SELECT
    c.card_id,
    c.disp_id,
    bac.account_key,
    bac.client_key,
    c.type,
    c.issued
FROM banking_financial_sql.card c
LEFT JOIN bridge_account_client bac
    ON c.disp_id = bac.disp_id;

SELECT *
FROM dim_card
LIMIT 100;


-- ============================================================================
-- 04.10 Fact - Transactions
-- Grain: One row per banking transaction.
-- ============================================================================

CREATE TABLE fact_transactions (
    transaction_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    trans_id INT NOT NULL,
    account_key BIGINT NOT NULL,
    date_key INT NOT NULL,
    transaction_type VARCHAR(30),
    operation VARCHAR(50),
    k_symbol VARCHAR(50),
    amount DECIMAL(18,2),
    signed_amount DECIMAL(18,2),
    balance DECIMAL(18,2),
    cashflow_direction VARCHAR(10),
    bank VARCHAR(20),
    counterparty_account VARCHAR(50),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    UNIQUE KEY uq_fact_transaction (trans_id),
    INDEX idx_fact_trans_account_date (account_key, date_key),
    INDEX idx_fact_trans_date (date_key),

    CONSTRAINT fk_fact_trans_account
        FOREIGN KEY (account_key)
        REFERENCES dim_account(account_key),

    CONSTRAINT fk_fact_trans_date
        FOREIGN KEY (date_key)
        REFERENCES dim_date(date_key)
);

INSERT INTO fact_transactions (
    trans_id,
    account_key,
    date_key,
    transaction_type,
    operation,
    k_symbol,
    amount,
    signed_amount,
    balance,
    cashflow_direction,
    bank,
    counterparty_account
)
SELECT
    t.trans_id,
    da.account_key,
    dd.date_key,
    t.type,
    t.operation,
    t.k_symbol,
    t.amount,

    CASE
        WHEN t.type = 'PRIJEM' THEN t.amount
        WHEN t.type IN ('VYDAJ', 'VYBER') THEN -t.amount
        ELSE NULL
    END AS signed_amount,

    t.balance,

    CASE
        WHEN t.type = 'PRIJEM' THEN 'INFLOW'
        WHEN t.type IN ('VYDAJ', 'VYBER') THEN 'OUTFLOW'
        ELSE 'OTHER'
    END AS cashflow_direction,

    t.bank,
    CAST(t.account AS CHAR)
FROM banking_financial_sql.trans t
JOIN dim_account da
    ON t.account_id = da.account_id
   AND t.`date` BETWEEN da.valid_from AND da.valid_to
JOIN dim_date dd
    ON t.`date` = dd.full_date;


-- ============================================================================
-- 04.11 Fact Transactions - Source Reconciliation
-- ============================================================================

SELECT
    (SELECT COUNT(*) FROM banking_financial_sql.trans) AS source_transactions,
    (SELECT COUNT(*) FROM fact_transactions) AS dw_transactions,
    CASE
        WHEN
            (SELECT COUNT(*) FROM banking_financial_sql.trans)
            =
            (SELECT COUNT(*) FROM fact_transactions)
        THEN 'PASS'
        ELSE 'FAIL'
    END AS row_count_status;

SELECT
    (SELECT ROUND(SUM(amount), 2)
     FROM banking_financial_sql.trans) AS source_amount,

    (SELECT ROUND(SUM(amount), 2)
     FROM fact_transactions) AS dw_amount,

    ROUND(
        (SELECT SUM(amount) FROM banking_financial_sql.trans)
        -
        (SELECT SUM(amount) FROM fact_transactions),
        2
    ) AS amount_difference;


-- ============================================================================
-- 04.12 Fact - Loans
-- Grain: One row per loan.
-- ============================================================================

CREATE TABLE fact_loans (
    loan_key BIGINT AUTO_INCREMENT PRIMARY KEY,
    loan_id INT NOT NULL,
    account_key BIGINT NOT NULL,
    date_key INT NOT NULL,
    loan_amount DECIMAL(18,2),
    duration_months INT,
    monthly_payment DECIMAL(18,2),
    scheduled_total DECIMAL(18,2),
    loan_status VARCHAR(10),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    UNIQUE KEY uq_fact_loan (loan_id),
    INDEX idx_fact_loan_account (account_key),
    INDEX idx_fact_loan_date (date_key),
    INDEX idx_fact_loan_status (loan_status),

    CONSTRAINT fk_fact_loan_account
        FOREIGN KEY (account_key)
        REFERENCES dim_account(account_key),

    CONSTRAINT fk_fact_loan_date
        FOREIGN KEY (date_key)
        REFERENCES dim_date(date_key)
);

INSERT INTO fact_loans (
    loan_id,
    account_key,
    date_key,
    loan_amount,
    duration_months,
    monthly_payment,
    scheduled_total,
    loan_status
)
SELECT
    l.loan_id,
    da.account_key,
    dd.date_key,
    l.amount,
    l.duration,
    l.payments,
    l.duration * l.payments,
    l.status
FROM banking_financial_sql.loan l
JOIN dim_account da
    ON l.account_id = da.account_id
   AND l.`date` BETWEEN da.valid_from AND da.valid_to
JOIN dim_date dd
    ON l.`date` = dd.full_date;


-- ============================================================================
-- 04.13 Fact Loans - Source Reconciliation
-- ============================================================================

SELECT
    (SELECT COUNT(*) FROM banking_financial_sql.loan) AS source_loans,
    (SELECT COUNT(*) FROM fact_loans) AS dw_loans,
    CASE
        WHEN
            (SELECT COUNT(*) FROM banking_financial_sql.loan)
            =
            (SELECT COUNT(*) FROM fact_loans)
        THEN 'PASS'
        ELSE 'FAIL'
    END AS row_count_status;

SELECT
    (SELECT ROUND(SUM(amount), 2)
     FROM banking_financial_sql.loan) AS source_loan_amount,

    (SELECT ROUND(SUM(loan_amount), 2)
     FROM fact_loans) AS dw_loan_amount,

    ROUND(
        (SELECT SUM(amount) FROM banking_financial_sql.loan)
        -
        (SELECT SUM(loan_amount) FROM fact_loans),
        2
    ) AS amount_difference;


-- ============================================================================
-- 04.14 Referential Integrity Tests
-- ============================================================================

SELECT
    'Orphan Transaction Accounts' AS validation_check,
    COUNT(*) AS affected_rows,
    CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS status
FROM fact_transactions ft
LEFT JOIN dim_account da
    ON ft.account_key = da.account_key
WHERE da.account_key IS NULL

UNION ALL

SELECT
    'Orphan Transaction Dates',
    COUNT(*),
    CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END
FROM fact_transactions ft
LEFT JOIN dim_date dd
    ON ft.date_key = dd.date_key
WHERE dd.date_key IS NULL

UNION ALL

SELECT
    'Orphan Loan Accounts',
    COUNT(*),
    CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END
FROM fact_loans fl
LEFT JOIN dim_account da
    ON fl.account_key = da.account_key
WHERE da.account_key IS NULL

UNION ALL

SELECT
    'Orphan Loan Dates',
    COUNT(*),
    CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END
FROM fact_loans fl
LEFT JOIN dim_date dd
    ON fl.date_key = dd.date_key
WHERE dd.date_key IS NULL;


-- ============================================================================
-- 04.15 Fact Grain Validation
-- ============================================================================

SELECT
    trans_id,
    COUNT(*) AS rows_per_transaction
FROM fact_transactions
GROUP BY trans_id
HAVING COUNT(*) > 1;

SELECT
    loan_id,
    COUNT(*) AS rows_per_loan
FROM fact_loans
GROUP BY loan_id
HAVING COUNT(*) > 1;


-- ============================================================================
-- 04.16 Analytical View - Account Monthly Performance
-- ============================================================================

CREATE VIEW vw_account_monthly_performance AS
SELECT
    ft.account_key,
    dd.calendar_year,
    dd.calendar_month,
    dd.year_month,

    COUNT(*) AS transaction_count,

    SUM(
        CASE
            WHEN ft.cashflow_direction = 'INFLOW'
            THEN ft.amount
            ELSE 0
        END
    ) AS total_inflow,

    SUM(
        CASE
            WHEN ft.cashflow_direction = 'OUTFLOW'
            THEN ft.amount
            ELSE 0
        END
    ) AS total_outflow,

    SUM(ft.signed_amount) AS net_cashflow,

    AVG(ft.balance) AS avg_balance,
    MIN(ft.balance) AS min_balance,
    MAX(ft.balance) AS max_balance

FROM fact_transactions ft
JOIN dim_date dd
    ON ft.date_key = dd.date_key
GROUP BY
    ft.account_key,
    dd.calendar_year,
    dd.calendar_month,
    dd.year_month;

SELECT *
FROM vw_account_monthly_performance
ORDER BY account_key, year_month
LIMIT 100;


-- ============================================================================
-- 04.17 Analytical View - Loan Portfolio
-- ============================================================================

CREATE VIEW vw_loan_portfolio AS
SELECT
    fl.loan_key,
    fl.loan_id,
    fl.account_key,
    dd.full_date AS loan_date,
    dd.calendar_year,
    fl.loan_amount,
    fl.duration_months,
    fl.monthly_payment,
    fl.scheduled_total,
    fl.loan_status,
    da.frequency,
    da.district_key
FROM fact_loans fl
JOIN dim_date dd
    ON fl.date_key = dd.date_key
JOIN dim_account da
    ON fl.account_key = da.account_key;

SELECT *
FROM vw_loan_portfolio
ORDER BY loan_date, loan_id
LIMIT 100;


-- ============================================================================
-- 04.18 Star Schema Validation Summary
-- ============================================================================

SELECT
    'Fact Transactions Row Count' AS validation_check,

    (SELECT COUNT(*)
     FROM banking_financial_sql.trans) AS source_value,

    (SELECT COUNT(*)
     FROM fact_transactions) AS dw_value,

    CASE
        WHEN
            (SELECT COUNT(*)
             FROM banking_financial_sql.trans)
            =
            (SELECT COUNT(*)
             FROM fact_transactions)
        THEN 'PASS'
        ELSE 'FAIL'
    END AS status

UNION ALL

SELECT
    'Fact Transactions Amount',

    ROUND(
        (SELECT SUM(amount)
         FROM banking_financial_sql.trans),
        2
    ),

    ROUND(
        (SELECT SUM(amount)
         FROM fact_transactions),
        2
    ),

    CASE
        WHEN
            ROUND(
                (SELECT SUM(amount)
                 FROM banking_financial_sql.trans),
                2
            )
            =
            ROUND(
                (SELECT SUM(amount)
                 FROM fact_transactions),
                2
            )
        THEN 'PASS'
        ELSE 'FAIL'
    END

UNION ALL

SELECT
    'Fact Loans Row Count',

    (SELECT COUNT(*)
     FROM banking_financial_sql.loan),

    (SELECT COUNT(*)
     FROM fact_loans),

    CASE
        WHEN
            (SELECT COUNT(*)
             FROM banking_financial_sql.loan)
            =
            (SELECT COUNT(*)
             FROM fact_loans)
        THEN 'PASS'
        ELSE 'FAIL'
    END

UNION ALL

SELECT
    'Fact Loans Amount',

    ROUND(
        (SELECT SUM(amount)
         FROM banking_financial_sql.loan),
        2
    ),

    ROUND(
        (SELECT SUM(loan_amount)
         FROM fact_loans),
        2
    ),

    CASE
        WHEN
            ROUND(
                (SELECT SUM(amount)
                 FROM banking_financial_sql.loan),
                2
            )
            =
            ROUND(
                (SELECT SUM(loan_amount)
                 FROM fact_loans),
                2
            )
        THEN 'PASS'
        ELSE 'FAIL'
    END;


-- ============================================================================
-- 04.19 Final Model Inventory
-- ============================================================================

SELECT
    table_name,
    table_rows,
    ROUND(data_length / 1024 / 1024, 2) AS data_mb,
    ROUND(index_length / 1024 / 1024, 2) AS index_mb,
    ROUND((data_length + index_length) / 1024 / 1024, 2) AS total_mb
FROM information_schema.tables
WHERE table_schema = 'banking_financial_dw'
ORDER BY table_rows DESC;


-- ============================================================================
-- 04.20 Final Data Modeling Conclusions
-- ============================================================================

/*

SOURCE MODEL
------------
Operational banking model with accounts, clients, dispositions,
transactions, loans, cards and districts.

ANALYTICAL MODEL
----------------
A dedicated analytical data warehouse was created using:

- Dim_Date
- Dim_District
- Dim_Client
- Dim_Account
- Dim_Card
- Bridge_Account_Client
- Fact_Transactions
- Fact_Loans

MODELING TECHNIQUES
-------------------
- Star schema
- Surrogate keys
- Natural keys
- Explicit fact grain
- Bridge table for account/client relationships
- SCD Type 2
- SHA2 change detection
- Referential integrity
- Fact/dimension indexes
- Source-to-target reconciliation
- Analytical views

FACT TRANSACTIONS GRAIN
-----------------------
One row per banking transaction.

FACT LOANS GRAIN
----------------
One row per loan.

SCD TYPE 2
----------
Account attributes can be historically versioned through:

- valid_from
- valid_to
- is_current
- row_hash

MAIN LESSON
-----------
The operational banking model was transformed into an analytical
architecture designed for historical analysis, financial reporting,
risk analytics and downstream BI consumption.

*/
