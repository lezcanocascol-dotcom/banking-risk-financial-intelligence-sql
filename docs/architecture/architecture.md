# Architecture

## End-to-end architecture

```mermaid
flowchart LR
    SRC["PKDD'99 Financial<br/>CTU Repository"]
    OPS["banking_financial_sql<br/>Operational source"]
    P["01 Profiling"]
    A["02 Analytics"]
    PERF["03 Performance"]
    DW["04 banking_financial_dw<br/>Warehouse"]
    PROD["05 Production SQL"]
    GOV["06 Governance"]
    BI["07 Business Insights"]
    OUT["CSV / BI / Portfolio"]

    SRC --> OPS
    OPS --> P
    P --> A
    A --> PERF
    OPS --> DW
    DW --> PROD
    PROD --> GOV
    GOV --> BI
    BI --> OUT
```

## Analytical model

```mermaid
flowchart TB
    DD["Dim_Date"]
    DIST["Dim_District"]
    DC["Dim_Client"]
    DA["Dim_Account<br/>SCD2"]
    BR["Bridge_Account_Client"]
    CARD["Dim_Card"]
    FT["Fact_Transactions"]
    FL["Fact_Loans"]
    MART["Mart_Account_Monthly"]

    DIST --> DC
    DIST --> DA
    DC --> BR
    DA --> BR
    DC --> CARD
    DA --> CARD
    DD --> FT
    DA --> FT
    DD --> FL
    DA --> FL
    DA --> MART
```

## Fact grain

`fact_transactions`: one row per `trans_id`.

`fact_loans`: one row per `loan_id`.

`mart_account_monthly`: one row per `(account_key, year_month_label)`.

## SCD Type 2

`dim_account` uses:

```text
account_key
account_id
valid_from
valid_to
is_current
row_hash
```

SHA2 is used for tracked-attribute change detection.

## Production flow

```mermaid
sequenceDiagram
    participant S as Source
    participant D as Dim_Account SCD2
    participant M as Monthly Mart
    participant L as ETL Log
    participant G as Governance Tests

    S->>D: Refresh account versions
    D->>M: Refresh account-month metrics
    M->>L: Persist execution status
    L->>G: Operational checks
    M->>G: Reconciliation checks
    G-->>G: PASS / FAIL / REVIEW
```
