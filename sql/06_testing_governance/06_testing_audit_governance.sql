-- ============================================================================
-- Project: Banking Risk & Financial Intelligence
-- Module: 06 - Testing, Audit & Governance
-- File: 06_testing_audit_governance.sql
-- Database: MySQL 8.0.43
-- ============================================================================
--
-- Prerequisites:
--   Module 04 - Enterprise Financial Data Modeling
--   Module 05 - Production SQL & Automation
--
-- Source schema:
--   banking_financial_sql
--
-- Analytical schema:
--   banking_financial_dw
--
-- Objectives:
--   - Reusable SQL testing framework
--   - Data quality assertions
--   - Referential integrity checks
--   - Fact grain / uniqueness checks
--   - Source-to-target reconciliation
--   - SCD Type 2 validation
--   - ETL operational checks
--   - Audit completeness checks
--   - Metadata / lineage registry
--   - Governance inventory
--
-- Design principles:
--   - No destructive changes to the source schema
--   - Every test persists its result
--   - PASS / FAIL / REVIEW outcomes are explicit
--   - Test runs are timestamped and auditable
-- ============================================================================

USE banking_financial_dw;


-- ============================================================================
-- 06.1 Clean Previous Testing Objects
-- ============================================================================

DROP VIEW IF EXISTS vw_latest_test_results;
DROP VIEW IF EXISTS vw_governance_summary;

DROP PROCEDURE IF EXISTS sp_run_governance_tests;

DROP TABLE IF EXISTS data_lineage_registry;
DROP TABLE IF EXISTS governance_test_result;
DROP TABLE IF EXISTS governance_test_run;


-- ============================================================================
-- 06.2 Governance Test Run Header
-- ============================================================================

CREATE TABLE governance_test_run (
    test_run_id BIGINT AUTO_INCREMENT PRIMARY KEY,

    started_at DATETIME(6) NOT NULL,
    completed_at DATETIME(6),

    run_status VARCHAR(20) NOT NULL,

    total_tests INT DEFAULT 0,
    passed_tests INT DEFAULT 0,
    failed_tests INT DEFAULT 0,
    review_tests INT DEFAULT 0,

    executed_by VARCHAR(255) NOT NULL,

    created_at TIMESTAMP
        DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_test_run_status
        CHECK (
            run_status IN (
                'RUNNING',
                'SUCCESS',
                'FAILED'
            )
        )
);


-- ============================================================================
-- 06.3 Governance Test Result Table
-- ============================================================================

CREATE TABLE governance_test_result (
    test_result_id BIGINT AUTO_INCREMENT PRIMARY KEY,

    test_run_id BIGINT NOT NULL,

    test_domain VARCHAR(100) NOT NULL,
    test_name VARCHAR(200) NOT NULL,

    severity VARCHAR(20) NOT NULL,

    expected_value VARCHAR(255),
    observed_value VARCHAR(255),

    affected_rows BIGINT DEFAULT 0,

    test_status VARCHAR(20) NOT NULL,

    test_details VARCHAR(1000),

    tested_at DATETIME(6) NOT NULL,

    INDEX idx_governance_result_run (
        test_run_id,
        test_status
    ),

    INDEX idx_governance_result_domain (
        test_domain,
        test_status
    ),

    CONSTRAINT fk_governance_result_run
        FOREIGN KEY (test_run_id)
        REFERENCES governance_test_run(test_run_id),

    CONSTRAINT chk_governance_severity
        CHECK (
            severity IN (
                'CRITICAL',
                'HIGH',
                'MEDIUM',
                'LOW'
            )
        ),

    CONSTRAINT chk_governance_test_status
        CHECK (
            test_status IN (
                'PASS',
                'FAIL',
                'REVIEW'
            )
        )
);


-- ============================================================================
-- 06.4 Data Lineage Registry
-- ============================================================================

