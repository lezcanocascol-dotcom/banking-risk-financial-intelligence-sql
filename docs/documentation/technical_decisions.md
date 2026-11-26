# Technical Decisions

## Separate source and warehouse schemas

```text
banking_financial_sql → source
banking_financial_dw  → analytical warehouse
```

## Point-in-time credit features

Risk features use only the 90 days before the loan date.

Purpose:

- prevent post-event leakage
- keep features historically valid
- respect temporal causality

## Risk proxy, not credit score

The project deliberately uses the term:

```text
risk_proxy
```

It is not presented as a regulatory or production lending model.

## Anomaly candidate, not fraud

Large transaction jumps are labelled:

```text
ANOMALY_CANDIDATE
```

A rule-based anomaly cannot prove fraudulent intent.

## Explicit fact grain

```text
fact_transactions → one row per trans_id
fact_loans        → one row per loan_id
```

## SCD Type 2

Account history uses:

```text
valid_from
valid_to
is_current
row_hash
```

with `SHA2` change detection.

## Bridge table

`bridge_account_client` preserves source disposition relationships.

## Transaction-safe refresh

`DELETE` is used instead of `TRUNCATE` in the full mart refresh so the operation can participate in rollback.

## Error handling

Production procedures use:

```text
EXIT HANDLER
GET DIAGNOSTICS
ROLLBACK
RESIGNAL
```

## JSON audit

Account changes can be stored as old/new JSON snapshots.

## Measured optimization

`EXPLAIN ANALYZE` is used to validate index hypotheses.

A failed optimization is documented rather than hidden.

## Invisible indexes

Used to isolate optimizer behavior without physically dropping candidate indexes.

## Governance before insights

Executive outputs sit on top of reconciliation, integrity tests and operational checks.

## Optional privileged automation

Event Scheduler and role-management patterns are documented but not required.
