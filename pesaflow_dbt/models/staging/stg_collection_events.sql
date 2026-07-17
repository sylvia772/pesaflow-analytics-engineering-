-- =============================================================================
-- stg_collection_events.sql
-- Purpose: Clean collection/recovery attempt records on defaulted loans
-- Grain: One row per collection event
-- Source: raw_pesaflow.collection_events
-- Key decisions:
--   - notes field kept as-is — free text, low analytical priority
--   - "None" in notes converted to proper null
--   - amount_recovered cast to numeric — 0.0 means no money recovered yet
-- =============================================================================

{{ config(materialized='view') }}

with source as (
    select * from {{ source('raw_pesaflow', 'collection_events') }}
),

renamed as (
    select
        event_id,
        loan_id,
        customer_id,

        safe.parse_date('%Y-%m-%d', event_date)      as event_date,

        event_type,
        outcome,

        cast(amount_recovered as numeric)            as amount_recovered,

        agent_id,

        case
            when notes = 'None' then null
            when notes = 'nan' then null
            else notes
        end                                          as notes,

        safe.parse_timestamp('%Y-%m-%d %H:%M:%S', created_at) as created_at

    from source
),

cleaned as (
    select * from renamed
    where event_id != 'nan'
    and event_id is not null
)

select * from cleaned