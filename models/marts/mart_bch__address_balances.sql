/*
    Data mart: balance per address over the staging window, excluding every
    address that took part in at least one coinbase transaction.

    "Coinbase" = the coinbase transaction (is_coinbase = true): the first
    transaction of each block, which mints the block reward to the miner.
    Coinbase inputs carry no address, so in practice these are the addresses
    receiving block rewards (miners / mining pools).

    Balance = sum(received) - sum(sent). Because staging only holds the last
    N months, this is the net flow over that window. Coins received before
    the window and spent inside it make the value negative. See README >
    "Assumptions".
*/

with flows as (

    select * from {{ ref('int_bch__address_flows') }}

),

coinbase_addresses as (

    select distinct address
    from flows
    where is_coinbase

),

balances as (

    select
        address,
        sum(if(direction = 'received', value_sat, 0)) as total_received_sat,
        -sum(if(direction = 'sent', value_sat, 0)) as total_sent_sat,
        sum(value_sat) as balance_sat,
        count(distinct transaction_hash) as transaction_count,
        min(block_timestamp) as first_transaction_at,
        max(block_timestamp) as last_transaction_at
    from flows
    group by address

)

select
    balances.address,
    balances.balance_sat,
    balances.balance_sat / 100000000 as balance_bch,
    balances.total_received_sat,
    balances.total_sent_sat,
    balances.transaction_count,
    balances.first_transaction_at,
    balances.last_transaction_at,
    current_timestamp() as computed_at
from balances
where not exists (
    select 1
    from coinbase_addresses
    where coinbase_addresses.address = balances.address
)
