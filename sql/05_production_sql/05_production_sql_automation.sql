-- ============================================================================
-- Project: Banking Risk & Financial Intelligence
-- Module: 05 - Production SQL & Automation
-- File: 05_production_sql_automation.sql
-- Database: MySQL 8.0.43
-- ============================================================================
--
-- Prerequisite:
-- Module 04 must have been executed successfully.
--
-- Source schema:
--   banking_financial_sql
--
-- Analytical schema:
--   banking_financial_dw
--
-- Objectives:
--   - Production-style stored procedures
--   - Explicit transaction control
--   - Error handling with diagnostics
--   - ETL execution logging
--   - Parameter validation
--   - Controlled full and partial refreshes
--   - Audit triggers using JSON
--   - Pipeline orchestration
--   - Operational monitoring
--   - Optional scheduling pattern
--
-- IMPORTANT:
-- The EVENT scheduler section is intentionally commented out because
-- it can require additional database privileges.
-- ============================================================================

USE banking_financial_dw;

-- ============================================================================
-- 05.1 Clean Previous Production Objects
-- ============================================================================

DROP VIEW IF EXISTS vw_etl_latest_run;

DROP TRIGGER IF EXISTS trg_dim_account_after_insert;
DROP TRIGGER IF EXISTS trg_dim_account_after_update;

DROP PROCEDURE IF EXISTS sp_run_dw_pipeline;
DROP PROCEDURE IF EXISTS sp_refresh_mart_account_monthly_period;
DROP PROCEDURE IF EXISTS sp_refresh_mart_account_monthly;

DROP TABLE IF EXISTS dim_account_audit;
DROP TABLE IF EXISTS mart_account_monthly;
DROP TABLE IF EXISTS etl_run_log;

-- ============================================================================
-- 05.2 ETL Run Log
-- ============================================================================

CREATE TABLE etl_run_log (
    run_id BIGINT AUTO_INCREMENT PRIMARY KEY,
    process_name VARCHAR(150) NOT NULL,
    start_time DATETIME(6) NOT NULL,
    end_time DATETIME(6),
    run_status VARCHAR(20) NOT NULL,
    rows_affected BIGINT DEFAULT 0,
    error_message TEXT,
    executed_by VARCHAR(255) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

    INDEX idx_etl_run_process (process_name, run_id),
    INDEX idx_etl_run_status (run_status),

    CONSTRAINT chk_etl_run_status
        CHECK (run_status IN ('RUNNING', 'SUCCESS', 'FAILED'))
);

-- ============================================================================
-- 05.3 Materialized Analytical Mart - Account Monthly
-- Grain: One row per account_key and year_month_label
-- ============================================================================

CREATE TABLE mart_account_monthly (
    account_key BIGINT NOT NULL,
    calendar_year SMALLINT NOT NULL,
    calendar_month TINYINT NOT NULL,
    year_month_label CHAR(7) NOT NULL,
    transaction_count BIGINT NOT NULL,
    total_inflow DECIMAL(20,2) NOT NULL,
    total_outflow DECIMAL(20,2) NOT NULL,
    net_cashflow DECIMAL(20,2) NOT NULL,
    avg_balance DECIMAL(20,2),
    min_balance DECIMAL(20,2),
    max_balance DECIMAL(20,2),
    refreshed_at DATETIME(6) NOT NULL,

    PRIMARY KEY (account_key, year_month_label),

    INDEX idx_mart_account_month (year_month_label, account_key),
    INDEX idx_mart_calendar (calendar_year, calendar_month),

    CONSTRAINT fk_mart_account
        FOREIGN KEY (account_key)
        REFERENCES dim_account(account_key),

    CONSTRAINT chk_mart_calendar_month
        CHECK (calendar_month BETWEEN 1 AND 12)
);

-- ============================================================================
-- 05.4 Full Refresh Procedure
-- Transaction + Error Handler + Execution Log
-- ============================================================================

DELIMITER $$

