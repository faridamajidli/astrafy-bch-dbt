-- Fails if the balance is not consistent with its components.
select address
from {{ ref('mart_bch__address_balances') }}
where balance_sat != total_received_sat - total_sent_sat
