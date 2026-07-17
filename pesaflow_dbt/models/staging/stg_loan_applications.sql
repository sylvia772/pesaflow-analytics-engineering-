-- =============================================================================
-- stg_loan_applications.sql
-- Purpose: Clean loan application records
-- Grain: One row per loan application
-- Source: raw_pesaflow.loan_applications
-- Key decisions:
--   - "None" (Python null) converted to proper null — different from "nan"
--   - amount_requested has currency symbols (₦/GHS/KES) embedded inconsistently
--     verified currency-to-country mapping is 100% reliable, so we derive
--     a clean currency column FROM country rather than parsing the symbol
--   - regexp_replace strips any currency symbol/comma before casting to numeric
-- =============================================================================

{{ config(materialized='view') }}

with source as (
    select * from {{ source('raw_pesaflow', 'loan_applications') }}
),

renamed as (
    select
        application_id,
        customer_id,

        safe.parse_date('%Y-%m-%d', application_date) as application_date,

        product_type,

        -- derive currency from country — verified 100% reliable mapping
        case
            when country = 'Nigeria' then 'NGN'
            when country = 'Ghana' then 'GHS'
            when country = 'Kenya' then 'KES'
            else null
        end                                          as currency,

        -- strip any currency symbol, letters, commas, spaces before casting
        cast(
            regexp_replace(amount_requested, r'[^0-9.]', '')
            as numeric
        )                                            as amount_requested,

        loan_purpose,
        country,
        channel,

        lower(status)                                as status,

        case
            when rejection_reason = 'None' then null
            when rejection_reason = 'nan' then null
            else rejection_reason
        end                                          as rejection_reason,

        case
            when processing_time_hours = 'nan' then null
            else cast(processing_time_hours as numeric)
        end                                          as processing_time_hours,

        safe.parse_timestamp('%Y-%m-%d %H:%M:%S', created_at) as created_at

    from source
),

cleaned as (
    select * from renamed
    where application_id != 'nan'
    and application_id is not null
)

select * from cleaned