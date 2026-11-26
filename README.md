# Banking Risk & Financial Intelligence
## Advanced SQL Portfolio | MySQL 8.0

> End-to-end banking analytics project covering data profiling, advanced SQL, query optimization, dimensional modeling, production SQL, governance, credit-risk analytics and executive business insights.

## Project at a glance

This portfolio transforms the **PKDD'99 Financial** relational banking dataset into a governed analytical data warehouse and an executive insight layer.

The project works with:

- **1,056,320 banking transactions**
- **682 loans**
- **8 operational source tables**
- More than **1 million relational records**
- Analytical schema: `banking_financial_dw`

The analytical lifecycle is:

**Source data → profiling → analytics → performance engineering → dimensional modeling → production automation → governance → business insights**

## Target roles

- Data Analyst
- BI Analyst
- Risk Data Analyst
- Financial Data Analyst
- Analytics Engineer
- SQL-heavy Business Intelligence roles

## Technology

- MySQL 8.0
- MySQL Workbench
- CTEs and recursive CTEs
- Window functions
- Stored procedures
- Transactions
- Triggers
- JSON audit logging
- Information Schema / SYS schema
- Dimensional modeling
- Git / GitHub

## Dataset

The project uses the **PKDD'99 Financial dataset** available from the CTU Relational Dataset Repository:

https://relational.fel.cvut.cz/dataset/Financial

Operational source tables:

```text
account
card
client
disp
district
loan
order
trans
```

The raw source database is intentionally **not redistributed** in this repository.

# Architecture

```mermaid
flowchart LR
    A["CTU PKDD'99<br/>Financial Dataset"] --> B["banking_financial_sql<br/>Operational Source"]
    B --> C["01 Profiling<br/>& Data Quality"]
    C --> D["02 Advanced<br/>Financial Analytics"]
    D --> E["03 SQL Performance<br/>Engineering"]
    B --> F["04 Enterprise<br/>Data Modeling"]
    F --> G["banking_financial_dw<br/>Analytical Warehouse"]
    G --> H["05 Production SQL<br/>& Automation"]
    H --> I["06 Testing, Audit<br/>& Governance"]
    I --> J["07 Final<br/>Business Insights"]
    J --> K["Executive KPIs / Risk / Segmentation / BI"]
```

More detail: [`docs/architecture/architecture.md`](docs/architecture/architecture.md)

# Analytical data model

```mermaid
flowchart TB
    DD["Dim_Date"]
    DIST["Dim_District"]
    DA["Dim_Account<br/>SCD Type 2"]
    DC["Dim_Client"]
    CARD["Dim_Card"]
    BRIDGE["Bridge_Account_Client"]
    FT["Fact_Transactions"]
    FL["Fact_Loans"]
    MART["Mart_Account_Monthly"]

    DIST --> DA
    DIST --> DC
    DA --> BRIDGE
    DC --> BRIDGE
    DA --> CARD
    DC --> CARD
    DA --> FT
    DD --> FT
    DA --> FL
    DD --> FL
    DA --> MART
```

Key modeling techniques:

- Star-schema principles
- Surrogate and natural keys
- Explicit fact grain
- Bridge table
- SCD Type 2
- SHA2 change detection
- Referential integrity
- Source-to-target reconciliation

# Project modules

| Module | Area | What it demonstrates |
|---|---|---|
| **01** | Profiling & Data Quality | Structural profiling, NULLs, duplicates, orphan checks, temporal checks and DQ scorecard |
| **02** | Advanced Financial Analytics | CTEs, windows, `LAG`, rolling metrics, cohorts, `NTILE`, point-in-time features |
| **03** | SQL Performance Engineering | `EXPLAIN ANALYZE`, SARGability, composite/covering/invisible indexes and benchmarks |
| **04** | Enterprise Data Modeling | Analytical DW, dimensions, facts, SCD2, bridge table, surrogate keys and reconciliation |
| **05** | Production SQL & Automation | Procedures, transactions, handlers, diagnostics, ETL logs, JSON audit and orchestration |
| **06** | Testing, Audit & Governance | 20-test framework, lineage registry, severity model, integrity tests and scorecard |
| **07** | Final Business Insights | Executive KPIs, segmentation, loan analytics, risk proxy, anomalies and district analysis |

# Advanced SQL techniques

```sql
WITH RECURSIVE ...
LAG(...) OVER (...)
SUM(...) OVER (...)
NTILE(5) OVER (...)
RANK() OVER (...)
DENSE_RANK() OVER (...)
EXPLAIN ANALYZE
GET DIAGNOSTICS
SIGNAL SQLSTATE '45000'
RESIGNAL
START TRANSACTION
COMMIT
ROLLBACK
JSON_OBJECT(...)
SHA2(...)
NULLIF(...)
```

Also demonstrated:

