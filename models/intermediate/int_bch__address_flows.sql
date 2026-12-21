/*
    One row per (transaction, address, direction) movement of value.

    Bitcoin Cash follows the UTXO model, so an address has no stored balance:
      - an OUTPUT paying an address  -> value flows IN  (+)
      - an INPUT spending from it     -> value flows OUT (-)

    `addresses` is an array. For standard outputs it has one element; for
    bare multisig outputs it lists every key, and the full value is attributed
    to each of them (same convention as the blockchain-etl example queries).
    Inputs/outputs without a decodable address (e.g. OP_RETURN, coinbase input)
    have an empty array and are dropped by the UNNEST.

    Ephemeral: compiled as a CTE into the mart, nothing is stored.
*/

with transactions as (

    select * from {{ ref('stg_bch__transactions') }}

),

received as (

    select
        tx.transaction_hash,
        tx.block_timestamp,
        tx.is_coinbase,
        address,
        'received' as direction,
        output.value as value_sat
    from transactions as tx
    cross join unnest(tx.outputs) as output
    cross join unnest(output.addresses) as address

),

sent as (

    select
        tx.transaction_hash,
        tx.block_timestamp,
        tx.is_coinbase,
        address,
        'sent' as direction,
        -input.value as value_sat
    from transactions as tx
    cross join unnest(tx.inputs) as input
    cross join unnest(input.addresses) as address

)

select * from received
union all
select * from sent
