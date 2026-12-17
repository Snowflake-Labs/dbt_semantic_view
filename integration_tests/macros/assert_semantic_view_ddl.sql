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

{% macro assert_semantic_view_ddl(expected_verb) %}
  {% if execute %}
    {# Use the main statement's ID: syncing materializations can issue more queries before this hook. #}
    {% set result = load_result('main') %}
    {% if not result or not result.response.query_id %}
      {% do exceptions.raise_compiler_error('Missing semantic view build query ID for ' ~ this) %}
    {% endif %}

    {% set query_id = result.response.query_id %}
    {% set history_sql %}
      select query_text
      from table(information_schema.query_history_by_session(include_client_generated_statement => true))
      where query_id = '{{ query_id }}'
    {% endset %}
    {% set history = run_query(history_sql) %}
    {% set query_text = (history.rows[0][0] | trim | lower) if history.rows else '' %}
    {# dbt can prepend its query comment to the emitted statement. #}
    {% if query_text.startswith('/*') %}
      {% set query_text = query_text.split('*/', 1)[-1] | trim %}
    {% endif %}
    {% set expected_ddl = 'create or ' ~ expected_verb ~ ' semantic view' %}
    {% if not query_text.startswith(expected_ddl ~ ' ') %}
      {% do exceptions.raise_compiler_error(
          'Expected ' ~ (expected_ddl | upper) ~ ' for ' ~ this ~ ' (query ' ~ query_id ~ ')'
      ) %}
    {% endif %}
  {% endif %}
{% endmacro %}
