-- ============================================================================
-- Project: Banking Risk & Financial Intelligence
-- Module: 03 - SQL Performance Engineering
-- Database: MySQL 8.0.43
-- ============================================================================

USE banking_financial_sql;


-- ============================================================================
-- 03.1 Performance Baseline & Existing Indexes
-- ============================================================================

SHOW INDEX FROM trans;

SELECT
    index_name,
    non_unique,
    seq_in_index,
    column_name,
    cardinality,
    index_type
FROM information_schema.statistics
WHERE table_schema = 'banking_financial_sql'
  AND table_name = 'trans'
ORDER BY index_name, seq_in_index;

ANALYZE TABLE trans;


-- ============================================================================
-- 03.2 Case 1 - Transaction Velocity: BEFORE
-- ============================================================================

EXPLAIN ANALYZE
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
    COUNT(*) AS anomaly_candidates
FROM transaction_sequence
WHERE previous_amount IS NOT NULL
  AND amount >= previous_amount * 5;


-- ============================================================================
-- 03.3 Case 1 - Composite Index Candidate
-- ============================================================================

-- Create only if the index does not already exist.
SET @sql_create_composite = (
    SELECT IF(
        EXISTS(
            SELECT 1
            FROM information_schema.statistics
            WHERE table_schema = 'banking_financial_sql'
              AND table_name = 'trans'
              AND index_name = 'idx_trans_account_date_id_amount'
        ),
        'SELECT ''idx_trans_account_date_id_amount already exists'' AS info',
        'CREATE INDEX idx_trans_account_date_id_amount ON trans (account_id, `date`, trans_id, amount)'
    )
);

PREPARE stmt FROM @sql_create_composite;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

ANALYZE TABLE trans;

SHOW INDEX FROM trans
WHERE Key_name = 'idx_trans_account_date_id_amount';


-- ============================================================================
-- 03.4 Case 1 - Transaction Velocity: AFTER
-- ============================================================================

EXPLAIN ANALYZE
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
    COUNT(*) AS anomaly_candidates
FROM transaction_sequence
WHERE previous_amount IS NOT NULL
  AND amount >= previous_amount * 5;


-- ============================================================================
-- 03.5 Case 1 - Performance Evaluation
-- ============================================================================

/*
BEFORE: ~27,354 ms
AFTER : ~32,427 ms

Performance change:
approximately -18.54%

Conclusion:
The composite index did NOT improve this window-function workload.
Window processing/materialization remained the main bottleneck.
More indexing does not automatically imply faster SQL.
*/


-- ============================================================================
-- 03.6 Case 2 - Non-SARGable Date Filter: BEFORE
-- ============================================================================

EXPLAIN ANALYZE
SELECT
    COUNT(*) AS transactions_1998
FROM trans
WHERE YEAR(`date`) = 1998;


-- ============================================================================
-- 03.7 Case 2 - SARGable Rewrite & Date Index
-- ============================================================================

-- Create only if the index does not already exist.
SET @sql_create_date_index = (
    SELECT IF(
        EXISTS(
            SELECT 1
            FROM information_schema.statistics
            WHERE table_schema = 'banking_financial_sql'
              AND table_name = 'trans'
              AND index_name = 'idx_trans_date'
        ),
        'SELECT ''idx_trans_date already exists'' AS info',
        'CREATE INDEX idx_trans_date ON trans (`date`)'
    )
);

PREPARE stmt FROM @sql_create_date_index;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

ANALYZE TABLE trans;

EXPLAIN ANALYZE
SELECT
    COUNT(*) AS transactions_1998
FROM trans
WHERE `date` >= '1998-01-01'
  AND `date` <  '1999-01-01';


-- ============================================================================
-- 03.8 Case 2 - Performance Evaluation
-- ============================================================================

