/*
Project: Banking Risk & Financial Intelligence
Module: 01.2 - Data Quality Profiling
File: 02_data_quality_profiling.sql

Objective:
Assess structural, referential, temporal and financial
data quality before analytical modelling.

Database:
MySQL 8.0.43
*/

USE banking_financial_sql;

-- ============================================================================
-- 1. Comprobar duplicados en claves primarias
-- ============================================================================

SELECT
    account_id,
    COUNT(*) AS duplicate_count
FROM account
GROUP BY account_id
HAVING COUNT(*) > 1;

SELECT
    card_id,
    COUNT(*) AS duplicate_count
FROM card
GROUP BY card_id
HAVING COUNT(*) > 1;

SELECT
    client_id,
    COUNT(*) AS duplicate_count
FROM client
GROUP BY client_id
HAVING COUNT(*) > 1;

SELECT
    disp_id,
    COUNT(*) AS duplicate_count
FROM disp
GROUP BY disp_id
HAVING COUNT(*) > 1;

SELECT
    loan_id,
    COUNT(*) AS duplicate_count
FROM loan
GROUP BY loan_id
HAVING COUNT(*) > 1;

SELECT
    order_id,
    COUNT(*) AS duplicate_count
FROM `order`
GROUP BY order_id
HAVING COUNT(*) > 1;

SELECT
    trans_id,
    COUNT(*) AS duplicate_count
FROM trans
GROUP BY trans_id
HAVING COUNT(*) > 1;

-- ============================================================================
-- 2. Perfil de NULLS en las tablas principales
-- ============================================================================


SELECT
    COUNT(*) AS total_rows,

    SUM(trans_id IS NULL) AS null_trans_id,
    SUM(account_id IS NULL) AS null_account_id,
    SUM(date IS NULL) AS null_date,
    SUM(type IS NULL) AS null_type,
    SUM(operation IS NULL) AS null_operation,
    SUM(amount IS NULL) AS null_amount,
    SUM(balance IS NULL) AS null_balance,
    SUM(k_symbol IS NULL) AS null_k_symbol,
    SUM(bank IS NULL) AS null_bank,
    SUM(account IS NULL) AS null_counterparty_account
FROM trans;

-- Préstamos --

SELECT
    COUNT(*) AS total_rows,

    SUM(loan_id IS NULL) AS null_loan_id,
    SUM(account_id IS NULL) AS null_account_id,
    SUM(date IS NULL) AS null_date,
    SUM(amount IS NULL) AS null_amount,
    SUM(duration IS NULL) AS null_duration,
    SUM(payments IS NULL) AS null_payments,
    SUM(status IS NULL) AS null_status
FROM loan;

-- Cuentas --

SELECT
    COUNT(*) AS total_rows,

    SUM(account_id IS NULL) AS null_account_id,
    SUM(district_id IS NULL) AS null_district_id,
    SUM(frequency IS NULL) AS null_frequency,
    SUM(date IS NULL) AS null_date
FROM account;

-- ============================================================================
-- 3. Integridad referencial
-- ============================================================================

-- Transacciones sin cuenta --

SELECT COUNT(*) AS orphan_transactions
FROM trans t
LEFT JOIN account a
    ON t.account_id = a.account_id
WHERE a.account_id IS NULL;

-- Préstamos sin cuenta --

SELECT COUNT(*) AS orphan_loans
FROM loan l
LEFT JOIN account a
    ON l.account_id = a.account_id
WHERE a.account_id IS NULL;

-- órdenes sin cuenta --
SELECT COUNT(*) AS orphan_orders
FROM `order` o
LEFT JOIN account a
    ON o.account_id = a.account_id
WHERE a.account_id IS NULL;

-- Disposiciones sin cuenta --
SELECT COUNT(*) AS orphan_dispositions_account
FROM disp d
LEFT JOIN account a
    ON d.account_id = a.account_id
WHERE a.account_id IS NULL;

-- Disposiciones sin cliente --
SELECT COUNT(*) AS orphan_dispositions_client
FROM disp d
LEFT JOIN client c
    ON d.client_id = c.client_id
