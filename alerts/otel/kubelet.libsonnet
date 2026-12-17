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

local podStatus = import '../../lib/otel/pod_status.libsonnet';
local utils = import '../../lib/utils.libsonnet';
local tsqtsq = import 'github.com/grafana/tsqtsq/jsonnet/promql.libsonnet';

local promql = tsqtsq.promql;

{
  otel+:: {
    prometheusAlerts+:: {
      local grouping = utils.grouping(
        $._config,
        'alertingRules',
        'otel kubelet alerting rules',
        ['k8s_cluster_name', 'k8s_node_name', 'k8s_namespace_name', 'k8s_pod_name']
      ),

      groups+: [
        {
          name: 'k8s.node_component.kubelet',
          rules: [
            {
              alert: 'K8sNodeNotReady',
              expr: promql.lte({
                left: promql.max({ by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']), expr: 'k8s_node_condition_ready' }),
                right: '0',
              }),
              'for': '15m',
              labels: {
                severity: 'warning',
              },
              annotations: {
                description: '{{ $labels.k8s_node_name }} has been unready for more than 15 minutes.',
                summary: 'Node is not ready.',
              },
            },
            {
              alert: 'K8sNodeMemoryPressure',
              expr: promql.eq({
                left: promql.max({ by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']), expr: 'k8s_node_condition_memory_pressure' }),
                right: '1',
              }),
              'for': '10m',
              labels: {
                severity: 'info',
              },
              annotations: {
                description: '{{ $labels.k8s_node_name }} has an active MemoryPressure Condition. Available memory has fallen below the eviction threshold and the kubelet may start evicting pods.',
                summary: 'Node has an active MemoryPressure Condition.',
              },
            },
            {
              alert: 'K8sNodeDiskPressure',
              expr: promql.eq({
                left: promql.max({ by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']), expr: 'k8s_node_condition_disk_pressure' }),
                right: '1',
              }),
              'for': '10m',
              labels: {
                severity: 'info',
              },
              annotations: {
                description: '{{ $labels.k8s_node_name }} has an active DiskPressure Condition. Available disk space or inodes have fallen below the eviction threshold; the kubelet will garbage collect images and may start evicting pods.',
                summary: 'Node has an active DiskPressure Condition.',
              },
            },
            {
              alert: 'K8sNodePIDPressure',
              expr: promql.eq({
                left: promql.max({ by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']), expr: 'k8s_node_condition_pid_pressure' }),
                right: '1',
              }),
              'for': '10m',
              labels: {
                severity: 'info',
              },
              annotations: {
                description: '{{ $labels.k8s_node_name }} has an active PIDPressure Condition. The number of processes on the node is approaching the limit and the kubelet may start evicting pods.',
                summary: 'Node has an active PIDPressure Condition.',
              },
            },
            {
              alert: 'K8sNodeEviction',
              expr: promql.gt({
                left: promql.count({
                  by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']),
                  expr: promql.unless({
                    left: promql.max({
                      by: grouping.arrayBy(['k8s_cluster_name', 'k8s_namespace_name', 'k8s_pod_name', 'k8s_node_name']),
                      expr: promql.eq({ left: 'k8s_pod_status_reason', right: podStatus.reason.evicted }),
                    }),
                    right: promql.max({
                      by: grouping.arrayBy(['k8s_cluster_name', 'k8s_namespace_name', 'k8s_pod_name']),
                      expr: promql.eq({ left: 'k8s_pod_status_reason' + ' ' + promql.offset({ units: { m: 15 } }), right: podStatus.reason.evicted }),
                    }),
                    on: grouping.arrayBy(['k8s_cluster_name', 'k8s_namespace_name', 'k8s_pod_name']),
                  }),
                }),
                right: '%g' % [$._config.KubeNodeEvictionRateThreshold * 900],
              }),
              labels: {
                severity: 'info',
              },
              annotations: {
                description: 'Node {{ $labels.k8s_node_name }} has evicted {{ $value }} pod(s) in the last 15 minutes.',
                summary: 'Node is evicting pods.',
              },
            },
            {
              alert: 'K8sNodeTooManyPods',
              expr: promql.gt({
                left: promql.div({
                  left: promql.count({
                    by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']),
                    expr: promql.max({
                      by: grouping.arrayBy(['k8s_cluster_name', 'k8s_namespace_name', 'k8s_pod_name', 'k8s_node_name']),
                      expr: promql.lte({ left: 'k8s_pod_phase', right: podStatus.phase.running }),
                    }),
                  }),
                  right: promql.gt({
                    left: promql.max({ by: grouping.arrayBy(['k8s_cluster_name', 'k8s_node_name']), expr: 'k8s_node_allocatable_pods' }),
                    right: '1',
                  }),
                }),
                right: '0.95',
              }),
              'for': '15m',
              labels: {
                severity: 'info',
              },
              annotations: {
                description: 'Node {{ $labels.k8s_node_name }} is running {{ $value | humanizePercentage }} of its pod limit.',
                summary: 'Node is close to its pod limit.',
              },
            },
          ],
        },
      ],
    },
  },
}