CREATE TABLE data_lineage_registry (
    lineage_id BIGINT AUTO_INCREMENT PRIMARY KEY,

    source_schema VARCHAR(100) NOT NULL,
    source_object VARCHAR(150) NOT NULL,

    transformation_layer VARCHAR(100) NOT NULL,

    target_schema VARCHAR(100) NOT NULL,
    target_object VARCHAR(150) NOT NULL,

    transformation_description VARCHAR(1000),

    business_purpose VARCHAR(1000),

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMP
        DEFAULT CURRENT_TIMESTAMP,

    UNIQUE KEY uq_lineage_path (
        source_schema,
        source_object,
        target_schema,
        target_object
    )
);


-- ============================================================================
-- 06.5 Populate Data Lineage Registry
-- ============================================================================

INSERT INTO data_lineage_registry (
    source_schema,
    source_object,
    transformation_layer,
    target_schema,
    target_object,
    transformation_description,
    business_purpose
)
VALUES
(
    'banking_financial_sql',
    'trans',
    'Analytical DW',
    'banking_financial_dw',
    'fact_transactions',
    'Transaction records enriched with surrogate account/date keys and cashflow direction.',
    'Transactional analytics, cashflow analysis and downstream BI.'
),
(
    'banking_financial_sql',
    'loan',
    'Analytical DW',
    'banking_financial_dw',
    'fact_loans',
    'Loan records mapped to surrogate account/date keys with scheduled financial measures.',
    'Loan portfolio and credit-risk analytics.'
),
(
    'banking_financial_sql',
    'account',
    'SCD Type 2',
    'banking_financial_dw',
    'dim_account',
    'Account attributes historized using valid_from, valid_to, is_current and SHA2 row hash.',
    'Historical account analysis and dimension governance.'
),
(
    'banking_financial_sql',
    'client',
    'Dimension',
    'banking_financial_dw',
    'dim_client',
    'Client natural key mapped to surrogate key and district dimension.',
    'Client analytics and dimensional joins.'
),
(
    'banking_financial_sql',
    'disp',
    'Bridge',
    'banking_financial_dw',
    'bridge_account_client',
    'Disposition relationships mapped between account and client surrogate keys.',
    'Many-to-many account/client relationship handling.'
),
(
    'banking_financial_dw',
    'vw_account_monthly_performance',
    'Production Mart',
    'banking_financial_dw',
    'mart_account_monthly',
    'Monthly account metrics persisted through controlled refresh procedures.',
    'Operational BI and recurring financial reporting.'
);


-- ============================================================================
-- 06.6 Governance Test Procedure
-- ============================================================================

DELIMITER $$

