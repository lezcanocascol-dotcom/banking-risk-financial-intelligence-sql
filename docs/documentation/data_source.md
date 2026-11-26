# Data Source

## Dataset

**PKDD'99 Financial**

Public source:

https://relational.fel.cvut.cz/dataset/Financial

The CTU Relational Dataset Repository describes the dataset as real financial relational data.

Repository metadata:

- 8 tables
- 1,090,086 rows across the database
- 55 columns
- 682 loan target rows
- Numeric, string and temporal data
- Missing values

Largest project table:

```text
trans: 1,056,320 rows
```

## Source tables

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

## Temporal constraint

The source documentation highlights that temporal integrity matters for loan analysis.

For that reason, Module 07 uses only transactions available before each loan start date.

Main point-in-time window:

```text
loan_date - 90 days
        ↓
historical transactions only
        ↓
loan_date
```

No post-loan transactions are used in those features.

## Raw-data policy

The raw database dump should not be committed to the portfolio repository.

Instead:

1. Obtain the dataset from CTU.
2. Import it locally.
3. Use schema name `banking_financial_sql`.
4. Run the project modules in order.
