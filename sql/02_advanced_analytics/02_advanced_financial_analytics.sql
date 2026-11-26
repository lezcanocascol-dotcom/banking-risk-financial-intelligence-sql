-- ============================================================================
-- 02.1 Semantic layer de transacciones
-- ============================================================================

-- Comprobando categorías --
USE banking_financial_sql;

SELECT
    type,
    COUNT(*) AS transactions
FROM trans
GROUP BY type
ORDER BY transactions DESC;

-- Vista global --
DROP VIEW IF EXISTS vw_transactions_enriched;

CREATE VIEW vw_transactions_enriched AS
SELECT
    trans_id,
    account_id,
    `date`,
    type,
    operation,
    amount,
    balance,
    k_symbol,
    bank,
    account AS counterparty_account,

    CASE
        WHEN type = 'PRIJEM' THEN amount
        WHEN type IN ('VYDAJ', 'VYBER') THEN -amount
        ELSE NULL
    END AS signed_amount,

    CASE
        WHEN type = 'PRIJEM' THEN 'INFLOW'
        WHEN type IN ('VYDAJ', 'VYBER') THEN 'OUTFLOW'
        ELSE 'OTHER'
    END AS cashflow_direction,

    YEAR(`date`) AS transaction_year,
    MONTH(`date`) AS transaction_month,

    DATE_FORMAT(`date`, '%Y-%m-01') AS month_start

FROM trans;

-- Comprobación --

SELECT
    cashflow_direction,
    COUNT(*) AS transactions,
    ROUND(SUM(amount), 2) AS total_amount
FROM vw_transactions_enriched
GROUP BY cashflow_direction;


-- ============================================================================
-- 02.2 Cash flow mensual por cuenta
-- ============================================================================

WITH monthly_cashflow AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS month_start,

        SUM(
            CASE
                WHEN cashflow_direction = 'INFLOW'
                THEN amount
                ELSE 0
            END
        ) AS total_inflow,

        SUM(
            CASE
                WHEN cashflow_direction = 'OUTFLOW'
                THEN amount
                ELSE 0
            END
        ) AS total_outflow,

        SUM(signed_amount) AS net_cashflow,

        COUNT(*) AS transaction_count,

        AVG(amount) AS avg_transaction_amount

    FROM vw_transactions_enriched

    GROUP BY
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01')
)

SELECT *
FROM monthly_cashflow
ORDER BY
    account_id,
    month_start;
    
-- ============================================================================
-- 02.3 Running cash flow
-- ============================================================================

WITH monthly_cashflow AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS month_start,
        SUM(signed_amount) AS net_cashflow

    FROM vw_transactions_enriched

    GROUP BY
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01')
)

SELECT
    account_id,
    month_start,
    net_cashflow,

    SUM(net_cashflow) OVER (
        PARTITION BY account_id
        ORDER BY month_start
        ROWS BETWEEN UNBOUNDED PRECEDING
                 AND CURRENT ROW
    ) AS cumulative_cashflow

FROM monthly_cashflow
ORDER BY
    account_id,
    month_start;
    

-- ============================================================================
-- 02.4 Cambio mensual con LAG()
-- ============================================================================

WITH monthly_cashflow AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS month_start,
        SUM(signed_amount) AS net_cashflow

    FROM vw_transactions_enriched

    GROUP BY
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01')
),

cashflow_lag AS (

    SELECT
        account_id,
        month_start,
        net_cashflow,

        LAG(net_cashflow) OVER (
            PARTITION BY account_id
            ORDER BY month_start
        ) AS previous_month_cashflow

    FROM monthly_cashflow
)

SELECT
    account_id,
    month_start,
    net_cashflow,
    previous_month_cashflow,

    net_cashflow - previous_month_cashflow
        AS cashflow_change,

    ROUND(
        100 *
        (net_cashflow - previous_month_cashflow)
        /
        NULLIF(ABS(previous_month_cashflow), 0),
        2
    ) AS cashflow_change_pct

FROM cashflow_lag

ORDER BY
    account_id,
    month_start;

-- ============================================================================
-- 02.5 Media móvil
-- ============================================================================

WITH monthly_cashflow AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS month_start,
        SUM(signed_amount) AS net_cashflow

    FROM vw_transactions_enriched

    GROUP BY
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01')
)

SELECT
    account_id,
    month_start,
    net_cashflow,

    ROUND(
        AVG(net_cashflow) OVER (
            PARTITION BY account_id
            ORDER BY month_start
            ROWS BETWEEN 2 PRECEDING
                     AND CURRENT ROW
        ),
        2
    ) AS rolling_3m_avg,

    ROUND(
        STDDEV_POP(net_cashflow) OVER (
            PARTITION BY account_id
            ORDER BY month_start
            ROWS BETWEEN 2 PRECEDING
                     AND CURRENT ROW
        ),
        2
    ) AS rolling_3m_volatility