CREATE PROCEDURE sp_refresh_mart_account_monthly()
SQL SECURITY INVOKER
BEGIN
    DECLARE v_run_id BIGINT DEFAULT NULL;
    DECLARE v_rows BIGINT DEFAULT 0;
    DECLARE v_error_message TEXT DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            v_error_message = MESSAGE_TEXT;

        ROLLBACK;

        IF v_run_id IS NOT NULL THEN
            UPDATE etl_run_log
            SET
                end_time = NOW(6),
                run_status = 'FAILED',
                error_message = v_error_message
            WHERE run_id = v_run_id;
        END IF;

        RESIGNAL;
    END;

    INSERT INTO etl_run_log (
        process_name,
        start_time,
        run_status,
        rows_affected,
        executed_by
    )
    VALUES (
        'sp_refresh_mart_account_monthly',
        NOW(6),
        'RUNNING',
        0,
        CURRENT_USER()
    );

    SET v_run_id = LAST_INSERT_ID();

    START TRANSACTION;

        DELETE FROM mart_account_monthly
		WHERE account_key > 0;

        INSERT INTO mart_account_monthly (
            account_key,
            calendar_year,
            calendar_month,
            year_month_label,
            transaction_count,
            total_inflow,
            total_outflow,
            net_cashflow,
            avg_balance,
            min_balance,
            max_balance,
            refreshed_at
        )
        SELECT
            account_key,
            calendar_year,
            calendar_month,
            year_month_label,
            transaction_count,
            ROUND(total_inflow, 2),
            ROUND(total_outflow, 2),
            ROUND(net_cashflow, 2),
            ROUND(avg_balance, 2),
            ROUND(min_balance, 2),
            ROUND(max_balance, 2),
            NOW(6)
        FROM vw_account_monthly_performance;

        SET v_rows = ROW_COUNT();

    COMMIT;

    UPDATE etl_run_log
    SET
        end_time = NOW(6),
        run_status = 'SUCCESS',
        rows_affected = v_rows,
        error_message = NULL
    WHERE run_id = v_run_id;

END$$

DELIMITER ;

-- ============================================================================
-- 05.5 Execute and Validate Full Refresh
-- ============================================================================

CALL sp_refresh_mart_account_monthly();

SELECT
    COUNT(*) AS mart_rows,
    MIN(year_month_label) AS first_month,
    MAX(year_month_label) AS last_month,
    ROUND(SUM(total_inflow), 2) AS total_inflow,
    ROUND(SUM(total_outflow), 2) AS total_outflow,
    ROUND(SUM(net_cashflow), 2) AS net_cashflow
FROM mart_account_monthly;

SELECT
    run_id,
    process_name,
    start_time,
    end_time,
    run_status,
    rows_affected,
    error_message,
    executed_by
FROM etl_run_log
ORDER BY run_id DESC
LIMIT 10;

-- ============================================================================
-- 05.6 Full Refresh Reconciliation
-- ============================================================================

SELECT
    'Row Count' AS validation_check,
    (SELECT COUNT(*) FROM vw_account_monthly_performance) AS source_value,
    (SELECT COUNT(*) FROM mart_account_monthly) AS target_value,
    CASE
        WHEN
            (SELECT COUNT(*) FROM vw_account_monthly_performance)
            =
            (SELECT COUNT(*) FROM mart_account_monthly)
        THEN 'PASS'
        ELSE 'FAIL'
    END AS validation_status

UNION ALL

SELECT
    'Net Cashflow',
    ROUND((SELECT SUM(net_cashflow) FROM vw_account_monthly_performance), 2),
    ROUND((SELECT SUM(net_cashflow) FROM mart_account_monthly), 2),
    CASE
        WHEN
            ROUND((SELECT SUM(net_cashflow) FROM vw_account_monthly_performance), 2)
            =
            ROUND((SELECT SUM(net_cashflow) FROM mart_account_monthly), 2)
        THEN 'PASS'
        ELSE 'FAIL'
    END;

-- ============================================================================
-- 05.7 Parameterized Partial Refresh Procedure
-- Refresh one calendar month only
-- ============================================================================

DELIMITER $$

