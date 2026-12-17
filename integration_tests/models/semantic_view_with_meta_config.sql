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

{#
  Verifies that package-specific options (create_or_alter, max_staleness,
  sv_materializations) are read from config.meta. max_staleness is omitted from
  the SQL body so the build also confirms max_staleness is read from meta and
  injected.
#}
{%- set sv_mats_yaml -%}
materializations:
  - name: test_meta_mat_by_value
    warehouse: {{ target.warehouse }}
    dimensions:
      - table: t1
        name: count
    metrics:
      - table: t1
        name: total_rows
{%- endset -%}

{{
    config(
        materialized='semantic_view',
        meta={
            'create_or_alter': true,
            'max_staleness': '1 hour',
            'sv_materializations': sv_mats_yaml,
        },
        post_hook="{{ assert_semantic_view_ddl('alter') }}"
    )
}}

TABLES(t1 AS {{ ref('base_table') }})
DIMENSIONS(t1.count AS t1.value)
METRICS(t1.total_rows AS SUM(t1.value))
COMMENT='semantic view configured through meta for integration test'
