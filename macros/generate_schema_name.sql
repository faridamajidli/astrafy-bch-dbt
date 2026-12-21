{#
    By default dbt builds "<target dataset>_<custom schema>" (e.g. bch_staging_bch_marts).
    Our datasets are created by Terraform with fixed names, so use the custom
    schema as-is when one is configured, and the target dataset otherwise.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