CREATE PROCEDURE sp_run_governance_tests()
SQL SECURITY INVOKER
BEGIN

    DECLARE v_test_run_id BIGINT DEFAULT NULL;
    DECLARE v_error_message TEXT DEFAULT NULL;

    DECLARE v_total_tests INT DEFAULT 0;
    DECLARE v_passed_tests INT DEFAULT 0;
    DECLARE v_failed_tests INT DEFAULT 0;
    DECLARE v_review_tests INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN

        GET DIAGNOSTICS CONDITION 1
            v_error_message = MESSAGE_TEXT;

        IF v_test_run_id IS NOT NULL THEN
            UPDATE governance_test_run
            SET
                completed_at = NOW(6),
                run_status = 'FAILED'
            WHERE test_run_id = v_test_run_id;
        END IF;

        RESIGNAL;
    END;


    INSERT INTO governance_test_run (
        started_at,
        run_status,
        executed_by
    )
    VALUES (
        NOW(6),
        'RUNNING',
        CURRENT_USER()
    );

    SET v_test_run_id = LAST_INSERT_ID();


    -- ========================================================================
    -- TEST 01 - Fact Transactions Row Count Reconciliation
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Source-to-Target Reconciliation',
        'Fact Transactions Row Count',
        'CRITICAL',

        CAST(
            (
                SELECT COUNT(*)
                FROM banking_financial_sql.trans
            )
            AS CHAR
        ),

        CAST(
            (
                SELECT COUNT(*)
                FROM fact_transactions
            )
            AS CHAR
        ),

        ABS(
            (
                SELECT COUNT(*)
                FROM banking_financial_sql.trans
            )
            -
            (
                SELECT COUNT(*)
                FROM fact_transactions
            )
        ),

        CASE
            WHEN
                (
                    SELECT COUNT(*)
                    FROM banking_financial_sql.trans
                )
                =
                (
                    SELECT COUNT(*)
                    FROM fact_transactions
                )
            THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Source and analytical transaction row counts must match.',

        NOW(6);


    -- ========================================================================
    -- TEST 02 - Fact Transactions Amount Reconciliation
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Source-to-Target Reconciliation',
        'Fact Transactions Amount',
        'CRITICAL',

        CAST(
            ROUND(
                (
                    SELECT SUM(amount)
                    FROM banking_financial_sql.trans
                ),
                2
            )
            AS CHAR
        ),

        CAST(
            ROUND(
                (
                    SELECT SUM(amount)
                    FROM fact_transactions
                ),
                2
            )
            AS CHAR
        ),

        CASE
            WHEN
                ROUND(
                    (
                        SELECT SUM(amount)
                        FROM banking_financial_sql.trans
                    )
                    -
                    (
                        SELECT SUM(amount)
                        FROM fact_transactions
                    ),
                    2
                ) = 0
            THEN 0
            ELSE 1
        END,

        CASE
            WHEN
                ROUND(
                    (
                        SELECT SUM(amount)
                        FROM banking_financial_sql.trans
                    ),
                    2
                )
                =
                ROUND(
                    (
                        SELECT SUM(amount)
                        FROM fact_transactions
                    ),
                    2
                )
            THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Total transaction amount must reconcile to two decimal places.',

        NOW(6);


    -- ========================================================================
    -- TEST 03 - Fact Loans Row Count Reconciliation
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Source-to-Target Reconciliation',
        'Fact Loans Row Count',
        'CRITICAL',

        CAST(
            (
                SELECT COUNT(*)
                FROM banking_financial_sql.loan
            )
            AS CHAR
        ),

        CAST(
            (
                SELECT COUNT(*)
                FROM fact_loans
            )
            AS CHAR
        ),

        ABS(
            (
                SELECT COUNT(*)
                FROM banking_financial_sql.loan
            )
            -
            (
                SELECT COUNT(*)
                FROM fact_loans
            )
        ),

        CASE
            WHEN
                (
                    SELECT COUNT(*)
                    FROM banking_financial_sql.loan
                )
                =
                (
                    SELECT COUNT(*)
                    FROM fact_loans
                )
            THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Source and analytical loan row counts must match.',

        NOW(6);


    -- ========================================================================
    -- TEST 04 - Transaction Grain Uniqueness
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Fact Grain',
        'Duplicate Transaction Natural Keys',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Fact_Transactions must contain exactly one row per trans_id.',
        NOW(6)
    FROM (
        SELECT
            trans_id
        FROM fact_transactions
        GROUP BY trans_id
        HAVING COUNT(*) > 1
    ) duplicates;


    -- ========================================================================
    -- TEST 05 - Loan Grain Uniqueness
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Fact Grain',
        'Duplicate Loan Natural Keys',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Fact_Loans must contain exactly one row per loan_id.',
        NOW(6)
    FROM (
        SELECT
            loan_id
        FROM fact_loans
        GROUP BY loan_id
        HAVING COUNT(*) > 1
    ) duplicates;


    -- ========================================================================
    -- TEST 06 - Orphan Transaction Account Keys
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Referential Integrity',
        'Orphan Transaction Account Keys',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Every transaction account_key must resolve to Dim_Account.',
        NOW(6)
    FROM fact_transactions ft
    LEFT JOIN dim_account da
        ON ft.account_key = da.account_key
    WHERE da.account_key IS NULL;


    -- ========================================================================
    -- TEST 07 - Orphan Transaction Date Keys
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Referential Integrity',
        'Orphan Transaction Date Keys',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Every transaction date_key must resolve to Dim_Date.',
        NOW(6)
    FROM fact_transactions ft
    LEFT JOIN dim_date dd
        ON ft.date_key = dd.date_key
    WHERE dd.date_key IS NULL;


    -- ========================================================================
    -- TEST 08 - Orphan Loan Account Keys
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Referential Integrity',
        'Orphan Loan Account Keys',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Every loan account_key must resolve to Dim_Account.',
        NOW(6)
    FROM fact_loans fl
    LEFT JOIN dim_account da
        ON fl.account_key = da.account_key
    WHERE da.account_key IS NULL;


    -- ========================================================================
    -- TEST 09 - Orphan Loan Date Keys
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Referential Integrity',
        'Orphan Loan Date Keys',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Every loan date_key must resolve to Dim_Date.',
        NOW(6)
    FROM fact_loans fl
    LEFT JOIN dim_date dd
        ON fl.date_key = dd.date_key
    WHERE dd.date_key IS NULL;


    -- ========================================================================
    -- TEST 10 - SCD2 Current Version Uniqueness
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'SCD Type 2',
        'Multiple Current Account Versions',
        'HIGH',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Each natural account_id must have at most one current SCD2 row.',
        NOW(6)
    FROM (
        SELECT
            account_id
        FROM dim_account
        WHERE is_current = TRUE
        GROUP BY account_id
        HAVING COUNT(*) > 1
    ) multiple_current;


    -- ========================================================================
    -- TEST 11 - SCD2 Date Range Validity
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'SCD Type 2',
        'Invalid SCD2 Date Ranges',
        'HIGH',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'valid_from must be less than or equal to valid_to.',
        NOW(6)
    FROM dim_account
    WHERE valid_from > valid_to;


    -- ========================================================================
    -- TEST 12 - SCD2 Current Row End Date
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'SCD Type 2',
        'Current Account Rows with Unexpected valid_to',
        'MEDIUM',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Current SCD2 rows are expected to use 9999-12-31 as valid_to.',
        NOW(6)
    FROM dim_account
    WHERE is_current = TRUE
      AND valid_to <> '9999-12-31';


    -- ========================================================================
    -- TEST 13 - Bridge Natural Key Uniqueness
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Bridge Integrity',
        'Duplicate Disposition Relationships',
        'HIGH',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),
        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,
        'Bridge_Account_Client must contain one row per disp_id.',
        NOW(6)
    FROM (
        SELECT
            disp_id
        FROM bridge_account_client
        GROUP BY disp_id
        HAVING COUNT(*) > 1
    ) duplicates;


    -- ========================================================================
    -- TEST 14 - Monthly Mart Row Count Reconciliation
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Production Mart',
        'Monthly Mart Row Count',
        'HIGH',

        CAST(
            (
                SELECT COUNT(*)
                FROM vw_account_monthly_performance
            )
            AS CHAR
        ),

        CAST(
            (
                SELECT COUNT(*)
                FROM mart_account_monthly
            )
            AS CHAR
        ),

        ABS(
            (
                SELECT COUNT(*)
                FROM vw_account_monthly_performance
            )
            -
            (
                SELECT COUNT(*)
                FROM mart_account_monthly
            )
        ),

        CASE
            WHEN
                (
                    SELECT COUNT(*)
                    FROM vw_account_monthly_performance
                )
                =
                (
                    SELECT COUNT(*)
                    FROM mart_account_monthly
                )
            THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Materialized monthly mart must reconcile with its analytical source view.',

        NOW(6);


    -- ========================================================================
    -- TEST 15 - Monthly Mart Net Cashflow Reconciliation
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Production Mart',
        'Monthly Mart Net Cashflow',
        'HIGH',

        CAST(
            ROUND(
                (
                    SELECT SUM(net_cashflow)
                    FROM vw_account_monthly_performance
                ),
                2
            )
            AS CHAR
        ),

        CAST(
            ROUND(
                (
                    SELECT SUM(net_cashflow)
                    FROM mart_account_monthly
                ),
                2
            )
            AS CHAR
        ),

        CASE
            WHEN
                ROUND(
                    (
                        SELECT SUM(net_cashflow)
                        FROM vw_account_monthly_performance
                    ),
                    2
                )
                =
                ROUND(
                    (
                        SELECT SUM(net_cashflow)
                        FROM mart_account_monthly
                    ),
                    2
                )
            THEN 0
            ELSE 1
        END,

        CASE
            WHEN
                ROUND(
                    (
                        SELECT SUM(net_cashflow)
                        FROM vw_account_monthly_performance
                    ),
                    2
                )
                =
                ROUND(
                    (
                        SELECT SUM(net_cashflow)
                        FROM mart_account_monthly
                    ),
                    2
                )
            THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Materialized and source-view net cashflow must reconcile to two decimals.',

        NOW(6);


    -- ========================================================================
    -- TEST 16 - Failed ETL Runs
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Operational Monitoring',
        'Failed ETL Runs',
        'MEDIUM',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),

        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'REVIEW'
        END,

        'Historical failed ETL runs are surfaced for operational review.',

        NOW(6)

    FROM etl_run_log
    WHERE run_status = 'FAILED';


    -- ========================================================================
    -- TEST 17 - ETL Runs Still Marked RUNNING
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Operational Monitoring',
        'ETL Runs Stuck in RUNNING',
        'HIGH',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),

        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,

        'No ETL execution should remain permanently in RUNNING state.',

        NOW(6)

    FROM etl_run_log
    WHERE run_status = 'RUNNING';


    -- ========================================================================
    -- TEST 18 - Audit Trigger Inventory
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Auditability',
        'Dim Account Audit Triggers Available',
        'HIGH',
        '2',
        CAST(COUNT(*) AS CHAR),

        ABS(2 - COUNT(*)),

        CASE
            WHEN COUNT(*) = 2 THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Both INSERT and UPDATE audit triggers must exist for Dim_Account.',

        NOW(6)

    FROM information_schema.triggers
    WHERE trigger_schema = 'banking_financial_dw'
      AND trigger_name IN (
            'trg_dim_account_after_insert',
            'trg_dim_account_after_update'
      );


    -- ========================================================================
    -- TEST 19 - Data Lineage Registry Coverage
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Data Lineage',
        'Core Lineage Paths Registered',
        'MEDIUM',
        '>= 6',
        CAST(COUNT(*) AS CHAR),

        CASE
            WHEN COUNT(*) >= 6 THEN 0
            ELSE 6 - COUNT(*)
        END,

        CASE
            WHEN COUNT(*) >= 6 THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Core source-to-target paths must be documented in the lineage registry.',

        NOW(6)

    FROM data_lineage_registry
    WHERE is_active = TRUE;


    -- ========================================================================
    -- TEST 20 - Account Natural Key Coverage
    -- ========================================================================

    INSERT INTO governance_test_result (
        test_run_id,
        test_domain,
        test_name,
        severity,
        expected_value,
        observed_value,
        affected_rows,
        test_status,
        test_details,
        tested_at
    )
    SELECT
        v_test_run_id,
        'Dimension Coverage',
        'Source Accounts Missing Current Dimension Row',
        'CRITICAL',
        '0',
        CAST(COUNT(*) AS CHAR),
        COUNT(*),

        CASE
            WHEN COUNT(*) = 0 THEN 'PASS'
            ELSE 'FAIL'
        END,

        'Every source account must have one current Dim_Account representation.',

        NOW(6)

    FROM banking_financial_sql.account a

    LEFT JOIN dim_account da
        ON a.account_id = da.account_id
       AND da.is_current = TRUE

    WHERE da.account_key IS NULL;


    -- ========================================================================
    -- Finalize Test Run
    -- ========================================================================

    SELECT
        COUNT(*),
        SUM(test_status = 'PASS'),
        SUM(test_status = 'FAIL'),
        SUM(test_status = 'REVIEW')

    INTO
        v_total_tests,
        v_passed_tests,
        v_failed_tests,
        v_review_tests

    FROM governance_test_result

    WHERE test_run_id = v_test_run_id;


    UPDATE governance_test_run
    SET
        completed_at = NOW(6),

        run_status =
            CASE
                WHEN v_failed_tests = 0
                THEN 'SUCCESS'
                ELSE 'FAILED'
            END,

        total_tests = v_total_tests,
        passed_tests = v_passed_tests,
        failed_tests = v_failed_tests,
        review_tests = v_review_tests

    WHERE test_run_id = v_test_run_id;

