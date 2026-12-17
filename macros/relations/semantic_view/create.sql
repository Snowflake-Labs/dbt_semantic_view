-- Copyright 2025 Snowflake Inc. 
-- SPDX-License-Identifier: Apache-2.0
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
-- http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

{% macro snowflake__get_create_semantic_view_sql(relation, sql) -%}
{#-
--  Produce DDL that creates a semantic view
--
--  Args:
--  - relation: Union[SnowflakeRelation, str]
--      - SnowflakeRelation - required for relation.render()
--      - str - is already the rendered relation name
--  - sql: str - the code defining the model
--  Returns:
--      A valid DDL statement which will result in a new semantic view.
-#}

  create or replace semantic view {{ relation }}
  {{ sql }}

{%- endmacro %}


{% macro snowflake__get_create_or_alter_semantic_view_sql(relation, sql) -%}
{#-
--  Produce DDL that creates or alters a semantic view (non-destructive).
--  Unlike CREATE OR REPLACE, CREATE OR ALTER preserves existing materializations
--  and grants when only the SV body changes.
--
--  Args:
--  - relation: Union[SnowflakeRelation, str]
--  - sql: str - the code defining the model
--  Returns:
--      A valid DDL statement using CREATE OR ALTER semantics.
-#}

  create or alter semantic view {{ relation }}
  {{ sql }}

{%- endmacro %}


{% macro append_copy_grants_if_missing(sql) -%}
  {%- set s = (sql | trim) -%}
  {%- set had_semicolon = (s[-1:] == ';') -%}
  {%- if had_semicolon -%}
    {%- set s = (s[:-1] | trim) -%}
  {%- endif -%}

  {# detect existing COPY GRANTS at the end, case/whitespace-insensitive #}
  {%- set tokens = s.split() -%}
  {%- set ends_with_copy = (tokens | length >= 2) 
      and ((tokens[-2] | lower) == 'copy')
      and ((tokens[-1] | lower) == 'grants') -%}

  {%- if ends_with_copy -%}
    {%- set out = s -%}
  {%- else -%}
    {%- set out = s ~ '\nCOPY GRANTS' -%}
  {%- endif -%}

  {{- out -}}
{%- endmacro %}


{% macro get_semantic_view_config(key, default=none) -%}
{#-
--  Read a package-specific config key, preferring `meta`.
--
--  Newer dbt Core versions deprecate custom top-level config keys
--  (CustomKeyInConfigDeprecation) and dbt Fusion rejects them
--  (UnusedConfigKey dbt1060), so package options should be set under `meta`.
--  Top-level keys are still read as a fallback for backwards compatibility.
--
--  Args:
--  - key: str - the config key
--  - default: the value returned when the key is set in neither place
-#}
  {%- set meta = config.get('meta') or {} -%}
  {%- if key in meta -%}
    {{- return(meta[key]) -}}
  {%- endif -%}
  {{- return(config.get(key, default=default)) -}}
{%- endmacro %}


{% macro snowflake__create_or_replace_semantic_view() %}
  {%- set identifier = model['alias'] -%}

  {%- set copy_grants         = config.get('copy_grants', default=false) -%}
  {%- set create_or_alter     = dbt_semantic_view.get_semantic_view_config('create_or_alter',     default=false) -%}
  {%- set sv_materializations = dbt_semantic_view.get_semantic_view_config('sv_materializations', default=none)  -%}
  {%- set max_staleness       = dbt_semantic_view.get_semantic_view_config('max_staleness',       default=none)  -%}

  {# sv_materializations requires MAX_STALENESS #}
  {%- if sv_materializations is not none -%}
    {%- if max_staleness is none and 'max_staleness' not in (sql | lower) -%}
      {{ exceptions.raise_compiler_error(
          "sv_materializations requires MAX_STALENESS. Set max_staleness in config(meta=...) "
          ~ "or include MAX_STALENESS in the model SQL body."
      ) }}
    {%- endif -%}
  {%- endif -%}

  {# Inject max_staleness from config into the SQL body #}
  {%- if max_staleness is not none -%}
    {%- if 'max_staleness' in (sql | lower) -%}
      {{ exceptions.raise_compiler_error(
          "max_staleness is defined in both config(meta=...) / config() and the model SQL body. Remove one."
      ) }}
    {%- endif -%}
    {%- set sql = sql ~ "\nMAX_STALENESS = '" ~ max_staleness ~ "'" -%}
  {%- endif -%}

  {%- set target_relation = api.Relation.create(
      identifier=identifier, schema=schema, database=database,
      type='view') -%}

  {%- if copy_grants and not create_or_alter -%}
    {%- set sql = dbt_semantic_view.append_copy_grants_if_missing(sql) -%}
  {%- endif -%}

  {{ run_hooks(pre_hooks) }}

  -- build model
  {% call statement('main') -%}
    {%- if create_or_alter -%}
      {{ dbt_semantic_view.snowflake__get_create_or_alter_semantic_view_sql(target_relation, sql) }}
    {%- else -%}
      {{ dbt_semantic_view.snowflake__get_create_semantic_view_sql(target_relation, sql) }}
    {%- endif -%}
  {%- endcall %}

  {%- if sv_materializations is not none -%}
    {%- set sv_fqn = target_relation.render() | replace("'", "''") -%}
    {{ dbt_semantic_view.snowflake__sync_sv_materializations(sv_fqn, sv_materializations) }}
  {%- endif -%}

  {{ run_hooks(post_hooks) }}

  {{ return({'relations': [target_relation]}) }}

{% endmacro %}