FROM monthly_cashflow

ORDER BY
    account_id,
    month_start;

-- ============================================================================
-- 02.6 Detectar deterioro financiero
-- ============================================================================
WITH monthly AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS month_start,
        SUM(signed_amount) AS net_cashflow

    FROM vw_transactions_enriched

    GROUP BY
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01')
),

features AS (

    SELECT
        account_id,
        month_start,
        net_cashflow,

        AVG(net_cashflow) OVER (
            PARTITION BY account_id
            ORDER BY month_start
            ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING
        ) AS previous_3m_avg

    FROM monthly
)

SELECT
    account_id,
    month_start,
    net_cashflow,

    ROUND(previous_3m_avg, 2)
        AS previous_3m_avg,

    ROUND(
        100 *
        (net_cashflow - previous_3m_avg)
        /
        NULLIF(ABS(previous_3m_avg), 0),
        2
    ) AS deviation_pct

FROM features

WHERE previous_3m_avg IS NOT NULL

  AND net_cashflow <
      previous_3m_avg * 0.60

ORDER BY deviation_pct;

-- ============================================================================
-- 02.7 Ranking de cuentas
-- ============================================================================

WITH account_metrics AS (

    SELECT
        account_id,

        SUM(
            CASE
                WHEN cashflow_direction = 'INFLOW'
                THEN amount
                ELSE 0
            END
        ) AS total_inflow,

        SUM(
            CASE
                WHEN cashflow_direction = 'OUTFLOW'
                THEN amount
                ELSE 0
            END
        ) AS total_outflow,

        AVG(balance) AS avg_balance,

        COUNT(*) AS transaction_count

    FROM vw_transactions_enriched

    GROUP BY account_id
)

SELECT
    account_id,
    ROUND(total_inflow, 2) AS total_inflow,
    ROUND(total_outflow, 2) AS total_outflow,
    ROUND(avg_balance, 2) AS avg_balance,
    transaction_count,

    RANK() OVER (
        ORDER BY total_inflow DESC
    ) AS income_rank,

    DENSE_RANK() OVER (
        ORDER BY avg_balance DESC
    ) AS balance_rank

FROM account_metrics;

-- ============================================================================
-- 02.8 Segmentación con NTILE()	
-- ============================================================================

WITH account_metrics AS (

    SELECT
        account_id,
        AVG(balance) AS avg_balance,
        SUM(amount) AS transaction_volume,
        COUNT(*) AS transaction_count

    FROM trans

    GROUP BY account_id
),

segments AS (

    SELECT
        *,

        NTILE(5) OVER (
            ORDER BY avg_balance
        ) AS balance_quintile,

        NTILE(5) OVER (
            ORDER BY transaction_volume
        ) AS volume_quintile

    FROM account_metrics
)

SELECT
    account_id,
    ROUND(avg_balance, 2) AS avg_balance,
    ROUND(transaction_volume, 2)
        AS transaction_volume,

    transaction_count,
    balance_quintile,
    volume_quintile,

    CASE
        WHEN balance_quintile = 5
         AND volume_quintile = 5
            THEN 'HIGH VALUE'

        WHEN balance_quintile <= 2
         AND volume_quintile >= 4
            THEN 'HIGH ACTIVITY / LOW BALANCE'

        WHEN balance_quintile <= 2
            THEN 'LOW BALANCE'

        ELSE 'STANDARD'
    END AS customer_segment

FROM segments

ORDER BY
    balance_quintile DESC,
    volume_quintile DESC;
    

-- ============================================================================
-- 02.9 Transaction velocity
-- ============================================================================

WITH transaction_sequence AS (

    SELECT
        trans_id,
        account_id,
        `date`,
        amount,

        LAG(`date`) OVER (
            PARTITION BY account_id
            ORDER BY `date`, trans_id
        ) AS previous_transaction_date,

        LAG(amount) OVER (
            PARTITION BY account_id
            ORDER BY `date`, trans_id
        ) AS previous_amount

    FROM trans
)

SELECT
    trans_id,
    account_id,
    `date`,
    amount,
    previous_transaction_date,
    previous_amount,

    DATEDIFF(
        `date`,
        previous_transaction_date
    ) AS days_since_previous_transaction,

    ROUND(
        amount /
        NULLIF(previous_amount, 0),
        2
    ) AS amount_ratio

FROM transaction_sequence

WHERE previous_transaction_date IS NOT NULL

ORDER BY
    account_id,
    `date`;
    

-- ============================================================================
-- 02.9B Detectar saltos anómalos de importe
-- ============================================================================