WHERE c.client_id IS NULL;

-- Tarjetas sin disposición --
SELECT COUNT(*) AS orphan_cards
FROM card c
LEFT JOIN disp d
    ON c.disp_id = d.disp_id
WHERE d.disp_id IS NULL;


-- ============================================================================
-- 4. Cardinalidad de las relaciones
-- ============================================================================

-- Clientes por cuenta --
SELECT
    d.account_id,
    COUNT(DISTINCT d.client_id) AS client_count
FROM disp d
GROUP BY d.account_id
ORDER BY client_count DESC;

-- Resumen por cuenta --
SELECT
    client_count,
    COUNT(*) AS accounts
FROM (
    SELECT
        account_id,
        COUNT(DISTINCT client_id) AS client_count
    FROM disp
    GROUP BY account_id
) x
GROUP BY client_count
ORDER BY client_count;

-- ============================================================================
-- 5. Revisar categorías antes de imponer reglas
-- ============================================================================

SELECT
    type,
    COUNT(*) AS rows_count
FROM trans
GROUP BY type
ORDER BY rows_count DESC;

SELECT
    operation,
    COUNT(*) AS rows_count
FROM trans
GROUP BY operation
ORDER BY rows_count DESC;

SELECT
    k_symbol,
    COUNT(*) AS rows_count
FROM trans
GROUP BY k_symbol
ORDER BY rows_count DESC;

SELECT
    status,
    COUNT(*) AS loans
FROM loan
GROUP BY status
ORDER BY status;


SELECT
    type,
    COUNT(*) AS dispositions
FROM disp
GROUP BY type;

SELECT
    frequency,
    COUNT(*) AS accounts
FROM account
GROUP BY frequency;

-- ============================================================================
-- 6. Calidad de importes en transacciones
-- ============================================================================

-- Primeros valores estadísticos --
SELECT
    COUNT(*) AS total_transactions,

    MIN(amount) AS min_amount,
    MAX(amount) AS max_amount,
    AVG(amount) AS avg_amount,

    MIN(balance) AS min_balance,
    MAX(balance) AS max_balance,
    AVG(balance) AS avg_balance
FROM trans;

-- Importes nulos o ceros --
SELECT
    COUNT(*) AS non_positive_amounts
FROM trans
WHERE amount <= 0;

SELECT *
FROM trans
WHERE amount <= 0
ORDER BY amount
LIMIT 100;

-- ============================================================================
-- 7. Distribución y posibles outliers
-- ============================================================================

SELECT
    MIN(amount) AS min_amount,
    MAX(amount) AS max_amount,
    AVG(amount) AS avg_amount,
    STDDEV_POP(amount) AS stddev_amount
FROM trans;

-- Desviaciones estándar --
WITH stats AS (
    SELECT
        AVG(amount) AS avg_amount,
        STDDEV_POP(amount) AS std_amount
    FROM trans
)

SELECT
    t.trans_id,
    t.account_id,
    t.date,
    t.amount,
    t.balance,
    ROUND(
        (t.amount - s.avg_amount) / NULLIF(s.std_amount, 0),
        2
    ) AS z_score
FROM trans t
CROSS JOIN stats s
WHERE ABS(
    (t.amount - s.avg_amount) / NULLIF(s.std_amount, 0)
) > 4
ORDER BY ABS(
    (t.amount - s.avg_amount) / NULLIF(s.std_amount, 0)
) DESC;


-- ============================================================================
-- 8. Calidad de saldos
-- ============================================================================

SELECT
    account_id,
    MIN(balance) AS minimum_balance
FROM trans
GROUP BY account_id
HAVING MIN(balance) < 0
ORDER BY minimum_balance;

-- ============================================================================
-- 9. Perfil temporal
-- ============================================================================

-- Rango temporal de transacciones --

SELECT
    MIN(date) AS first_transaction,
    MAX(date) AS last_transaction,
    DATEDIFF(MAX(date), MIN(date)) AS covered_days
FROM trans;

-- Rango de apertura de cuentas --
SELECT
    MIN(date) AS first_account,
    MAX(date) AS last_account
