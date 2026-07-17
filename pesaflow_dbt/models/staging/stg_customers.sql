-- =============================================================================
-- stg_customers.sql
-- Purpose: Clean and standardise customer profile data
-- Grain: One row per customer
-- Source: raw_pesaflow.customers
-- Key decisions:
--   - date_of_birth parsed from two formats (DD/MM/YYYY and YYYY-MM-DD)
--   - monthly_income cleaned of .0 suffix and cast to numeric
--   - "test" accounts FLAGGED not deleted — 12 of 15 have real loan history
--     attached, deleting would orphan those loan records
--   - phone_number kept as string to preserve leading zeros
-- =============================================================================

{{ config(materialized='view') }}

with source as (
    select * from {{ source('raw_pesaflow', 'customers') }}
),

renamed as (
    select
        customer_id,
        full_name,

        case
            when trim(lower(gender)) in ('f', 'female') then 'female'
            when trim(lower(gender)) in ('m', 'male') then 'male'
            else null
        end                                          as gender,

        -- parse date of birth — handles both DD/MM/YYYY and YYYY-MM-DD
        coalesce(
            safe.parse_date('%Y-%m-%d', date_of_birth),
            safe.parse_date('%d/%m/%Y', date_of_birth)
        )                                            as date_of_birth,

        country,
        city,
        phone_number,
        email,

        safe.parse_date('%Y-%m-%d', registration_date) as registration_date,

        device_type,

        case
            when kyc_status = 'nan' then null
            else lower(kyc_status)
        end                                          as kyc_status,

        case
            when employment_status = 'nan' then null
            else lower(employment_status)
        end                                          as employment_status,

        case
            when monthly_income = 'nan' then null
            else cast(monthly_income as numeric)
        end                                          as monthly_income,

        -- flag test accounts instead of deleting
        -- 12 of 15 flagged records have real loan history attached
        -- deleting would orphan those loans, repayments and credit scores
        case
            when full_name = 'Test User' then true
            when lower(email) like '%test%' then true
            else false
        end                                          as is_flagged_test_account

    from source
),

cleaned as (
    select * from renamed
    where full_name != 'nan'
    and full_name is not null
)

select * from cleaned