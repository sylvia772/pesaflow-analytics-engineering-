-- =============================================================================
-- mart_customer_profile.sql
-- Purpose: One row per customer summarising full loan/repayment history
-- Grain: One row per customer
-- Consumers: ML team (default prediction features), product team (segmentation)
-- Key decisions:
--   - Starts from stg_customers (ALL 505) not fact_loans (only 349 with loans)
--     Verified 156 customers have never had a loan — they still matter for
--     product analysis ("why don't they convert to borrowers?")
--   - LEFT JOIN to fact_loans so non-borrowers appear with null/zero metrics
--     rather than being silently excluded
-- =============================================================================

{{ config(materialized='table') }}

with customers as (
    select * from {{ ref('stg_customers') }}
),

loan_aggregates as (
    select
        customer_id,
        count(*)                                       as total_loans,
        countif(loan_status = 'completed')             as loans_completed,
        countif(loan_status = 'defaulted')              as loans_defaulted,
        countif(loan_status = 'active')                 as loans_active,
        countif(loan_status = 'written_off')            as loans_written_off,

        sum(principal_amount)                           as total_borrowed,
        avg(principal_amount)                           as avg_loan_amount,
        max(principal_amount)                            as max_loan_amount,

        min(disbursement_date)                           as first_loan_date,
        max(disbursement_date)                           as last_loan_date,

        avg(repayment_progress_pct)                      as avg_repayment_progress,

        countif(has_zero_repayments = true)             as loans_never_paid

    from {{ ref('fact_loans') }}
    group by customer_id
),

credit_score_latest as (
    -- Get the most recent credit score per customer
    select
        customer_id,
        score_value as latest_credit_score,
        score_date as latest_score_date
    from {{ ref('stg_credit_scores') }}
    qualify row_number() over (
        partition by customer_id order by score_date desc
    ) = 1
),

profile as (
    select
        c.customer_id,
        c.full_name,
        c.gender,
        c.date_of_birth,
        c.country,
        c.city,
        c.device_type,
        c.kyc_status,
        c.employment_status,
        c.monthly_income,
        c.registration_date,
        c.is_flagged_test_account,

        -- loan history — null/zero if customer never borrowed
        coalesce(la.total_loans, 0)                    as total_loans,
        coalesce(la.loans_completed, 0)                as loans_completed,
        coalesce(la.loans_defaulted, 0)                as loans_defaulted,
        coalesce(la.loans_active, 0)                    as loans_active,
        coalesce(la.loans_written_off, 0)               as loans_written_off,
        coalesce(la.total_borrowed, 0)                  as total_borrowed,
        la.avg_loan_amount,
        la.max_loan_amount,
        la.first_loan_date,
        la.last_loan_date,
        la.avg_repayment_progress,
        coalesce(la.loans_never_paid, 0)                as loans_never_paid,

        -- default rate — key ML feature
        safe_divide(
            coalesce(la.loans_defaulted, 0),
            coalesce(la.total_loans, 0)
        )                                                as default_rate,

        -- credit score
        cs.latest_credit_score,
        cs.latest_score_date,

        -- flag customers who registered but never borrowed
        case
            when la.total_loans is null then true
            else false
        end                                              as never_borrowed

    from customers c
    left join loan_aggregates la
        on c.customer_id = la.customer_id
    left join credit_score_latest cs
        on c.customer_id = cs.customer_id
)

select * from profile