FROM account;

-- Rango de préstamos --

SELECT
    MIN(date) AS first_loan,
    MAX(date) AS last_loan
FROM loan;

-- ============================================================================
-- 10. Transacciones anteriores a la creación de la cuenta
-- ============================================================================

SELECT
    COUNT(*) AS transactions_before_account_opening
FROM trans t
JOIN account a
    ON t.account_id = a.account_id
WHERE t.date < a.date;

SELECT
    t.account_id,
    a.date AS account_open_date,
    MIN(t.date) AS first_transaction
FROM trans t
JOIN account a
    ON t.account_id = a.account_id
GROUP BY
    t.account_id,
    a.date
HAVING MIN(t.date) < a.date
ORDER BY first_transaction;

-- ============================================================================
-- 11. Préstamos anteriores a la apertura de la cuenta
-- ============================================================================

SELECT
    COUNT(*) AS loans_before_account_opening
FROM loan l
JOIN account a
    ON l.account_id = a.account_id
WHERE l.date < a.date;

-- ============================================================================
-- 12. Coherencia económica del préstamo
-- ============================================================================

SELECT
    MIN(amount) AS min_amount,
    MAX(amount) AS max_amount,
    AVG(amount) AS avg_amount,

    MIN(duration) AS min_duration,
    MAX(duration) AS max_duration,
    AVG(duration) AS avg_duration,

    MIN(payments) AS min_payment,
    MAX(payments) AS max_payment,
    AVG(payments) AS avg_payment
FROM loan;


-- Buscando valores no positivos --
SELECT *
FROM loan
WHERE amount <= 0
   OR duration <= 0
   OR payments <= 0;

-- ============================================================================
-- 13. Amount vs duration x payments
-- ============================================================================

-- Reconciliación financiera --
SELECT
    loan_id,
    account_id,
    amount,
    duration,
    payments,

    duration * payments AS calculated_total,

    amount - (duration * payments) AS difference

FROM loan
ORDER BY ABS(
    amount - (duration * payments)
) DESC;

-- Resumen -- 

SELECT
    COUNT(*) AS total_loans,

    SUM(
        amount = duration * payments
    ) AS exact_matches,

    SUM(
        amount <> duration * payments
    ) AS mismatches

FROM loan;


-- ============================================================================
-- 14. Distribución del estado de préstamo
-- ============================================================================

SELECT
    status,
    COUNT(*) AS loans,
    ROUND(
        100 * COUNT(*) / SUM(COUNT(*)) OVER (),
        2
    ) AS percentage
FROM loan
GROUP BY status
ORDER BY status;

-- ============================================================================
-- 15. Distribución del estado de préstamo
-- ============================================================================

SELECT
    account_id,
    COUNT(*) AS loan_count,
    SUM(amount) AS total_borrowed
FROM loan
GROUP BY account_id
HAVING COUNT(*) > 1
ORDER BY loan_count DESC, total_borrowed DESC;

-- ============================================================================
-- 16. Cuentas sin ninguna transacción
-- ============================================================================

SELECT
    COUNT(*) AS accounts_without_transactions
FROM account a
LEFT JOIN trans t
    ON a.account_id = t.account_id
WHERE t.account_id IS NULL;

-- ¿Cualés son las cuentas? --
SELECT
    a.account_id,
    a.date,
    a.frequency
FROM account a
LEFT JOIN trans t
    ON a.account_id = t.account_id
WHERE t.account_id IS NULL;

-- ============================================================================
-- 17. Cuentas sin ninguna transacción
-- ============================================================================

SELECT
    COUNT(*) AS clients_without_account
FROM client c
LEFT JOIN disp d
    ON c.client_id = d.client_id
WHERE d.client_id IS NULL;

-- ============================================================================
-- 18. Accounts without owner
-- ============================================================================

-- disp.type --
SELECT
    type,
    COUNT(*)
FROM disp
GROUP BY type;

-- categoría owner --
SELECT
    a.account_id
FROM account a
LEFT JOIN disp d
    ON a.account_id = d.account_id
   AND d.type = 'OWNER'