END$$

DELIMITER ;


-- ============================================================================
-- 06.7 Execute Governance Test Suite
-- ============================================================================

CALL sp_run_governance_tests();


-- ============================================================================
-- 06.8 Latest Test Run Summary
-- ============================================================================

SELECT
    test_run_id,
    started_at,
    completed_at,
    run_status,
    total_tests,
    passed_tests,
    failed_tests,
    review_tests,
    ROUND(
        100 * passed_tests / NULLIF(total_tests, 0),
        2
    ) AS pass_rate_pct,
    executed_by

FROM governance_test_run

ORDER BY test_run_id DESC

LIMIT 10;


-- ============================================================================
-- 06.9 Detailed Latest Test Results
-- ============================================================================

SET @latest_test_run := (
    SELECT MAX(test_run_id)
    FROM governance_test_run
);

SELECT
    test_domain,
    test_name,
    severity,
    expected_value,
    observed_value,
    affected_rows,
    test_status,
    test_details

FROM governance_test_result

WHERE test_run_id = @latest_test_run

ORDER BY
    FIELD(
        test_status,
        'FAIL',
        'REVIEW',
        'PASS'
    ),
    FIELD(
        severity,
        'CRITICAL',
        'HIGH',
        'MEDIUM',
        'LOW'
    ),
    test_domain,
    test_name;