/*
BEFORE: ~486 ms
AFTER : ~395 ms

Performance improvement:
approximately +18.72%

Conclusion:
Rewriting YEAR(date) as an explicit date range makes the predicate SARGable
and allows MySQL to use the date index more efficiently.
*/


-- ============================================================================
-- 03.9 Case 3 - High-Activity Account Selection
-- ============================================================================

SET @target_account := (
    SELECT account_id
    FROM trans
    GROUP BY account_id
    ORDER BY COUNT(*) DESC
    LIMIT 1
);

SELECT
    @target_account AS selected_account,
    COUNT(*) AS transaction_count,
    ROUND(SUM(amount), 2) AS transaction_volume,
    MIN(`date`) AS first_transaction,
    MAX(`date`) AS last_transaction
FROM trans
WHERE account_id = @target_account;


-- ============================================================================
-- 03.10 Case 3 - Account Activity WITHOUT Portfolio Composite/Covering Indexes
-- ============================================================================

-- Ensure the covering candidate exists so competing access paths can be isolated.
SET @sql_create_covering = (
    SELECT IF(
        EXISTS(
            SELECT 1
            FROM information_schema.statistics
            WHERE table_schema = 'banking_financial_sql'
              AND table_name = 'trans'
              AND index_name = 'idx_trans_account_date_cover'
        ),
        'SELECT ''idx_trans_account_date_cover already exists'' AS info',
        'CREATE INDEX idx_trans_account_date_cover ON trans (account_id, `date`, trans_id, amount, balance)'
    )
);

PREPARE stmt FROM @sql_create_covering;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- Clean baseline: hide both portfolio indexes.
ALTER TABLE trans
ALTER INDEX idx_trans_account_date_id_amount INVISIBLE;

ALTER TABLE trans
ALTER INDEX idx_trans_account_date_cover INVISIBLE;

ANALYZE TABLE trans;

EXPLAIN ANALYZE
SELECT
    trans_id,
    account_id,
    `date`,
    amount,
    balance
FROM trans
WHERE account_id = @target_account
  AND `date` >= '1997-01-01'
  AND `date` <  '1999-01-01'
ORDER BY `date`, trans_id;

/*
Measured clean baseline from the latest execution:
~28.10 ms
*/


-- ============================================================================
-- 03.11 Case 3 - Account Activity WITH Composite Index
-- ============================================================================

-- Isolate the composite index.
ALTER TABLE trans
ALTER INDEX idx_trans_account_date_id_amount VISIBLE;

ALTER TABLE trans
ALTER INDEX idx_trans_account_date_cover INVISIBLE;

ANALYZE TABLE trans;

EXPLAIN ANALYZE
SELECT
    trans_id,
    account_id,
    `date`,
    amount,
    balance
FROM trans
WHERE account_id = @target_account
  AND `date` >= '1997-01-01'
  AND `date` <  '1999-01-01'
ORDER BY `date`, trans_id;

/*
Record the second value of:
actual time = x..Y
from this clean composite-index execution.
*/


-- ============================================================================
-- 03.12 Case 3 - Covering Index Optimization
-- ============================================================================

-- Isolate the covering index.
ALTER TABLE trans
ALTER INDEX idx_trans_account_date_id_amount INVISIBLE;

ALTER TABLE trans
ALTER INDEX idx_trans_account_date_cover VISIBLE;

ANALYZE TABLE trans;

EXPLAIN ANALYZE
SELECT
    trans_id,
    account_id,
    `date`,
    amount,
    balance
FROM trans
WHERE account_id = @target_account
  AND `date` >= '1997-01-01'
  AND `date` <  '1999-01-01'
ORDER BY `date`, trans_id;

/*
Measured clean covering-index execution:
~9.57 ms

Improvement vs clean baseline:
approximately +65.94%
*/


-- ============================================================================
-- 03.13 Invisible Index Testing
-- ============================================================================

ALTER TABLE trans
ALTER INDEX idx_trans_account_date_cover INVISIBLE;