WITH transaction_sequence AS (

    SELECT
        trans_id,
        account_id,
        `date`,
        amount,

        LAG(amount) OVER w AS previous_amount

    FROM trans

    WINDOW w AS (
        PARTITION BY account_id
        ORDER BY `date`, trans_id
    )
)

SELECT
    trans_id,
    account_id,
    `date`,
    amount,
    previous_amount,

    ROUND(
        amount / NULLIF(previous_amount, 0),
        2
    ) AS amount_ratio

FROM transaction_sequence

WHERE previous_amount IS NOT NULL
  AND amount >= previous_amount * 5

ORDER BY amount_ratio DESC;

-- ============================================================================
-- 02.10 Cohort Analysis
-- ============================================================================

WITH account_cohort AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS cohort_month

    FROM account
),

transactions_monthly AS (

    SELECT
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01') AS activity_month,
        COUNT(*) AS transactions

    FROM trans

    GROUP BY
        account_id,
        DATE_FORMAT(`date`, '%Y-%m-01')
),

cohort_activity AS (

    SELECT
        a.account_id,
        a.cohort_month,
        t.activity_month,
        t.transactions,

        TIMESTAMPDIFF(
            MONTH,
            a.cohort_month,
            t.activity_month
        ) AS months_since_opening

    FROM account_cohort a

    JOIN transactions_monthly t
        ON a.account_id = t.account_id
)

SELECT
    cohort_month,
    months_since_opening,

    COUNT(DISTINCT account_id) AS active_accounts,

    SUM(transactions) AS transactions

FROM cohort_activity

GROUP BY
    cohort_month,
    months_since_opening

ORDER BY
    cohort_month,
    months_since_opening;
    
-- ============================================================================
-- 02.11 Credit Risk point-in-time
-- ============================================================================
    
WITH pre_loan_transactions AS (

    SELECT
        l.loan_id,
        l.account_id,
        l.`date` AS loan_date,
        l.amount AS loan_amount,
        l.duration,
        l.payments,
        l.status,

        t.trans_id,
        t.`date` AS transaction_date,
        t.amount AS transaction_amount,
        t.balance

    FROM loan l

    LEFT JOIN trans t
        ON l.account_id = t.account_id
       AND t.`date` < l.`date`
)

SELECT
    loan_id,
    account_id,
    loan_date,
    loan_amount,
    duration,
    payments,
    status,

    COUNT(trans_id) AS historical_transactions,

    ROUND(
        AVG(transaction_amount),
        2
    ) AS avg_transaction_amount,

    ROUND(
        AVG(balance),
        2
    ) AS avg_historical_balance,

    ROUND(
        MIN(balance),
        2
    ) AS min_historical_balance,

    ROUND(
        MAX(balance),
        2
    ) AS max_historical_balance

FROM pre_loan_transactions

GROUP BY
    loan_id,
    account_id,
    loan_date,
    loan_amount,
    duration,
    payments,
    status

ORDER BY loan_id;

-- ============================================================================
-- 02.12 Features de los 90 días previos al préstamo
-- ============================================================================

WITH pre_loan_90d AS (

    SELECT
        l.loan_id,
        l.account_id,
        l.`date` AS loan_date,
        l.amount AS loan_amount,
        l.status,

        t.trans_id,
        t.amount,
        t.balance,

        CASE
            WHEN t.type = 'PRIJEM'
            THEN t.amount
            ELSE 0
        END AS inflow,

        CASE
            WHEN t.type IN ('VYDAJ', 'VYBER')
            THEN t.amount
            ELSE 0
        END AS outflow

    FROM loan l

    LEFT JOIN trans t
        ON l.account_id = t.account_id

       AND t.`date` >=
           DATE_SUB(l.`date`, INTERVAL 90 DAY)

       AND t.`date` < l.`date`
)

SELECT
    loan_id,
    account_id,
    loan_date,
    loan_amount,
    status,

    COUNT(trans_id) AS transactions_90d,

    ROUND(SUM(inflow), 2) AS inflow_90d,

    ROUND(SUM(outflow), 2) AS outflow_90d,

    ROUND(
        SUM(inflow) - SUM(outflow),
        2
    ) AS net_cashflow_90d,

    ROUND(
        AVG(balance),
        2
    ) AS avg_balance_90d,

    ROUND(
        STDDEV_POP(balance),
        2
    ) AS balance_volatility_90d

FROM pre_loan_90d

GROUP BY
    loan_id,
    account_id,
    loan_date,
    loan_amount,
    status

ORDER BY loan_id;

-- ============================================================================
-- 02.13 Capacidad de pago
-- ============================================================================

