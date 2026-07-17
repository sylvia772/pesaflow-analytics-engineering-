-- =============================================================================
-- fact_loans.sql
-- Purpose: Central fact table — one row per loan with aggregated repayment 
--          and application context attached
-- Grain: One row per loan
-- Consumers: Analysts, ML team, credit risk, collections
-- Key decisions:
--   - LEFT JOIN to repayments — verified 8 loans have zero repayments
--     (newly disbursed or never paid before default). Inner join would
--     silently drop these from the fact table.
--   - LEFT JOIN to loan_applications — every loan traces back to exactly
--     one approved application (verified 1:1, no duplication risk)
--   - repayment aggregates calculated here so consumers don't need to
--     repeat this join/aggregation logic themselves
-- =============================================================================


{{ config(
    materialized='table',
    unique_key='loan_id'
) }}

with loans as (
    select * from {{ ref('stg_loans') }}

),

applications as (
    select * from {{ ref('stg_loan_applications') }}
),
repayment_summary as (
    select
        loan_id,
        count(*)                                      as total_repayments,
        sum(amount_paid)                              as total_amount_paid,
        sum(amount_due)                                as total_amount_due,
        max(days_late)                                as max_days_late,
        avg(days_late)                                as avg_days_late,
        countif(is_partial = true)                    as partial_payment_count,
        countif(days_late = 0)                         as on_time_payment_count,
        countif(days_late > 0)                         as late_payment_count,
        max(payment_date)                               as last_payment_date,
        min(payment_date)                               as first_payment_date
    from {{ ref('stg_repayments') }}
    group by loan_id
),

joined as (
    select
        l.loan_id,
        l.application_id,
        l.customer_id,
        l.disbursement_date,
        l.product_type,
        l.principal_amount,
        l.interest_rate,
        l.tenure_days,
        l.daily_repayment_amount,
        l.total_repayable,
        l.currency,
        l.disbursement_channel,
        l.loan_officer_id,
        l.status                                      as loan_status,
        l.due_date,
        l.completion_date,

        -- context from the original application
        a.loan_purpose,
        a.country,
        a.channel                                     as application_channel,
        a.processing_time_hours,

        -- repayment aggregates — null/zero if loan has no repayments yet
        coalesce(rs.total_repayments, 0)              as total_repayments,
        coalesce(rs.total_amount_paid, 0)             as total_amount_paid,
        coalesce(rs.total_amount_due, 0)              as total_amount_due,
        rs.max_days_late,
        rs.avg_days_late,
        coalesce(rs.partial_payment_count, 0)         as partial_payment_count,
        coalesce(rs.on_time_payment_count, 0)         as on_time_payment_count,
        coalesce(rs.late_payment_count, 0)            as late_payment_count,
        rs.last_payment_date,
        rs.first_payment_date,

        -- repayment progress — how much of total_repayable has been paid
        safe_divide(
            coalesce(rs.total_amount_paid, 0),
            l.total_repayable
        )                                              as repayment_progress_pct,

        -- flag loans with zero repayments — useful for analysts to spot
        -- newly disbursed loans or loans that defaulted immediately
        case
            when rs.total_repayments is null then true
            else false
        end                                            as has_zero_repayments

    from loans l
    left join applications a
        on l.application_id = a.application_id
    left join repayment_summary rs
        on l.loan_id = rs.loan_id
)

select * from joined