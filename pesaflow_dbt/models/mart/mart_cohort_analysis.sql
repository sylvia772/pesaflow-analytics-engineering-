-- =============================================================================
-- mart_cohort_analysis.sql
-- Purpose: Track loan repayment behaviour by customer cohort over time
-- Grain: One row per cohort_month + months_since_first_loan combination
-- Consumers: Product team, executives, credit risk
-- Key business question: "Do earlier cohorts repay better than recent ones?"
-- Key decisions:
--   - Cohort defined by first_loan_date month (not registration_date)
--     because we care about lending behaviour, not when they signed up
--   - months_since_first_loan calculated using date_diff
--   - retention_rate = customers still active (not defaulted/written_off)
--     as a percentage of the original cohort size
-- New technique: window functions — sum() over(), count() over()
-- =============================================================================

{{ config(materialized='table') }}

with customer_first_loan as (
    -- get each customer's cohort (month of their first loan)
    select
        customer_id,
        date_trunc(first_loan_date, month)           as cohort_month,
        first_loan_date
    from {{ ref('mart_customer_profile') }}
    where first_loan_date is not null
),

loan_activity as (
    -- join each loan to the customer's cohort
    select
        f.loan_id,
        f.customer_id,
        f.disbursement_date,
        f.loan_status,
        f.principal_amount,
        f.total_amount_paid,
        c.cohort_month,

        -- how many months after their first loan did this loan happen?
        date_diff(
            date_trunc(f.disbursement_date, month),
            c.cohort_month,
            month
        )                                            as months_since_first_loan

    from {{ ref('fact_loans') }} f
    inner join customer_first_loan c
        on f.customer_id = c.customer_id
),

cohort_size as (
    -- how many unique customers are in each cohort?
    select
        cohort_month,
        count(distinct customer_id)                  as cohort_customer_count
    from customer_first_loan
    group by cohort_month
),

cohort_activity as (
    -- aggregate loan activity per cohort per month period
    select
        la.cohort_month,
        la.months_since_first_loan,
        count(distinct la.customer_id)               as active_customers,
        count(la.loan_id)                             as total_loans,
        countif(la.loan_status = 'completed')         as completed_loans,
        countif(la.loan_status = 'defaulted')         as defaulted_loans,
        countif(la.loan_status = 'written_off')       as written_off_loans,
        sum(la.principal_amount)                      as total_disbursed,
        sum(la.total_amount_paid)                     as total_collected
    from loan_activity la
    group by la.cohort_month, la.months_since_first_loan
),

final as (
    select
        ca.cohort_month,
        ca.months_since_first_loan,
        cs.cohort_customer_count,
        ca.active_customers,
        ca.total_loans,
        ca.completed_loans,
        ca.defaulted_loans,
        ca.written_off_loans,
        ca.total_disbursed,
        ca.total_collected,

        -- retention rate — what % of original cohort is still active?
        safe_divide(
            ca.active_customers,
            cs.cohort_customer_count
        )                                             as retention_rate,

        -- default rate for this cohort at this point in time
        safe_divide(
            ca.defaulted_loans,
            ca.total_loans
        )                                             as default_rate,

        -- collection rate — how much of what was lent has been recovered?
        safe_divide(
            ca.total_collected,
            ca.total_disbursed
        )                                             as collection_rate

    from cohort_activity ca
    left join cohort_size cs
        on ca.cohort_month = cs.cohort_month
)

select * from final
order by cohort_month, months_since_first_loan