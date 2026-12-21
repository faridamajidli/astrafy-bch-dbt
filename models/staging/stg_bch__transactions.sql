{{
    config(
        partition_by={
            "field": "block_timestamp_month",
            "data_type": "date",
            "granularity": "month"
        }
    )
}}

/*
    Staging: Bitcoin Cash transactions from the last `lookback_months` months.

    Cost control: the raw table is partitioned by `block_timestamp_month`.
    Filtering on that column with a constant expression lets BigQuery prune
    partitions, so only ~4 monthly partitions are scanned instead of the
    whole history. The second filter on `block_timestamp` then trims the
    oldest partition to the exact window.

    Window end (`as_of_date`) defaults to the newest block in the source,
    because the public dataset stopped updating in May 2024. See
    macros/as_of_date.sql.
*/

{%- set window_end = as_of_date() %}

with source as (

    select *
    from {{ source('crypto_bitcoin_cash', 'transactions') }}
    where
        -- partition pruning (whole months)
        block_timestamp_month >= date_trunc(
            date_sub({{ window_end }}, interval {{ var('lookback_months') }} month), month
        )
        and block_timestamp_month <= date_trunc({{ window_end }}, month)
        -- exact window: [as_of_date - N months, as_of_date]
        and block_timestamp >= timestamp(date_sub({{ window_end }}, interval {{ var('lookback_months') }} month))
        and block_timestamp < timestamp(date_add({{ window_end }}, interval 1 day))

)

select
    `hash` as transaction_hash,  -- HASH is a reserved keyword in BigQuery
    block_hash,
    block_number,
    block_timestamp,
    block_timestamp_month,
    size,
    virtual_size,
    version,
    lock_time,
    is_coinbase,
    input_count,
    output_count,
    input_value,   -- satoshis
    output_value,  -- satoshis
    fee,           -- satoshis
    inputs,        -- ARRAY<STRUCT<..., addresses ARRAY<STRING>, value NUMERIC>>
    outputs        -- ARRAY<STRUCT<..., addresses ARRAY<STRING>, value NUMERIC>>
from source
