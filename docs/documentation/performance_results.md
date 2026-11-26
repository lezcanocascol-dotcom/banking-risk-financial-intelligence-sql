# SQL Performance Engineering Results

## Case 1 — Transaction Velocity

Measured:

| Stage | Time |
|---|---:|
| Before | ~27,354 ms |
| After composite-index candidate | ~32,427 ms |

Result:

```text
~18.54% slower
```

The tested composite index did not improve the large window-function workload.

## Case 2 — SARGability

Before:

```sql
WHERE YEAR(`date`) = 1998
```

Time:

```text
~486 ms
```

After:

```sql
WHERE `date` >= '1998-01-01'
  AND `date` < '1999-01-01'
```

Time:

```text
~395 ms
```

Improvement:

```text
~18.72%
```

## Case 3 — Account activity

Baseline:

```text
~28.10 ms
```

Covering index:

```text
~9.57 ms
```

Improvement:

```text
~65.94%
```

# Main conclusion

```text
More indexes ≠ automatically faster SQL
```

Optimization decisions should be based on measured plans and workloads, not assumptions.
