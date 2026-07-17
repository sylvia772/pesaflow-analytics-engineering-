-- =============================================================================
-- stg_loans.sql
-- Purpose: Clean approved/disbursed loan records
-- Grain: One row per loan
-- Source: raw_pesaflow.loans
-- Key decisions:
--   - currency already clean here (GHS/NGN/KES) — no symbol stripping needed
--   - completion_date "None" → null for active/defaulted loans (correct,
--     they haven't completed yet)
--   - status has 4 values: active, completed, defaulted, written_off
-- =============================================================================

{{ config(materialized='view') }}

with source as (
    select * from {{ source('raw_pesaflow', 'loans') }}
),

renamed as (
    select
        loan_id,
        application_id,
        customer_id,

        safe.parse_date('%Y-%m-%d', disbursement_date) as disbursement_date,

        product_type,

        cast(principal_amount as numeric)            as principal_amount,
        cast(interest_rate as numeric)                as interest_rate,
        cast(tenure_days as numeric)                  as tenure_days,
        cast(daily_repayment_amount as numeric)       as daily_repayment_amount,
        cast(total_repayable as numeric)              as total_repayable,

        currency,
        disbursement_channel,
        loan_officer_id,

        lower(status)                                as status,

        safe.parse_date('%Y-%m-%d', due_date)        as due_date,

        -- "None" means loan hasn't completed yet — correct for active/defaulted
        case
            when completion_date = 'None' then null
            when completion_date = 'nan' then null
            else safe.parse_date('%Y-%m-%d', completion_date)
        end                                          as completion_date,

        safe.parse_timestamp('%Y-%m-%d %H:%M:%S', created_at) as created_at

    from source
),

cleaned as (
    select * from renamed
    where loan_id != 'nan'
    and loan_id is not null
)

select * from cleaned