-- ============================================================================
-- 06.10 Latest Test Results View
-- ============================================================================

CREATE VIEW vw_latest_test_results AS

SELECT
    r.test_result_id,
    r.test_run_id,
    r.test_domain,
    r.test_name,
    r.severity,
    r.expected_value,
    r.observed_value,
    r.affected_rows,
    r.test_status,
    r.test_details,
    r.tested_at

FROM governance_test_result r

JOIN (
    SELECT
        MAX(test_run_id) AS latest_run
    FROM governance_test_run
) latest
    ON r.test_run_id = latest.latest_run;


SELECT *
FROM vw_latest_test_results

ORDER BY
    FIELD(
        test_status,
        'FAIL',
        'REVIEW',
        'PASS'
    ),
    FIELD(
        severity,
        'CRITICAL',
        'HIGH',
        'MEDIUM',
        'LOW'
    ),
    test_domain;


-- ============================================================================
-- 06.11 Governance Summary View
-- ============================================================================

CREATE VIEW vw_governance_summary AS

SELECT
    test_run_id,
    test_domain,

    COUNT(*) AS total_tests,

    SUM(test_status = 'PASS')
        AS passed_tests,

    SUM(test_status = 'FAIL')
        AS failed_tests,

    SUM(test_status = 'REVIEW')
        AS review_tests,

    SUM(affected_rows)
        AS affected_rows,

    ROUND(
        100 * SUM(test_status = 'PASS')
        / NULLIF(COUNT(*), 0),
        2
    ) AS pass_rate_pct

