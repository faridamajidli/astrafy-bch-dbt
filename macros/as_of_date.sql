{#
    Returns a BigQuery DATE expression for the last day of the analysis window:
    the `as_of_date` var when set, CURRENT_DATE() otherwise.
#}
{% macro as_of_date() -%}
    {%- if var('as_of_date') -%}
        date('{{ var("as_of_date") }}')
    {%- else -%}
        current_date()
    {%- endif -%}
{%- endmacro %}