WITH financial_capacity AS (

    SELECT
        l.loan_id,
        l.account_id,
        l.`date` AS loan_date,
        l.amount AS loan_amount,
        l.payments,
        l.status,

        AVG(t.balance) AS avg_balance_90d,

        SUM(
            CASE
                WHEN t.type = 'PRIJEM'
                THEN t.amount
                ELSE 0
            END
        ) AS inflow_90d

    FROM loan l

    LEFT JOIN trans t
        ON l.account_id = t.account_id

       AND t.`date` >=
           DATE_SUB(l.`date`, INTERVAL 90 DAY)

       AND t.`date` < l.`date`

    GROUP BY
        l.loan_id,
        l.account_id,
        l.`date`,
        l.amount,
        l.payments,
        l.status
)

SELECT
    loan_id,
    account_id,
    loan_amount,
    payments,
    status,

    ROUND(
        avg_balance_90d,
        2
    ) AS avg_balance_90d,

    ROUND(
        inflow_90d,
        2
    ) AS inflow_90d,

    ROUND(
        loan_amount /
        NULLIF(inflow_90d, 0),
        2
    ) AS loan_to_90d_income_ratio,

    ROUND(
        payments /
        NULLIF(inflow_90d / 3, 0),
        2
    ) AS payment_to_monthly_income_ratio

FROM financial_capacity

ORDER BY
    payment_to_monthly_income_ratio DESC;
    
-- ============================================================================
-- 02.14 Deciles de riesgo
-- ============================================================================

WITH financial_capacity AS (

    SELECT
        l.loan_id,
        l.status,
        l.amount AS loan_amount,

        SUM(
            CASE
                WHEN t.type = 'PRIJEM'
                THEN t.amount
                ELSE 0
            END
        ) AS inflow_90d

    FROM loan l

    LEFT JOIN trans t
        ON l.account_id = t.account_id

       AND t.`date` >=
           DATE_SUB(l.`date`, INTERVAL 90 DAY)

       AND t.`date` < l.`date`

    GROUP BY
        l.loan_id,
        l.status,
        l.amount
),

ratios AS (

    SELECT
        *,
        loan_amount /
        NULLIF(inflow_90d, 0)
            AS loan_income_ratio

    FROM financial_capacity
),

risk_deciles AS (

    SELECT
        *,

        NTILE(10) OVER (
            ORDER BY loan_income_ratio
        ) AS risk_decile

    FROM ratios

    WHERE loan_income_ratio IS NOT NULL
)

SELECT
    risk_decile,

    COUNT(*) AS loans,

    ROUND(
        AVG(loan_income_ratio),
        2
    ) AS avg_loan_income_ratio

FROM risk_deciles

GROUP BY risk_decile

ORDER BY risk_decile;

-- ============================================================================
-- 02.15 Recursive CTE
-- ============================================================================

WITH RECURSIVE calendar AS (

    SELECT
        CAST(
            DATE_FORMAT(
                MIN(`date`),
                '%Y-%m-01'
            ) AS DATE
        ) AS month_start

    FROM trans

    UNION ALL

    SELECT
        month_start + INTERVAL 1 MONTH

    FROM calendar

    WHERE month_start <
        (
            SELECT
                CAST(
                    DATE_FORMAT(
                        MAX(`date`),
                        '%Y-%m-01'
                    ) AS DATE
                )
            FROM trans
        )
)

SELECT *
FROM calendar
ORDER BY month_start;

-- ============================================================================
-- 02.16 Vista final comportamiento financiero
-- ============================================================================

DROP VIEW IF EXISTS vw_account_financial_profile;

CREATE VIEW vw_account_financial_profile AS

SELECT
    account_id,

    COUNT(*) AS lifetime_transactions,

    ROUND(
        SUM(
            CASE
                WHEN cashflow_direction = 'INFLOW'
                THEN amount
                ELSE 0
            END
        ),
        2
    ) AS lifetime_inflow,

    ROUND(
        SUM(
            CASE
                WHEN cashflow_direction = 'OUTFLOW'
                THEN amount
                ELSE 0
            END
        ),
        2
    ) AS lifetime_outflow,

    ROUND(
        AVG(balance),
        2
    ) AS avg_balance,

    ROUND(
        MIN(balance),
        2
    ) AS min_balance,

    ROUND(
        MAX(balance),
        2
    ) AS max_balance,

    ROUND(
        STDDEV_POP(balance),
        2
    ) AS balance_volatility,

    MIN(`date`) AS first_transaction,

    MAX(`date`) AS last_transaction

FROM vw_transactions_enriched

GROUP BY account_id;

-- Comprobación final --

SELECT *
FROM vw_account_financial_profile
ORDER BY lifetime_inflow DESC
LIMIT 100;