FROM governance_test_result

GROUP BY
    test_run_id,
    test_domain;


SELECT *
FROM vw_governance_summary
WHERE test_run_id = @latest_test_run
ORDER BY test_domain;


-- ============================================================================
-- 06.12 Critical / High Severity Exceptions
-- ============================================================================

SELECT
    test_domain,
    test_name,
    severity,
    observed_value,
    affected_rows,
    test_status,
    test_details

FROM vw_latest_test_results

WHERE severity IN (
        'CRITICAL',
        'HIGH'
      )
  AND test_status <> 'PASS'

ORDER BY
    FIELD(
        severity,
        'CRITICAL',
        'HIGH'
    ),
    test_domain,
    test_name;


-- ============================================================================
-- 06.13 Data Lineage Inventory
-- ============================================================================

SELECT
    source_schema,
    source_object,
    transformation_layer,
    target_schema,
    target_object,
    transformation_description,
    business_purpose,
    is_active

FROM data_lineage_registry

ORDER BY
    transformation_layer,
    source_schema,
    source_object;


-- ============================================================================
-- 06.14 Technical Object Inventory
-- ============================================================================

SELECT
    table_schema,
    table_name,
    table_type

FROM information_schema.tables

WHERE table_schema IN (
    'banking_financial_sql',
    'banking_financial_dw'
)

ORDER BY
    table_schema,
    table_type,
    table_name;


