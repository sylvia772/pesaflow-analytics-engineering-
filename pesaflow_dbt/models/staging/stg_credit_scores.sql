-- =============================================================================
-- stg_credit_scores.sql
-- Purpose: Clean credit score snapshot records
-- Grain: One row per credit score snapshot (multiple per customer over time)
-- Source: raw_pesaflow.credit_scores
-- Key decisions:
--   - score_value, previous_score numeric for trend analysis
--   - score_change kept as signed number — negative means score declined
-- =============================================================================

{{ config(materialized='view') }}

with source as (
    select * from {{ source('raw_pesaflow', 'credit_scores') }}
),

renamed as (
    select
        score_id,
        customer_id,

        cast(score_value as numeric)                 as score_value,

        safe.parse_date('%Y-%m-%d', score_date)      as score_date,

        score_provider,

        case
            when previous_score = 'nan' then null
            else cast(previous_score as numeric)
        end                                          as previous_score,

        case
            when score_change = 'nan' then null
            else cast(score_change as numeric)
        end                                          as score_change,

        safe.parse_timestamp('%Y-%m-%d %H:%M:%S', created_at) as created_at

    from source
),

cleaned as (
    select * from renamed
    where score_id != 'nan'
    and score_id is not null
)

select * from cleaned