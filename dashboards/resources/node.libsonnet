// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

local defaultQueries = import './queries/node.libsonnet';
local defaultVariables = import './variables/node.libsonnet';
local g = import 'github.com/grafana/grafonnet/gen/grafonnet-latest/main.libsonnet';

local fieldOverride = g.panel.timeSeries.fieldOverride;
local prometheus = g.query.prometheus;
local table = g.panel.table;
local timeSeries = g.panel.timeSeries;

{
  local tsPanel =
    timeSeries {
      new(title):
        timeSeries.new(title)
        + timeSeries.options.legend.withShowLegend()
        + timeSeries.options.legend.withAsTable()
        + timeSeries.options.legend.withDisplayMode('table')
        + timeSeries.options.legend.withPlacement('right')
        + timeSeries.options.legend.withCalcs(['lastNotNull'])
        + timeSeries.options.tooltip.withMode('single')
        + timeSeries.fieldConfig.defaults.custom.withShowPoints('never')
        + timeSeries.fieldConfig.defaults.custom.withFillOpacity(10)
        + timeSeries.fieldConfig.defaults.custom.withSpanNulls(true)
        + timeSeries.queryOptions.withInterval('$interval'),
    },

  grafanaDashboards+:: {
    'k8s-resources-node.json':
      // Allow overriding queries via $._queries.node, otherwise use default
      local queries = if std.objectHas($, '_queries') && std.objectHas($._queries, 'node')
      then $._queries.node
      else defaultQueries;

      // Allow overriding variables via $._variables.node, otherwise use default
      local variables = if std.objectHas($, '_variables') && std.objectHas($._variables, 'node')
      then $._variables.node($._config)
      else defaultVariables.node($._config);

      local links = {
        pod: {
          title: 'Drill down to pods',
          url: '%(prefix)s/d/%(uid)s?${datasource:queryparam}&var-cluster=${cluster:percentencode}&var-namespace=${namespace:percentencode}&var-pod=${__data.fields.Pod:percentencode}' % {
            uid: $._config.grafanaDashboardIDs['k8s-resources-pod.json'],
            prefix: $._config.grafanaK8s.linkPrefix,
          },
        },
      };

      local panels = [
        tsPanel.new('CPU Usage')
        + tsPanel.queryOptions.withTargets([
          prometheus.new(
            '${datasource}',
            queries.cpuCapacity($._config),
          )
          + prometheus.withLegendFormat('max capacity'),

          prometheus.new(
            '${datasource}',
            queries.cpuAllocatable($._config),
          )
          + prometheus.withLegendFormat('max allocatable'),

          prometheus.new(
            '${datasource}',
            queries.cpuUsageByPod($._config),
          )
          + prometheus.withLegendFormat('{{pod}}'),
        ])
        + tsPanel.fieldConfig.defaults.custom.withStacking({ mode: 'normal' })
        + tsPanel.standardOptions.withOverrides([
          fieldOverride.byName.new('max capacity')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('red')
          )
          + fieldOverride.byName.withProperty('custom.stacking', { mode: 'none' })
          + fieldOverride.byName.withProperty('custom.hideFrom', { tooltip: true, viz: false, legend: false })
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] }),
          fieldOverride.byName.new('max allocatable')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('super-light-red')
          )
          + fieldOverride.byName.withProperty('custom.stacking', { mode: 'none' })
          + fieldOverride.byName.withProperty('custom.hideFrom', { tooltip: true, viz: false, legend: false })
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] })
          + fieldOverride.byName.withProperty('custom.fillOpacity', 0),
        ]),

        table.new('CPU Quota')
        + table.queryOptions.withTargets([
          prometheus.new('${datasource}', queries.cpuUsageByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.cpuRequestsByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.cpuUsageVsRequests($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.cpuLimitsByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.cpuUsageVsLimits($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
        ])
        + table.queryOptions.withTransformations([
          table.queryOptions.transformation.withId('joinByField')
          + table.queryOptions.transformation.withOptions({
            byField: 'pod',
            mode: 'outer',
          }),

          table.queryOptions.transformation.withId('organize')
          + table.queryOptions.transformation.withOptions({
            renameByName: {
              pod: 'Pod',
              'Value #A': 'CPU Usage',
              'Value #B': 'CPU Requests',
              'Value #C': 'CPU Requests %',
              'Value #D': 'CPU Limits',
              'Value #E': 'CPU Limits %',
            },
            excludeByName: {
              Time: true,
              'Time 1': true,
              'Time 2': true,
              'Time 3': true,
              'Time 4': true,
              'Time 5': true,
            },
          }),
        ])
        + table.standardOptions.withOverrides([
          {
            matcher: {
              id: 'byRegexp',
              options: '/%/',
            },
            properties: [
              {
                id: 'unit',
                value: 'percentunit',
              },
            ],
          },
          {
            matcher: {
              id: 'byName',
              options: 'Pod',
            },
            properties: [
              {
                id: 'links',
                value: [links.pod],
              },
            ],
          },
        ]),

        tsPanel.new('Memory Usage (w/cache)')
        + tsPanel.standardOptions.withUnit('bytes')
        + tsPanel.queryOptions.withTargets([
          prometheus.new(
            '${datasource}',
            queries.memoryCapacity($._config),
          )
          + prometheus.withLegendFormat('max capacity'),

          prometheus.new(
            '${datasource}',
            queries.memoryAllocatable($._config),
          )
          + prometheus.withLegendFormat('max allocatable'),

          prometheus.new(
            '${datasource}',
            queries.memoryUsageWSByPod($._config),
          )
          + prometheus.withLegendFormat('{{pod}}'),
        ])
        + tsPanel.fieldConfig.defaults.custom.withStacking({ mode: 'normal' })
        + tsPanel.standardOptions.withOverrides([
          fieldOverride.byName.new('max capacity')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('red')
          )
          + fieldOverride.byName.withProperty('custom.stacking', { mode: 'none' })
          + fieldOverride.byName.withProperty('custom.hideFrom', { tooltip: true, viz: false, legend: false })
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] }),
          fieldOverride.byName.new('max allocatable')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('super-light-red')
          )
          + fieldOverride.byName.withProperty('custom.stacking', { mode: 'none' })
          + fieldOverride.byName.withProperty('custom.hideFrom', { tooltip: true, viz: false, legend: false })
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] })
          + fieldOverride.byName.withProperty('custom.fillOpacity', 0),
        ]),

        tsPanel.new('Memory Usage (w/o cache)')
        + tsPanel.standardOptions.withUnit('bytes')
        + tsPanel.queryOptions.withTargets([
          prometheus.new(
            '${datasource}',
            queries.memoryCapacity($._config),
          )
          + prometheus.withLegendFormat('max capacity'),

          prometheus.new(
            '${datasource}',
            queries.memoryAllocatable($._config),
          )
          + prometheus.withLegendFormat('max allocatable'),

          prometheus.new(
            '${datasource}',
            queries.memoryUsageRSSByPod($._config),
          )
          + prometheus.withLegendFormat('{{pod}}'),
        ])
        + tsPanel.fieldConfig.defaults.custom.withStacking({ mode: 'normal' })
        + tsPanel.standardOptions.withOverrides([
          fieldOverride.byName.new('max capacity')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('red')
          )
          + fieldOverride.byName.withProperty('custom.stacking', { mode: 'none' })
          + fieldOverride.byName.withProperty('custom.hideFrom', { tooltip: true, viz: false, legend: false })
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] }),
          fieldOverride.byName.new('max allocatable')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('super-light-red')
          )
          + fieldOverride.byName.withProperty('custom.stacking', { mode: 'none' })
          + fieldOverride.byName.withProperty('custom.hideFrom', { tooltip: true, viz: false, legend: false })
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] })
          + fieldOverride.byName.withProperty('custom.fillOpacity', 0),
        ]),

        table.new('Memory Quota')
        + table.standardOptions.withUnit('bytes')
        + table.queryOptions.withTargets([
          prometheus.new('${datasource}', queries.memoryUsageWSByPodTable($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryRequestsByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryUsageVsRequests($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryLimitsByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryUsageVsLimits($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryUsageRSSByPodTable($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryUsageCacheByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
          prometheus.new('${datasource}', queries.memoryUsageSwapByPod($._config))
          + prometheus.withInstant(true)
          + prometheus.withFormat('table'),
        ])
        + table.queryOptions.withTransformations([
          table.queryOptions.transformation.withId('joinByField')
          + table.queryOptions.transformation.withOptions({
            byField: 'pod',
            mode: 'outer',
          }),

          table.queryOptions.transformation.withId('organize')
          + table.queryOptions.transformation.withOptions({
            renameByName: {
              pod: 'Pod',
              'Value #A': 'Memory Usage',
              'Value #B': 'Memory Requests',
              'Value #C': 'Memory Requests %',
              'Value #D': 'Memory Limits',
              'Value #E': 'Memory Limits %',
              'Value #F': 'Memory Usage (RSS)',
              'Value #G': 'Memory Usage (Cache)',
              'Value #H': 'Memory Usage (Swap)',
            },
            excludeByName: {
              Time: true,
              'Time 1': true,
              'Time 2': true,
              'Time 3': true,
              'Time 4': true,
              'Time 5': true,
              'Time 6': true,
              'Time 7': true,
              'Time 8': true,
            },
          }),
        ])
        + table.standardOptions.withOverrides([
          {
            matcher: {
              id: 'byRegexp',
              options: '/%/',
            },
            properties: [
              {
                id: 'unit',
                value: 'percentunit',
              },
            ],
          },
          {
            matcher: {
              id: 'byName',
              options: 'Pod',
            },
            properties: [
              {
                id: 'links',
                value: [links.pod],
              },
            ],
          },
        ]),

        tsPanel.new('Memory Compaction Re-pack Rate')
        + tsPanel.standardOptions.withUnit('ops')
        + tsPanel.queryOptions.withTargets([
          prometheus.new(
            '${datasource}',
            queries.memoryCompactionStallRate($._config),
          )
          + prometheus.withLegendFormat('compact stall'),

          prometheus.new(
            '${datasource}',
            queries.memoryCompactionSuccessRate($._config),
          )
          + prometheus.withLegendFormat('compact success'),

          prometheus.new(
            '${datasource}',
            queries.memoryCompactionFailRate($._config),
          )
          + prometheus.withLegendFormat('compact fail'),

          prometheus.new(
            '${datasource}',
            queries.memoryCompactionDaemonWakeRate($._config),
          )
          + prometheus.withLegendFormat('kcompactd wake'),
        ])
        + tsPanel.standardOptions.withOverrides([
          fieldOverride.byName.new('compact stall')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('red')
          )
          + fieldOverride.byName.withProperty('custom.lineStyle', { fill: 'dash', dash: [10, 10] })
          + fieldOverride.byName.withProperty('custom.fillOpacity', 0),
          fieldOverride.byName.new('kcompactd wake')
          + fieldOverride.byName.withPropertiesFromOptions(
            timeSeries.standardOptions.color.withMode('fixed')
            + timeSeries.standardOptions.color.withFixedColor('blue')
          )
          + fieldOverride.byName.withProperty('custom.fillOpacity', 0),
        ]),

        tsPanel.new('NUMA Allocation Miss Rate')
        + tsPanel.standardOptions.withUnit('ops')
        + tsPanel.panelOptions.withDescription('Page allocations per second that the kernel served from a NUMA node other than the preferred one (numa_miss). Requires node-exporter to export numa_miss via --collector.vmstat.fields, and a `node` label with the Kubernetes node name on node-exporter series.')
        + tsPanel.fieldConfig.defaults.custom.withSpanNulls(false)
        + tsPanel.queryOptions.withTargets([
          prometheus.new(
            '${datasource}',
            queries.numaMissRate($._config),
          )
          + prometheus.withLegendFormat('{{node}}'),
        ]),
      ];

      g.dashboard.new('%(dashboardNamePrefix)sCompute Resources / Node (Pods)' % $._config.grafanaK8s)
      + g.dashboard.withUid($._config.grafanaDashboardIDs['k8s-resources-node.json'])
      + g.dashboard.withTags($._config.grafanaK8s.dashboardTags)
      + g.dashboard.withEditable(false)
      + g.dashboard.time.withFrom('now-1h')
      + g.dashboard.time.withTo('now')
      + g.dashboard.withRefresh($._config.grafanaK8s.refresh)
      + g.dashboard.withVariables([variables.datasource, variables.cluster, variables.node])
      + g.dashboard.withPanels(g.util.grid.wrapPanels(panels, panelWidth=24, panelHeight=6)),
  },
}
