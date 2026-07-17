-- =============================================================================
-- stg_repayments.sql
-- Purpose: Clean repayment transaction records
-- Grain: One row per repayment transaction
-- Source: raw_pesaflow.repayments
-- Key decisions:
--   - is_partial comes as Python string "True"/"False" — cast to proper bool
--   - days_late = 0 means on-time payment (not missing data, a real value)
--   - running_balance kept as-is — useful for window function validation later
-- =============================================================================

{{ config(materialized='view') }}

with source as (
    select * from {{ source('raw_pesaflow', 'repayments') }}
),

renamed as (
    select
        repayment_id,
        loan_id,
        customer_id,

        safe.parse_date('%Y-%m-%d', payment_date)    as payment_date,

        cast(amount_due as numeric)                  as amount_due,
        cast(amount_paid as numeric)                  as amount_paid,

        payment_method,

        cast(days_late as numeric)                   as days_late,

        -- Python boolean strings "True"/"False" → proper BigQuery bool
        case
            when is_partial = 'True' then true
            when is_partial = 'False' then false
            else null
        end                                          as is_partial,

        cast(running_balance as numeric)             as running_balance,

        safe.parse_timestamp('%Y-%m-%d %H:%M:%S', created_at) as created_at

    from source
),

cleaned as (
    select * from renamed
    where repayment_id != 'nan'
    and repayment_id is not null
)

select * from cleaned