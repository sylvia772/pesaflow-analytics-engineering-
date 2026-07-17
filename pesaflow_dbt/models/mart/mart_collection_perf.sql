-- =============================================================================
-- mart_collection_perf.sql
-- Purpose: Analyse collection strategy effectiveness on defaulted loans
-- Grain: One row per collection event with loan context attached
-- Consumers: Collections team, operations managers
-- Key business question: "Which collection strategies actually recover money?"
-- Key decisions:
--   - Joins collection_events to fact_loans for full loan context
--   - amount_recovered = 0 is valid — means attempt was made but failed
--   - Aggregated metrics per event_type and outcome for strategy comparison
-- =============================================================================

{{ config(materialized='table') }}

with collection_events as (
    select * from {{ ref('stg_collection_events') }}
),

loans as (
    select
        loan_id,
        customer_id,
        principal_amount,
        total_repayable,
        total_amount_paid,
        loan_status,
        currency,
        country,
        product_type
    from {{ ref('fact_loans') }}
    where loan_status in ('defaulted', 'written_off')
),

joined as (
    select
        ce.event_id,
        ce.loan_id,
        ce.customer_id,
        ce.event_date,
        ce.event_type,
        ce.outcome,
        ce.amount_recovered,
        ce.agent_id,
        ce.notes,

        -- loan context
        l.principal_amount,
        l.total_repayable,
        l.total_amount_paid,
        l.loan_status,
        l.currency,
        l.country,
        l.product_type,

        -- how much is still outstanding on this loan?
        l.total_repayable - l.total_amount_paid    as outstanding_balance,

        -- recovery rate for this specific event
        safe_divide(
            ce.amount_recovered,
            l.total_repayable - l.total_amount_paid
        )                                           as event_recovery_rate,

        -- was this event successful?
        case
            when ce.outcome = 'successful' then true
            else false
        end                                         as is_successful

    from collection_events ce
    left join loans l
        on ce.loan_id = l.loan_id
)

select * from joined