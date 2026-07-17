# PesaFlow Analytics Engineering Pipeline

An end-to-end analytics engineering pipeline for PesaFlow — a fictional 
African digital lending and BNPL platform operating across Nigeria, Kenya 
and Ghana (2021-2024).

This is the third and most technically advanced project in a series of 
portfolio projects documenting a self-directed journey into analytics 
engineering.

---

## The Problem This Solves

PesaFlow's operational data lives in PostgreSQL — a transactional database 
optimised for writing fast, not for answering business questions.

The credit risk team needs to know who to approve. The collections team 
needs to know which defaulted loans are worth chasing. The ML team needs 
clean, structured features to train a default prediction model. The product 
team needs to understand which customer segments are growing and which are 
at risk.

None of these questions can be answered reliably from raw transactional 
tables. This pipeline bridges that gap.

---

## Architecture
PostgreSQL (PesaFlow operational database)
↓
Python + SQLAlchemy (extract_to_bigquery.py)
↓
BigQuery: raw_pesaflow (Bronze — raw, untouched)
↓
dbt staging models (Silver — clean, typed, standardised)
↓
BigQuery: staging_pesaflow
↓
dbt mart models (Gold — business-ready, star schema)
↓
BigQuery: mart_pesaflow
↓
Python (export_to_parquet.py) → Parquet + JSON files

---

## Tech Stack

| Tool | Purpose |
|------|---------|
| PostgreSQL | Source — operational lending database |
| Python + SQLAlchemy | Extract from PostgreSQL |
| pandas | Transform dataframes |
| google-cloud-bigquery | Load into BigQuery |
| dbt-bigquery | Transform inside BigQuery |
| dbt_utils | Surrogate keys and utility functions |
| dbt_expectations | Advanced data quality testing |
| BigQuery | Cloud analytical warehouse |
| Git + GitHub | Version control |

---

## Data

6 source tables across 3 countries:

| Table | Rows | Description |
|-------|------|-------------|
| customers | 505 | Borrower profiles |
| loan_applications | 800 | All applications (approved/rejected/pending) |
| loans | 594 | Approved and disbursed loans |
| repayments | 2000 | Individual repayment transactions |
| collection_events | 300 | Recovery attempts on defaulted loans |
| credit_scores | 1500 | Credit score snapshots over time |

---

## Gold Layer — Star Schema
    mart_customer_profile (DIMENSION)
                      |
fact_loans (FACT) ────────┤
|
mart_cohort_analysis (DERIVED)
mart_rfm_segments (DERIVED DIMENSION)
mart_collection_perf (DERIVED FACT)
### fact_loans
One row per loan. Central fact table. Pre-aggregates repayment 
context so consumers don't need to repeat complex joins.
Key insight from data: defaulted loans have 89% avg repayment 
progress — they default near the finish line, not at the start.

### mart_customer_profile
One row per customer — all 505, including 156 who never borrowed.
Key decision: start from customers not loans so non-converting 
registered users are visible to the product team.

### mart_cohort_analysis
One row per cohort per month since first loan.
Answers: "Do customers who joined in January repay better than 
those who joined in June?"

### mart_rfm_segments
One row per borrowing customer with segment label.
Segments: Champion, Loyal, Promising, At Risk, Lost, New, 
Needs Attention.
Key insight: Champions have the highest default rate (25%) — 
high borrowers may be over-leveraged.

### mart_collection_perf
One row per collection event on defaulted/written_off loans.
Answers: "Which recovery strategies actually work?"

---

## Data Quality

32 dbt tests covering:
- Primary key uniqueness and not-null checks
- Accepted values for status, currency, country, segments
- Numeric range validation using dbt_expectations
- RFM score bounds (1-5)
- Default rate bounds (0-1)

```bash
dbt test
```

---

## Key Design Decisions

**Why PostgreSQL → BigQuery (not Excel)?**
Real fintech data lives in transactional databases. This project 
simulates a production extraction pattern — SQLAlchemy connects 
to PostgreSQL, extracts all tables, loads raw into BigQuery.

**Why flag test accounts instead of deleting?**
15 test accounts were identified in the customer data. 12 of 15 
had real loan history attached — deleting them would have orphaned 
those loan records across 4 tables (referential integrity).

**Why LEFT JOIN in fact_loans?**
8 loans have zero repayments (newly disbursed or never paid before 
defaulting). An INNER JOIN would silently drop these valid loans.

**Why start mart_customer_profile from customers not loans?**
156 customers (31%) registered but never borrowed. If we started 
from loans we'd lose this entire segment — critical for product 
analysis on conversion rates.

**Why keep local currencies?**
KES, GHS, NGN kept in local currency. USD conversion is a business 
decision made by the analyst downstream using the right exchange 
rate for the right date — not a pipeline decision.

**On incremental models:**
fact_loans is designed for incremental loading in production — 
processing only loans newer than the last run using created_at 
as the watermark. Reverted to full refresh for this portfolio 
project due to BigQuery free tier DML restrictions.

---

## Error Handling

export_to_parquet.py implements structured logging and per-table 
error handling. If one table fails to export, the script logs the 
error and continues to the next table rather than crashing entirely. 
All results are saved to export_log.txt for review.

---
---

## Author

Sylvia — Data Analyst | Analytics Engineering
GitHub: [@sylvia772](https://github.com/sylvia772)

*Part of a self-directed analytics engineering learning series. 
Each project builds on the last — this is project three of three.*