CREATE PROCEDURE sp_refresh_mart_account_monthly_period(
    IN p_year SMALLINT,
    IN p_month TINYINT
)
SQL SECURITY INVOKER
BEGIN
    DECLARE v_run_id BIGINT DEFAULT NULL;
    DECLARE v_rows BIGINT DEFAULT 0;
    DECLARE v_error_message TEXT DEFAULT NULL;
    DECLARE v_process_name VARCHAR(150);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            v_error_message = MESSAGE_TEXT;

        ROLLBACK;

        IF v_run_id IS NOT NULL THEN
            UPDATE etl_run_log
            SET
                end_time = NOW(6),
                run_status = 'FAILED',
                error_message = v_error_message
            WHERE run_id = v_run_id;
        END IF;

        RESIGNAL;
    END;

    IF p_year IS NULL OR p_year < 1900 OR p_year > 2100 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Invalid p_year. Expected a value between 1900 and 2100.';
    END IF;

    IF p_month IS NULL OR p_month < 1 OR p_month > 12 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Invalid p_month. Expected a value between 1 and 12.';
    END IF;

    SET v_process_name = CONCAT(
        'sp_refresh_mart_account_monthly_period:',
        p_year,
        '-',
        LPAD(p_month, 2, '0')
    );

    INSERT INTO etl_run_log (
        process_name,
        start_time,
        run_status,
        rows_affected,
        executed_by
    )
    VALUES (
        v_process_name,
        NOW(6),
        'RUNNING',
        0,
        CURRENT_USER()
    );

    SET v_run_id = LAST_INSERT_ID();

    START TRANSACTION;

        DELETE FROM mart_account_monthly
        WHERE calendar_year = p_year
          AND calendar_month = p_month;

        INSERT INTO mart_account_monthly (
            account_key,
            calendar_year,
            calendar_month,
            year_month_label,
            transaction_count,
            total_inflow,
            total_outflow,
            net_cashflow,
            avg_balance,
            min_balance,
            max_balance,
            refreshed_at
        )
        SELECT
            account_key,
            calendar_year,
            calendar_month,
            year_month_label,
            transaction_count,
            ROUND(total_inflow, 2),
            ROUND(total_outflow, 2),
            ROUND(net_cashflow, 2),
            ROUND(avg_balance, 2),
            ROUND(min_balance, 2),
            ROUND(max_balance, 2),
            NOW(6)
        FROM vw_account_monthly_performance
        WHERE calendar_year = p_year
          AND calendar_month = p_month;

        SET v_rows = ROW_COUNT();

    COMMIT;

    UPDATE etl_run_log
    SET
        end_time = NOW(6),
        run_status = 'SUCCESS',
        rows_affected = v_rows,
        error_message = NULL
    WHERE run_id = v_run_id;

END$$

DELIMITER ;

-- ============================================================================
-- 05.8 Partial Refresh Test
-- Uses a month that actually exists in the analytical view
-- ============================================================================

SET @test_year := (
    SELECT calendar_year
    FROM vw_account_monthly_performance
    ORDER BY calendar_year, calendar_month
    LIMIT 1
);

SET @test_month := (
    SELECT calendar_month
    FROM vw_account_monthly_performance
    WHERE calendar_year = @test_year
    ORDER BY calendar_month
    LIMIT 1
);

SELECT
    @test_year AS test_year,
    @test_month AS test_month;

CALL sp_refresh_mart_account_monthly_period(
    @test_year,
    @test_month
);

SELECT
    calendar_year,
    calendar_month,
    COUNT(*) AS rows_after_partial_refresh,
    ROUND(SUM(net_cashflow), 2) AS net_cashflow
FROM mart_account_monthly
WHERE calendar_year = @test_year
  AND calendar_month = @test_month
GROUP BY
    calendar_year,
    calendar_month;

-- ============================================================================
-- 05.9 Parameter Validation Test
-- Intentionally commented out
-- ============================================================================

/*
CALL sp_refresh_mart_account_monthly_period(
    1998,
    13
);

Expected:
SQLSTATE 45000
Invalid p_month. Expected a value between 1 and 12.
*/

-- ============================================================================
-- 05.10 Dimension Audit Table
-- ============================================================================

CREATE TABLE dim_account_audit (
    audit_id BIGINT AUTO_INCREMENT PRIMARY KEY,
    account_key BIGINT,
    account_id INT,
    audit_action VARCHAR(20) NOT NULL,
    old_values JSON,
    new_values JSON,
    changed_at DATETIME(6) NOT NULL,
    changed_by VARCHAR(255) NOT NULL,

    INDEX idx_account_audit_account (account_id, audit_id),
    INDEX idx_account_audit_action (audit_action),

    CONSTRAINT chk_account_audit_action
        CHECK (audit_action IN ('INSERT', 'UPDATE'))
);

-- ============================================================================
-- 05.11 Audit Trigger - INSERT
-- ============================================================================

DELIMITER $$

CREATE TRIGGER trg_dim_account_after_insert
AFTER INSERT ON dim_account
FOR EACH ROW
BEGIN
    INSERT INTO dim_account_audit (
        account_key,
        account_id,
        audit_action,
        old_values,
        new_values,
        changed_at,
        changed_by
    )
    VALUES (
        NEW.account_key,
        NEW.account_id,
        'INSERT',
        NULL,
        JSON_OBJECT(
            'district_key', NEW.district_key,
            'frequency', NEW.frequency,
            'open_date', NEW.open_date,
            'valid_from', NEW.valid_from,
            'valid_to', NEW.valid_to,
            'is_current', NEW.is_current,
            'row_hash', NEW.row_hash
        ),
        NOW(6),
        CURRENT_USER()
    );
