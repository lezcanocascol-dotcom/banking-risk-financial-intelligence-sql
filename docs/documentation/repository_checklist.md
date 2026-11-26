# Repository Publication Checklist

## SQL

- [ ] Module 01 files are present
- [ ] Module 02 file is present
- [ ] Module 03 uses canonical filename `03_sql_performance_engineering.sql`
- [ ] Module 03 contains no unresolved placeholders
- [ ] Module 04 executes after source import
- [ ] Module 05 contains the Safe-Updates-compatible `DELETE`
- [ ] Module 06 governance suite executes
- [ ] Module 07 insight views execute

## Module 03 benchmark caution

Do not invent a missing isolated composite-index benchmark.

Safe documented results:

```text
Transaction Velocity:
27,354 ms → 32,427 ms

SARGable date filter:
486 ms → 395 ms

Account activity:
28.10 ms → 9.57 ms using covering index
```

## Module 05 correction

Corrected full-refresh line:

```sql
DELETE FROM mart_account_monthly
WHERE account_key > 0;
```

## Data

- [ ] Raw database dump excluded
- [ ] No private data added
- [ ] Data source documented
- [ ] `data/raw/` contains no large dump

## Screenshots

- [ ] README paths match actual filenames
- [ ] No credentials visible
- [ ] Screenshots are readable
- [ ] Strongest screenshots are used in README

## Documentation

- [ ] `README.md`
- [ ] `docs/architecture/architecture.md`
- [ ] `docs/documentation/data_source.md`
- [ ] `docs/documentation/data_dictionary.md`
- [ ] `docs/documentation/execution_guide.md`
- [ ] `docs/documentation/performance_results.md`
- [ ] `docs/documentation/technical_decisions.md`

## Suggested repository name

```text
banking-risk-financial-intelligence-sql
```

## Suggested description

```text
Advanced MySQL portfolio: 1M+ banking transactions, financial analytics, credit-risk features, performance engineering, dimensional modeling, automation and data governance.
```

## Suggested topics

```text
sql
mysql
data-analytics
business-intelligence
financial-analytics
credit-risk
data-warehouse
dimensional-modeling
query-optimization
data-quality
data-governance
analytics-engineering
```
