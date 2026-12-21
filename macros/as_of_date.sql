{#
    Returns a BigQuery DATE literal/expression for the last day of the window.

    var('as_of_date'):
      - "latest" (default): the day of the most recent block in the source.
        The public BCH dataset stopped being updated in May 2024, so a window
        ending "today" would be empty. Looked up at run time, cheaply:
          1. INFORMATION_SCHEMA.PARTITIONS (metadata only) -> newest partition
          2. MAX(block_timestamp) within that single partition (~MBs scanned)
        The result is injected as a constant, so the staging query still gets
        partition pruning.
      - "today": CURRENT_DATE()
      - "YYYY-MM-DD": that exact date (reproducible runs)
#}
{% macro as_of_date() -%}
    {%- set setting = var('as_of_date', 'latest') -%}

    {%- if setting == 'today' -%}
        current_date()

    {%- elif setting != 'latest' -%}
        date('{{ setting }}')

    {%- elif not execute -%}
        {#- parse phase: no warehouse access, any valid expression will do -#}
        current_date()

    {%- else -%}
        {%- set src = source('crypto_bitcoin_cash', 'transactions') -%}
        {%- set latest_partition_sql -%}
            select max(parse_date('%Y%m%d', partition_id))
            from `{{ src.database }}.{{ src.schema }}.INFORMATION_SCHEMA.PARTITIONS`
            where table_name = '{{ src.identifier }}'
              and partition_id not in ('__NULL__', '__UNPARTITIONED__')
        {%- endset -%}
        {%- set latest_partition = run_query(latest_partition_sql).columns[0].values()[0] -%}

        {%- set latest_day_sql -%}
            select date(max(block_timestamp))
            from {{ src }}
            where block_timestamp_month = date('{{ latest_partition }}')
        {%- endset -%}
        {%- set latest_day = run_query(latest_day_sql).columns[0].values()[0] -%}

        {{- log("as_of_date=latest resolved to " ~ latest_day ~ " (newest partition " ~ latest_partition ~ ")", info=True) -}}
        date('{{ latest_day }}')
    {%- endif -%}
{%- endmacro %}
