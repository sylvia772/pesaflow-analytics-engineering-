-- =============================================================================
-- mart_rfm_segments.sql
-- Purpose: Segment customers by Recency, Frequency and Monetary value
-- Grain: One row per customer who has borrowed at least once
-- Consumers: Product team (targeting), collections (prioritisation)
-- Key business question: "Who are our best customers and who are we losing?"
-- Key decisions:
--   - Reference date: current_date() so segments update automatically
--   - Only includes customers who have borrowed (never_borrowed = false)
--     No point segmenting someone who has never taken a loan
--   - Scoring 1-5 using ntile(5) window function — splits customers
--     into 5 equal groups based on each RFM dimension
--   - Segment labels assigned based on combined RFM score
-- New technique: ntile() window function for equal-sized scoring buckets
-- =============================================================================

{{ config(materialized='table') }}

with borrowers as (
    -- only customers who have actually borrowed
    select
        customer_id,
        full_name,
        country,
        gender,
        total_loans,
        total_borrowed,
        last_loan_date,
        first_loan_date,
        default_rate,
        latest_credit_score,
        is_flagged_test_account
    from {{ ref('mart_customer_profile') }}
    where never_borrowed = false
    and is_flagged_test_account = false
),

rfm_raw as (
    select
        customer_id,
        full_name,
        country,
        gender,
        total_loans,
        total_borrowed,
        last_loan_date,
        first_loan_date,
        default_rate,
        latest_credit_score,

        -- RECENCY: days since last loan
        -- lower days = more recent = better = higher score
        date_diff(current_date(), last_loan_date, day) as days_since_last_loan,

        -- FREQUENCY: total loans taken
        total_loans as frequency,

        -- MONETARY: total amount borrowed
        total_borrowed as monetary

    from borrowers
),

rfm_scored as (
    select
        *,

        -- ntile(5) splits customers into 5 equal groups
        -- for recency: we REVERSE the score because fewer days = better
        -- ntile gives 1 to least recent, 5 to most recent
        6 - ntile(5) over (order by days_since_last_loan desc)  as recency_score,

        -- for frequency: more loans = better = higher score
        ntile(5) over (order by frequency asc)                  as frequency_score,

        -- for monetary: more borrowed = better = higher score
        ntile(5) over (order by monetary asc)                   as monetary_score

    from rfm_raw
),

rfm_combined as (
    select
        *,
        -- combined RFM score out of 15
        recency_score + frequency_score + monetary_score        as rfm_total_score,

        -- segment label based on score combination
        case
            -- Champions: high on all three
            when recency_score >= 4
                and frequency_score >= 4
                and monetary_score >= 4
                then 'Champion'

            -- Loyal: frequent borrowers, not necessarily recent
            when frequency_score >= 4
                and monetary_score >= 3
                then 'Loyal'

            -- At Risk: used to be good, haven't borrowed recently
            when recency_score <= 2
                and frequency_score >= 3
                then 'At Risk'

            -- Lost: low recency, low frequency
            when recency_score <= 2
                and frequency_score <= 2
                then 'Lost'

            -- New: recent first loan, low frequency
            when recency_score >= 4
                and frequency_score <= 2
                then 'New'

            -- Promising: recent, moderate frequency
            when recency_score >= 3
                and frequency_score >= 2
                then 'Promising'

            -- Everyone else
            else 'Needs Attention'
        end                                                      as rfm_segment

    from rfm_scored
)

select
    customer_id,
    full_name,
    country,
    gender,
    total_loans,
    total_borrowed,
    last_loan_date,
    first_loan_date,
    days_since_last_loan,
    recency_score,
    frequency_score,
    monetary_score,
    rfm_total_score,
    rfm_segment,
    default_rate,
    latest_credit_score
from rfm_combined
order by rfm_total_score desc