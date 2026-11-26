# Execution Guide

## Requirements

Recommended environment:

```text
MySQL 8.0.x
MySQL Workbench
```

Project development version:

```text
MySQL 8.0.43
```

## 1. Import source data

Obtain PKDD'99 Financial from:

https://relational.fel.cvut.cz/dataset/Financial

Import locally as:

```text
banking_financial_sql
```

## 2. Run modules in numerical order

### Module 01

```text
sql/01_profiling/01_database_baseline.sql
sql/01_profiling/02_data_quality_profiling.sql
```

### Module 02

```text
sql/02_advanced_analytics/02_advanced_financial_analytics.sql
```

### Module 03

```text
sql/03_performance/03_sql_performance_engineering.sql
```

### Module 04

```text
sql/04_data_modeling/04_enterprise_financial_data_modeling.sql
```

Creates:

```text
banking_financial_dw
```

### Module 05

```text
sql/05_production_sql/05_production_sql_automation.sql
```

### Module 06

```text
sql/06_testing_governance/06_testing_audit_governance.sql
```

### Module 07

```text
sql/07_business_insights/07_final_business_insights.sql
```

# Workbench notes

## Heavy window workload

For the one-million-row transaction-velocity benchmark, increase:

```text
Edit
→ Preferences
→ SQL Editor
→ MySQL Session
→ DBMS connection read timeout interval
```

Recommended during testing:

```text
600 seconds
```

## Safe Update Mode

The full mart refresh uses transactional `DELETE`, not `TRUNCATE`.

With Workbench Safe Updates enabled, use the corrected project form:

```sql
DELETE FROM mart_account_monthly
WHERE account_key > 0;
```

Ensure this corrected local version is the one committed.

## Optional privileged features

These are documented but not required:

- MySQL Event Scheduler
- `CREATE ROLE`
- privilege grants

# Validation order

After Modules 04–07 confirm:

1. Fact row counts reconcile.
2. Fact amounts reconcile.
3. No orphan fact keys.
4. Fact grains are unique.
5. Production mart refresh succeeds.
6. Governance suite executes.
7. Final business insight validation succeeds.