- SARGable rewrites
- Composite and covering indexes
- Invisible indexes
- Index redundancy analysis
- Stored procedures
- Error handlers
- Audit triggers
- Parameter validation
- Operational logging

# Performance engineering results

| Test | Before | After | Result |
|---|---:|---:|---:|
| Transaction Velocity window workload | ~27,354 ms | ~32,427 ms | **18.54% slower** |
| 1998 date filter / SARGable rewrite | ~486 ms | ~395 ms | **18.72% faster** |
| Account activity / covering index | ~28.10 ms | ~9.57 ms | **65.94% faster** |

The composite index tested against the large window-function workload did **not** improve performance. That negative result is intentionally retained.

Full notes: [`docs/documentation/performance_results.md`](docs/documentation/performance_results.md)

# Production SQL

Implemented patterns include:

- Full analytical mart refresh
- Parameterized monthly refresh
- `START TRANSACTION / COMMIT / ROLLBACK`
- `EXIT HANDLER FOR SQLEXCEPTION`
- `GET DIAGNOSTICS`
- `RESIGNAL`
- ETL run logging
- Parameter validation with `SIGNAL`
- JSON audit snapshots
- `AFTER INSERT` / `AFTER UPDATE` triggers
- Pipeline orchestration
- Operational monitoring

# Automated governance framework

Module 06 covers:

- Source-to-target reconciliation
- Fact-grain uniqueness
- Referential integrity
- SCD Type 2 integrity
- Bridge integrity
- Production mart reconciliation
- ETL monitoring
- Audit trigger availability
- Data-lineage coverage
- Dimension coverage

Each test stores expected value, observed value, affected rows, severity, status, details and timestamp.

Severity:

```text
CRITICAL
HIGH
MEDIUM
LOW
```

Results:

```text
PASS
FAIL
REVIEW
```

# Financial analytics and risk

## Point-in-time design

Credit features use only transactions from the **90 days before the loan date** to avoid post-loan data leakage.

## Financial-stress risk proxy

Signals:

- Loan burden
- Payment burden
- Balance volatility
- Pre-loan net cashflow

Bands:

```text
HIGH
MEDIUM_HIGH
MEDIUM
LOW
```

This is a **portfolio analytical heuristic**, not a validated production credit score.

## Transaction anomalies

Large transaction jumps are labelled `ANOMALY_CANDIDATE`, not confirmed fraud.

# Business insight layer

Outputs include:

- Executive KPIs
- Monthly financial trends
- Account segmentation
- Loan portfolio summaries
- 90-day pre-loan features
- Financial-stress risk proxy
- High-priority loan candidates
- Transaction anomaly candidates
- District-level financial performance
- Export-ready datasets

# Evidence

## Data warehouse validation

![Star schema validation](docs/screenshots/04_data_modeling/06_star_schema_validation.png)

## Production validation

![Operational validation](docs/screenshots/05_production_sql/08_operational_validation_summary.png)

## Governance scorecard

![Governance scorecard](docs/screenshots/06_testing_governance/08_final_governance_scorecard.png)

## Executive summary

![Executive summary](docs/screenshots/07_business_insights/08_executive_summary.png)

# Repository structure

```text
Banking_SQL_Portfolio/
├── sql/
│   ├── 01_profiling/
│   ├── 02_advanced_analytics/
│   ├── 03_performance/
│   ├── 04_data_modeling/
│   ├── 05_production_sql/
│   ├── 06_testing_governance/
│   └── 07_business_insights/
├── docs/
│   ├── architecture/
│   ├── documentation/
│   └── screenshots/
├── data/
│   ├── raw/
│   └── outputs/
├── README.md
└── .gitignore
```

# How to reproduce

Execution order:

```text
01 → 02 → 03 → 04 → 05 → 06 → 07
```

Detailed guide:

[`docs/documentation/execution_guide.md`](docs/documentation/execution_guide.md)

# Key engineering decisions

1. Temporal integrity for credit features.
2. SCD Type 2 for account history.
3. Explicit fact grain.
4. Transaction-safe mart refreshes.
5. JSON change auditing.
6. Measured query optimization.
7. Governance before executive insights.
8. Conservative interpretation of risk and anomalies.

More detail:

[`docs/documentation/technical_decisions.md`](docs/documentation/technical_decisions.md)

# Limitations

- Analytical portfolio implementation, not a production banking platform.
- Risk proxy is not a validated regulatory credit model.
- Anomaly rules identify investigation candidates, not fraud.
- Source loan-status codes are preserved.
- Privileges can affect optional role/event functionality.
- Raw source data is not committed.

# Recruiter takeaway

This project demonstrates the ability to move beyond isolated SQL queries and build a complete analytical system:

**data quality + advanced SQL + optimization + dimensional modeling + production automation + governance + business interpretation**