WHERE d.disp_id IS NULL;

-- ============================================================================
-- 19. Tarjetas sin titular / disponente válido
-- ============================================================================

SELECT
    c.card_id,
    c.disp_id
FROM card c
LEFT JOIN disp d
    ON c.disp_id = d.disp_id
WHERE d.disp_id IS NULL;

-- ============================================================================
-- 20. Crear nuestra tabla profesional de auditoría
-- ============================================================================

-- Data Quality Scorecard --

DROP TABLE IF EXISTS dq_check_results;

CREATE TABLE dq_check_results (
    check_id INT AUTO_INCREMENT PRIMARY KEY,
    check_timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    domain VARCHAR(50),
    check_name VARCHAR(150),
    affected_rows BIGINT,
    severity VARCHAR(20),
    status VARCHAR(10)
);

-- ============================================================================
-- 21. Insertar controles automáticos
-- ============================================================================

-- Transacciones huérfanas --
INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Referential Integrity',
    'Transactions without valid account',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM trans t
LEFT JOIN account a
    ON t.account_id = a.account_id
WHERE a.account_id IS NULL;

-- Préstamos huérfanos --

INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Referential Integrity',
    'Loans without valid account',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM loan l
LEFT JOIN account a
    ON l.account_id = a.account_id
WHERE a.account_id IS NULL;


-- Tarjetas huérfanas --

INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Referential Integrity',
    'Cards without valid disposition',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM card c
LEFT JOIN disp d
    ON c.disp_id = d.disp_id
WHERE d.disp_id IS NULL;


-- Transacciones anteriores a apertura
INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Temporal Integrity',
    'Transactions before account opening',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM trans t
JOIN account a
    ON t.account_id = a.account_id
WHERE t.date < a.date;

-- Préstamos anteriores a apertura --

INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Temporal Integrity',
    'Loans before account opening',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM loan l
JOIN account a
    ON l.account_id = a.account_id
WHERE l.date < a.date;

-- Importes de préstamo no positivos --

INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Financial Integrity',
    'Loans with invalid amount',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM loan
WHERE amount <= 0;

-- Duración inválida

INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Financial Integrity',
    'Loans with invalid duration',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM loan
WHERE duration <= 0;

-- Pago inválido --

INSERT INTO dq_check_results
(
    domain,
    check_name,
    affected_rows,
    severity,
    status
)

SELECT
    'Financial Integrity',
    'Loans with invalid payment',
    COUNT(*),
    'HIGH',
    CASE
        WHEN COUNT(*) = 0 THEN 'PASS'
        ELSE 'FAIL'
    END
FROM loan
WHERE payments <= 0;

-- ============================================================================
-- 22. Mostrar el Data Quality Scoredcard
-- ============================================================================

SELECT
    domain,
    check_name,
    affected_rows,
    severity,
    status
FROM dq_check_results
ORDER BY
    CASE severity
        WHEN 'HIGH' THEN 1
        WHEN 'MEDIUM' THEN 2
        ELSE 3
    END,
    domain,
    check_name;


-- Y ahora se resume de esta manera --

SELECT
    status,
    COUNT(*) AS checks,
    SUM(affected_rows) AS affected_rows
FROM dq_check_results
GROUP BY status;


-- ============================================================================
-- 23. Calcular un DQ Pass Rate
-- ============================================================================

SELECT
    COUNT(*) AS total_checks,

    SUM(status = 'PASS') AS passed_checks,

    SUM(status = 'FAIL') AS failed_checks,

    ROUND(
        100 * SUM(status = 'PASS') / COUNT(*),
        2
    ) AS dq_pass_rate_pct

FROM dq_check_results;


-- ============================================================================
-- 24. Añadir un control de severidad
-- ============================================================================

SELECT
    severity,
    COUNT(*) AS checks,
    SUM(affected_rows) AS affected_rows
FROM dq_check_results
GROUP BY severity
ORDER BY
    FIELD(severity, 'HIGH', 'MEDIUM', 'LOW');
    
    
