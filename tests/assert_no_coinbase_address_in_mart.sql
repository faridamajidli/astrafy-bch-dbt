-- Fails (returns rows) if any address of a coinbase transaction made it into the mart.
select mart.address
from {{ ref('mart_bch__address_balances') }} as mart
inner join (
    select distinct address
    from {{ ref('stg_bch__transactions') }} as tx
    cross join unnest(tx.outputs) as output
    cross join unnest(output.addresses) as address
    where tx.is_coinbase
) as coinbase
    on coinbase.address = mart.address