SHOW INDEX FROM trans
WHERE Key_name IN (
    'idx_trans_account_date_id_amount',
    'idx_trans_account_date_cover'
);

-- Verify the optimizer changes access path while the covering index is hidden.
EXPLAIN ANALYZE
SELECT
    trans_id,
    account_id,
    `date`,
    amount,
    balance
FROM trans
WHERE account_id = @target_account
  AND `date` >= '1997-01-01'
  AND `date` <  '1999-01-01'
ORDER BY `date`, trans_id;

-- Restore both candidate indexes after testing.
ALTER TABLE trans
ALTER INDEX idx_trans_account_date_id_amount VISIBLE;

ALTER TABLE trans
ALTER INDEX idx_trans_account_date_cover VISIBLE;

ANALYZE TABLE trans;


-- ============================================================================
-- 03.14 Index Redundancy Analysis
-- ============================================================================

SELECT
    table_name,
    index_name,
    GROUP_CONCAT(
        column_name
        ORDER BY seq_in_index
        SEPARATOR ', '
    ) AS indexed_columns
FROM information_schema.statistics
WHERE table_schema = 'banking_financial_sql'
GROUP BY
    table_name,
    index_name
ORDER BY
    table_name,
    index_name;

SELECT *
FROM sys.schema_redundant_indexes
WHERE table_schema = 'banking_financial_sql'
  AND table_name = 'trans';


-- ============================================================================
-- 03.15 Performance Benchmark Table
-- ============================================================================

DROP TABLE IF EXISTS query_performance_benchmark;

CREATE TABLE query_performance_benchmark (
    benchmark_id INT AUTO_INCREMENT PRIMARY KEY,
    test_name VARCHAR(150) NOT NULL,
    test_stage VARCHAR(30) NOT NULL,
    execution_ms DECIMAL(12,3) NOT NULL,
    rows_examined BIGINT,
    access_method VARCHAR(150),
    index_used VARCHAR(150),
    notes VARCHAR(500),
    benchmark_timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uq_benchmark_test_stage (test_name, test_stage)
);

-- Case 1
INSERT INTO query_performance_benchmark
(
    test_name,
    test_stage,
    execution_ms,
    access_method,
    index_used,
    notes
)
VALUES
(
    'Transaction Velocity',
    'BEFORE',
    27354.000,
    'Window processing',
    NULL,
    'Original execution plan'
),
(
    'Transaction Velocity',
    'AFTER',
    32427.000,
    'Window processing',
    'idx_trans_account_date_id_amount',
    'Composite index did not improve the window workload'
);

-- Case 2
INSERT INTO query_performance_benchmark
(
    test_name,
    test_stage,
    execution_ms,
    access_method,
    index_used,
    notes
)
VALUES
(
    'Date Filter 1998',
    'BEFORE',
    486.000,
    'Non-SARGable predicate',
    NULL,
    'YEAR(date) applied to the date column'
),
(
    'Date Filter 1998',
    'AFTER',
    395.000,
    'SARGable date range',
    'idx_trans_date',
    'Explicit date range improved execution'
);

-- Case 3 measured values
SET @without_composite_ms = 28.10;
SET @composite_ms = NULL;  -- Replace with the clean 03.11 actual-time Y value.
SET @covering_ms = 9.57;

-- This block is safe while @composite_ms is NULL: it inserts no Case 3 rows.
-- After replacing @composite_ms with the real value, rerun only this INSERT.
INSERT INTO query_performance_benchmark
(
    test_name,
    test_stage,
    execution_ms,
    access_method,
    index_used,
    notes
)
SELECT
    'Account Activity',
    'WITHOUT_COMPOSITE',
    @without_composite_ms,
    'Baseline plan',
    NULL,
    'Both portfolio composite/covering indexes disabled'
WHERE @composite_ms IS NOT NULL

UNION ALL