END$$

DELIMITER ;

-- ============================================================================
-- 05.12 Audit Trigger - UPDATE
-- ============================================================================

DELIMITER $$

CREATE TRIGGER trg_dim_account_after_update
AFTER UPDATE ON dim_account
FOR EACH ROW
BEGIN
    IF NOT (
        OLD.district_key <=> NEW.district_key
        AND OLD.frequency <=> NEW.frequency
        AND OLD.open_date <=> NEW.open_date
        AND OLD.valid_from <=> NEW.valid_from
        AND OLD.valid_to <=> NEW.valid_to
        AND OLD.is_current <=> NEW.is_current
        AND OLD.row_hash <=> NEW.row_hash
    ) THEN

        INSERT INTO dim_account_audit (
            account_key,
            account_id,
            audit_action,
            old_values,
            new_values,
            changed_at,
            changed_by
        )
        VALUES (
            NEW.account_key,
            NEW.account_id,
            'UPDATE',
            JSON_OBJECT(
                'district_key', OLD.district_key,
                'frequency', OLD.frequency,
                'open_date', OLD.open_date,
                'valid_from', OLD.valid_from,
                'valid_to', OLD.valid_to,
                'is_current', OLD.is_current,
                'row_hash', OLD.row_hash
            ),
            JSON_OBJECT(
                'district_key', NEW.district_key,
                'frequency', NEW.frequency,
                'open_date', NEW.open_date,
                'valid_from', NEW.valid_from,
                'valid_to', NEW.valid_to,
                'is_current', NEW.is_current,
                'row_hash', NEW.row_hash
            ),
            NOW(6),
            CURRENT_USER()
        );

    END IF;
END$$

DELIMITER ;

-- ============================================================================
-- 05.13 Trigger Inventory
-- ============================================================================

SELECT
    trigger_name,
    event_manipulation,
    event_object_table,
    action_timing
FROM information_schema.triggers
WHERE trigger_schema = 'banking_financial_dw'
ORDER BY event_object_table, trigger_name;

-- ============================================================================
-- 05.14 Safe Audit Trigger Test
-- ============================================================================

START TRANSACTION;

SET @audit_test_account_key := (
    SELECT account_key
    FROM dim_account
    WHERE is_current = TRUE
    ORDER BY account_key
    LIMIT 1
);

UPDATE dim_account
SET frequency = CONCAT(COALESCE(frequency, ''), '_AUDIT_TEST')
WHERE account_key = @audit_test_account_key;

SELECT
    audit_id,
    account_key,
    account_id,
    audit_action,
    old_values,
    new_values,
    changed_at,
    changed_by
FROM dim_account_audit
WHERE account_key = @audit_test_account_key
ORDER BY audit_id DESC
LIMIT 5;

ROLLBACK;

SELECT
    COUNT(*) AS audit_test_rows_after_rollback
FROM dim_account_audit
WHERE account_key = @audit_test_account_key;

-- ============================================================================
-- 05.15 Operational Monitoring View
-- ============================================================================

CREATE VIEW vw_etl_latest_run AS
SELECT
    l.run_id,
    l.process_name,
    l.start_time,
    l.end_time,
    l.run_status,
    l.rows_affected,
    l.error_message,
    l.executed_by
FROM etl_run_log l
JOIN (
    SELECT
        process_name,
        MAX(run_id) AS max_run_id
    FROM etl_run_log
    GROUP BY process_name
) latest
    ON l.run_id = latest.max_run_id;

SELECT *
FROM vw_etl_latest_run
ORDER BY process_name;

-- ============================================================================
-- 05.16 Pipeline Orchestration Procedure
-- ============================================================================

DELIMITER $$

CREATE PROCEDURE sp_run_dw_pipeline()
SQL SECURITY INVOKER
BEGIN
    DECLARE v_run_id BIGINT DEFAULT NULL;
    DECLARE v_error_message TEXT DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            v_error_message = MESSAGE_TEXT;

        IF v_run_id IS NOT NULL THEN
            UPDATE etl_run_log
            SET
                end_time = NOW(6),
                run_status = 'FAILED',
                error_message = v_error_message
            WHERE run_id = v_run_id;
        END IF;

        RESIGNAL;
    END;

    INSERT INTO etl_run_log (
        process_name,
        start_time,
        run_status,
        rows_affected,
        executed_by
    )
    VALUES (
        'sp_run_dw_pipeline',
        NOW(6),
        'RUNNING',
        0,
        CURRENT_USER()
    );

    SET v_run_id = LAST_INSERT_ID();

    CALL sp_refresh_dim_account_scd2();
    CALL sp_refresh_mart_account_monthly();

    UPDATE etl_run_log
    SET
        end_time = NOW(6),
        run_status = 'SUCCESS',
        error_message = NULL
    WHERE run_id = v_run_id;

