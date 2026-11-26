# Analytical Data Dictionary

## `dim_date`

| Column | Purpose |
|---|---|
| `date_key` | Integer date key in `YYYYMMDD` format |
| `full_date` | Calendar date |
| `calendar_year` | Year |
| `calendar_quarter` | Quarter |
| `calendar_month` | Month number |
| `month_name` | Month name |
| `year_month_label` | `YYYY-MM` analytical label |
| `day_of_month` | Day number |
| `day_of_week` | MySQL weekday number |
| `day_name` | Day name |
| `is_weekend` | Weekend flag |

## `dim_district`

| Column | Purpose |
|---|---|
| `district_key` | Warehouse surrogate key |
| `district_id` | Source natural key |

## `dim_client`

| Column | Purpose |
|---|---|
| `client_key` | Warehouse surrogate key |
| `client_id` | Source natural key |
| `district_key` | FK to district |
| `created_at` | Insert timestamp |

## `dim_account`

SCD Type 2 account dimension.

| Column | Purpose |
|---|---|
| `account_key` | Warehouse surrogate key |
| `account_id` | Source natural key |
| `district_key` | FK to district |
| `frequency` | Source frequency attribute |
| `open_date` | Account opening date |
| `valid_from` | SCD2 start |
| `valid_to` | SCD2 end |
| `is_current` | Current-version flag |
| `row_hash` | SHA2 change-detection hash |
| `created_at` | Insert timestamp |

## `bridge_account_client`

**Grain:** one row per source disposition.

| Column | Purpose |
|---|---|
| `bridge_key` | Warehouse key |
| `disp_id` | Source disposition key |
| `account_key` | FK to account |
| `client_key` | FK to client |
| `relationship_type` | Relationship role |

## `dim_card`

| Column | Purpose |
|---|---|
| `card_key` | Warehouse surrogate key |
| `card_id` | Source card key |
| `disp_id` | Source disposition |
| `account_key` | Related account |
| `client_key` | Related client |
| `card_type` | Card category |
| `issued_date` | Issue date |

## `fact_transactions`

**Grain:** one row per banking transaction.

| Column | Purpose |
|---|---|
| `transaction_key` | Warehouse surrogate key |
| `trans_id` | Source transaction key |
| `account_key` | FK to account |
| `date_key` | FK to date |
| `transaction_type` | Source transaction type |
| `operation` | Source operation |
| `k_symbol` | Source category symbol |
| `amount` | Original amount |
| `signed_amount` | Signed cashflow amount |
| `balance` | Balance |
| `cashflow_direction` | `INFLOW`, `OUTFLOW` or `OTHER` |
| `bank` | Counterparty bank |
| `counterparty_account` | Counterparty account |
| `created_at` | Insert timestamp |

Cashflow convention:

```text
PRIJEM         → INFLOW  → +amount
VYDAJ / VYBER  → OUTFLOW → -amount
```

## `fact_loans`

**Grain:** one row per loan.

| Column | Purpose |
|---|---|
| `loan_key` | Warehouse surrogate key |
| `loan_id` | Source natural key |
| `account_key` | FK to account |
| `date_key` | FK to date |
| `loan_amount` | Principal |
| `duration_months` | Duration |
| `monthly_payment` | Scheduled monthly payment |
| `scheduled_total` | `duration × monthly_payment` |
| `loan_status` | Source status code |
| `created_at` | Insert timestamp |

## `mart_account_monthly`

**Grain:** one row per account and month.

| Column | Purpose |
|---|---|
| `account_key` | Account |
| `calendar_year` | Year |
| `calendar_month` | Month |
| `year_month_label` | `YYYY-MM` |
| `transaction_count` | Monthly transaction count |
| `total_inflow` | Monthly inflow |
| `total_outflow` | Monthly outflow |
| `net_cashflow` | Net monthly cashflow |
| `avg_balance` | Average balance |
| `min_balance` | Minimum balance |
| `max_balance` | Maximum balance |
| `refreshed_at` | Refresh timestamp |

# Governance / operational objects

## `etl_run_log`

Core fields:

```text
run_id
process_name
start_time
end_time
run_status
rows_affected
error_message
executed_by
```

## `dim_account_audit`

Stores old/new JSON snapshots for account-dimension changes.

## `governance_test_run`

Stores one row per governance-suite execution.

## `governance_test_result`

Stores detailed assertions with:

```text
test_domain
test_name
severity
expected_value
observed_value
affected_rows
test_status
test_details
```

## `data_lineage_registry`

Stores source-to-target lineage and business purpose.