SELECT
    'Account Activity',
    'COMPOSITE',
    @composite_ms,
    'Composite index',
    'idx_trans_account_date_id_amount',
    'Only composite portfolio index visible'
WHERE @composite_ms IS NOT NULL

UNION ALL

SELECT
    'Account Activity',
    'COVERING',
    @covering_ms,
    'Covering index',
    'idx_trans_account_date_cover',
    'Only covering portfolio index visible'
WHERE @composite_ms IS NOT NULL;


-- ============================================================================
-- 03.16 Benchmark Results & Improvement %
-- ============================================================================

-- Cases 1 and 2
WITH paired_benchmarks AS (
    SELECT
        test_name,
        MAX(
            CASE
                WHEN test_stage = 'BEFORE'
                THEN execution_ms
            END
        ) AS before_ms,
        MAX(
            CASE
                WHEN test_stage = 'AFTER'
                THEN execution_ms
            END
        ) AS after_ms
    FROM query_performance_benchmark
    WHERE test_stage IN ('BEFORE', 'AFTER')
    GROUP BY test_name
)
SELECT
    test_name,
    before_ms,
    after_ms,
    ROUND(
        (before_ms - after_ms)
        / NULLIF(before_ms, 0) * 100,
        2
    ) AS performance_improvement_pct
FROM paired_benchmarks
ORDER BY test_name;

-- Case 3
WITH account_benchmark AS (
    SELECT
        MAX(
            CASE
                WHEN test_stage = 'WITHOUT_COMPOSITE'
                THEN execution_ms
            END
        ) AS baseline_ms,
        MAX(
            CASE
                WHEN test_stage = 'COMPOSITE'
                THEN execution_ms
            END
        ) AS composite_ms,
        MAX(
            CASE
                WHEN test_stage = 'COVERING'
                THEN execution_ms
            END
        ) AS covering_ms
    FROM query_performance_benchmark
    WHERE test_name = 'Account Activity'
)
SELECT
    baseline_ms,
    composite_ms,
    covering_ms,
    ROUND(
        (baseline_ms - composite_ms)
        / NULLIF(baseline_ms, 0) * 100,
        2
    ) AS composite_improvement_pct,
    ROUND(
        (baseline_ms - covering_ms)
        / NULLIF(baseline_ms, 0) * 100,
        2
    ) AS covering_improvement_pct
FROM account_benchmark;


-- ============================================================================
-- 03.17 Final Performance Conclusions
-- ============================================================================

/*
CASE 1 - TRANSACTION VELOCITY
-----------------------------
BEFORE: ~27.35 s
AFTER : ~32.43 s
Performance change: approximately -18.54%

Conclusion:
The composite index did not improve this window-function workload.
Window processing/materialization remained the dominant bottleneck.


CASE 2 - SARGABILITY
--------------------
BEFORE: ~486 ms
AFTER : ~395 ms
Performance improvement: approximately +18.72%

Conclusion:
Rewriting YEAR(date) into an explicit date range produced a SARGable
predicate and improved execution.


CASE 3 - ACCOUNT ACTIVITY
-------------------------
Clean baseline (both portfolio indexes hidden): ~28.10 ms
Composite index: pending final clean value from section 03.11
Covering index: ~9.57 ms

Covering-index improvement vs clean baseline:
approximately +65.94%

Conclusion:
The covering index substantially improved this point/range workload in the
clean benchmark. The final three-way comparison is complete once the clean
03.11 composite-index execution time is inserted into section 03.15.


INVISIBLE INDEXES
-----------------
Invisible indexes were used to isolate competing access paths without
physically dropping indexes.


FINAL LESSON
------------
Indexes must be designed and measured against specific workloads.
Window-heavy analytics, SARGable filtering, point/range access, and covering
indexes behave differently.

Performance engineering requires:
- measuring actual execution plans,
- isolating competing indexes,
- validating SARGability,
- selecting index column order deliberately,
- testing covering indexes,
- and retaining only indexes that provide measurable value.
*/