END$$

DELIMITER ;

-- ============================================================================
-- 05.17 Execute Pipeline Orchestrator
-- ============================================================================

CALL sp_run_dw_pipeline();

SELECT
    run_id,
    process_name,
    start_time,
    end_time,
    run_status,
    rows_affected,
    error_message
FROM etl_run_log
ORDER BY run_id DESC
LIMIT 20;

-- ============================================================================
-- 05.18 Production Object Inventory
-- ============================================================================

SELECT
    routine_name,
    routine_type,
    security_type
FROM information_schema.routines
WHERE routine_schema = 'banking_financial_dw'
ORDER BY routine_type, routine_name;

SELECT
    trigger_name,
    event_manipulation,
    event_object_table,
    action_timing
FROM information_schema.triggers
WHERE trigger_schema = 'banking_financial_dw'
ORDER BY trigger_name;

SELECT
    table_name,
    table_type
FROM information_schema.tables
WHERE table_schema = 'banking_financial_dw'
ORDER BY table_type, table_name;

-- ============================================================================
-- 05.19 Operational Validation Summary
-- ============================================================================

SELECT
    'Latest Full Mart Refresh' AS validation_check,
    (
        SELECT run_status
        FROM etl_run_log
        WHERE process_name = 'sp_refresh_mart_account_monthly'
        ORDER BY run_id DESC
        LIMIT 1
    ) AS observed_value,
    CASE
        WHEN
            (
                SELECT run_status
                FROM etl_run_log
                WHERE process_name = 'sp_refresh_mart_account_monthly'
                ORDER BY run_id DESC
                LIMIT 1
            ) = 'SUCCESS'
        THEN 'PASS'
        ELSE 'FAIL'
    END AS validation_status

UNION ALL

SELECT
    'Mart Row Count Reconciliation',
    CAST((SELECT COUNT(*) FROM mart_account_monthly) AS CHAR),
    CASE
        WHEN
            (SELECT COUNT(*) FROM mart_account_monthly)
            =
            (SELECT COUNT(*) FROM vw_account_monthly_performance)
        THEN 'PASS'
        ELSE 'FAIL'
    END

UNION ALL

SELECT
    'Failed ETL Runs',
    CAST(
        (
            SELECT COUNT(*)
            FROM etl_run_log
            WHERE run_status = 'FAILED'
        )
        AS CHAR
    ),
    CASE
        WHEN
            (
                SELECT COUNT(*)
                FROM etl_run_log
                WHERE run_status = 'FAILED'
            ) = 0
        THEN 'PASS'
        ELSE 'REVIEW'
    END;

-- ============================================================================
-- 05.20 OPTIONAL - Event Scheduler Pattern
-- ============================================================================

/*
SHOW GRANTS FOR CURRENT_USER();
SHOW VARIABLES LIKE 'event_scheduler';

CREATE EVENT ev_refresh_account_monthly
ON SCHEDULE EVERY 1 DAY
STARTS CURRENT_TIMESTAMP + INTERVAL 1 DAY
DO
    CALL banking_financial_dw.sp_refresh_mart_account_monthly();

DROP EVENT IF EXISTS ev_refresh_account_monthly;
*/

-- ============================================================================
-- 05.21 Final Production SQL Conclusions
-- ============================================================================

/*

PRODUCTION SQL CAPABILITIES
---------------------------
- Full mart refresh procedure
- Parameterized partial refresh procedure
- START TRANSACTION / COMMIT / ROLLBACK
- EXIT HANDLER for SQL exceptions
- GET DIAGNOSTICS
- RESIGNAL
- ETL run logging
- Parameter validation with SIGNAL SQLSTATE
- JSON audit logging
- AFTER INSERT trigger
- AFTER UPDATE trigger
- NULL-safe comparisons using <=>
- Safe trigger testing with rollback
- Operational monitoring view
- Pipeline orchestration procedure
- Reconciliation
- Optional event scheduling pattern

MAIN LESSON
-----------
Production-grade SQL requires transaction safety, error handling,
observability, auditability, controlled execution and reproducible operations.

*/