SELECT
    routine_schema,
    routine_name,
    routine_type,
    security_type

FROM information_schema.routines

WHERE routine_schema = 'banking_financial_dw'

ORDER BY
    routine_type,
    routine_name;


SELECT
    trigger_schema,
    trigger_name,
    event_manipulation,
    event_object_table,
    action_timing

FROM information_schema.triggers

WHERE trigger_schema = 'banking_financial_dw'

ORDER BY
    event_object_table,
    trigger_name;


-- ============================================================================
-- 06.15 Index Governance Inventory
-- ============================================================================

SELECT
    table_name,
    index_name,

    MAX(non_unique) AS non_unique,

    GROUP_CONCAT(
        column_name
        ORDER BY seq_in_index
        SEPARATOR ', '
    ) AS indexed_columns,

    MAX(index_type) AS index_type

FROM information_schema.statistics

WHERE table_schema = 'banking_financial_dw'

GROUP BY
    table_name,
    index_name

ORDER BY
    table_name,
    index_name;


-- ============================================================================
-- 06.16 Optional Role / Privilege Governance Pattern
-- ============================================================================
--
-- Documentation only.
-- Do NOT execute automatically because CREATE ROLE / GRANT can require
-- elevated privileges and is environment-dependent.
--
-- Example pattern:
--
-- CREATE ROLE 'banking_dw_readonly';
--
-- GRANT SELECT
-- ON banking_financial_dw.*
-- TO 'banking_dw_readonly';
--
-- CREATE ROLE 'banking_dw_operator';
--
-- GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE
-- ON banking_financial_dw.*
-- TO 'banking_dw_operator';
--
-- SHOW GRANTS FOR CURRENT_USER();
--
-- ============================================================================


-- ============================================================================
-- 06.17 Final Governance Scorecard
-- ============================================================================

SELECT
    tr.test_run_id,
    tr.run_status,

    tr.total_tests,
    tr.passed_tests,
    tr.failed_tests,
    tr.review_tests,

    ROUND(
        100 * tr.passed_tests
        / NULLIF(tr.total_tests, 0),
        2
    ) AS overall_pass_rate_pct,

    (
        SELECT COUNT(*)
        FROM governance_test_result r
        WHERE r.test_run_id = tr.test_run_id
          AND r.severity = 'CRITICAL'
          AND r.test_status = 'FAIL'
    ) AS critical_failures,

    (
        SELECT COUNT(*)
        FROM governance_test_result r
        WHERE r.test_run_id = tr.test_run_id
          AND r.severity = 'HIGH'
          AND r.test_status = 'FAIL'
    ) AS high_failures,

    tr.started_at,
    tr.completed_at

FROM governance_test_run tr

WHERE tr.test_run_id = @latest_test_run;


-- ============================================================================
-- 06.18 Final Testing, Audit & Governance Conclusions
-- ============================================================================

/*

TESTING FRAMEWORK
-----------------
A reusable SQL-based governance framework was implemented.
Every execution creates a test-run header and persists detailed
test results.

CORE TEST DOMAINS
-----------------
- Source-to-target reconciliation
- Fact grain validation
- Referential integrity
- SCD Type 2 integrity
- Bridge integrity
- Production mart reconciliation
- ETL operational monitoring
- Audit trigger validation
- Data-lineage coverage
- Dimension coverage

SEVERITY MODEL
--------------
- CRITICAL
- HIGH
- MEDIUM
- LOW

RESULT MODEL
------------
- PASS
- FAIL
- REVIEW

AUDITABILITY
------------
Every test stores:
- expected value
- observed value
- affected rows
- severity
- result
- details
- timestamp
- test run

DATA LINEAGE
------------
Core source-to-target dependencies are persisted in
Data_Lineage_Registry.

GOVERNANCE
----------
The module inventories:
- tables/views
- procedures/functions
- triggers
- indexes
- lineage paths

ROLE GOVERNANCE
---------------
A role-based access pattern is documented but deliberately not
executed automatically because privileges are environment-specific.

MAIN LESSON
-----------
Reliable analytics requires more than correct queries.
A production data platform should be measurable, testable,
auditable, traceable and operationally observable.

*/
