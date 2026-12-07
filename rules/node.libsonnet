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

local utils = import '../lib/utils.libsonnet';

{
  _config+:: {
    kubeStateMetricsSelector: 'job="kube-state-metrics"',
    nodeExporterSelector: 'job="node-exporter"',
    podLabel: 'pod',
  },

  prometheusRules+:: {
    local grouping = utils.grouping(
      $._config,
      'recordingRules',
      'node recording rules',
      ['cpu', 'endpoint', 'instance', 'job', 'service'],
      ['mode']
    ),
    local config = $._config {
      groupingCluster: grouping.by([$._config.clusterLabel]),
      groupingClusterNode: grouping.by([$._config.clusterLabel, 'node']),
      groupingClusterNodeCpu: grouping.by([$._config.clusterLabel, 'node', 'cpu']),
      groupingClusterNamespacePod: grouping.by([$._config.clusterLabel, 'namespace', $._config.podLabel]),
      groupingClusterNodeNamespacePod: grouping.by([$._config.clusterLabel, 'node', 'namespace', $._config.podLabel]),
      matchingClusterNamespacePod: grouping.by([$._config.clusterLabel, 'namespace', $._config.podLabel], ['container', 'node']),
    },

    groups+: [
      {
        name: 'node.rules',
        rules: [
          {
            // This rule results in the tuples (node, namespace, instance) => 1.
            // It is used to calculate per-node metrics, given namespace & instance.
            // We use the topk() aggregator to ensure that each (namespace,
            // instance) tuple is only associated to one node and thus avoid
            // "many-to-many matching not allowed" errors when joining with
            // other timeseries on (namespace, instance). See node:node_num_cpu:sum
            // below for instance.
            record: 'node_namespace_pod:kube_pod_info:',
            expr: |||
              topk by(%(matchingClusterNamespacePod)s) (1,
                max by (%(groupingClusterNodeNamespacePod)s) (
                  label_replace(kube_pod_info{%(kubeStateMetricsSelector)s,node!=""}, "%(podLabel)s", "$1", "pod", "(.*)")
              ))
            ||| % config,
          },
          {
            // This rule gives the number of CPUs per node.
            record: 'node:node_num_cpu:sum',
            expr: if $._config.useInfoForNodes then |||
              count by (%(groupingClusterNode)s) (
                # Distinct CPUs: a replaced node-exporter pod's series can stay for the lookback beside its successor's.
                count by (%(groupingClusterNodeCpu)s) (
                  %(series)s
                )
              )
            ||| % (config { series: utils.nodeFromInfo($._config, 'node_cpu_seconds_total{mode="idle",%(nodeExporterSelector)s}' % $._config, 4) }) else |||
              count by (%(groupingClusterNode)s) (
                node_cpu_seconds_total{mode="idle",%(nodeExporterSelector)s}
                * on (%(matchingClusterNamespacePod)s) group_left(node)
                topk by(%(matchingClusterNamespacePod)s) (1, node_namespace_pod:kube_pod_info:)
              )
            ||| % config,
          },
          // Add separate rules for Available memory, so we can aggregate across clusters in dashboards.
          {
            record: ':node_memory_MemAvailable_bytes:sum',
            expr: |||
              sum(
                node_memory_MemAvailable_bytes{%(nodeExporterSelector)s} or
                (
                  node_memory_Buffers_bytes{%(nodeExporterSelector)s} +
                  node_memory_Cached_bytes{%(nodeExporterSelector)s} +
                  node_memory_MemFree_bytes{%(nodeExporterSelector)s} +
                  node_memory_Slab_bytes{%(nodeExporterSelector)s}
                )
              ) by (%(groupingCluster)s)
            ||| % config,
          },
          {
            // This rule gives cpu utilization per node.
            record: 'node:node_cpu_utilization:ratio_rate5m',
            expr: if $._config.useInfoForNodes then |||
              avg by (%(groupingClusterNode)s) (
                sum without (mode) (
                  %(series)s
                )
              )
            ||| % (config { series: utils.nodeFromInfo($._config, 'rate(node_cpu_seconds_total{mode!="idle",mode!="iowait",mode!="steal",%(nodeExporterSelector)s}[5m])' % $._config, 4) }) else |||
              avg by (%(groupingClusterNode)s) (
                sum without (mode) (
                  rate(node_cpu_seconds_total{mode!="idle",mode!="iowait",mode!="steal",%(nodeExporterSelector)s}[5m])
                )
              )
            ||| % config,
          },
          {
            // This rule gives cpu utilization per cluster
            record: 'cluster:node_cpu:ratio_rate5m',
            expr: |||
              avg by (%(groupingCluster)s) (
                node:node_cpu_utilization:ratio_rate5m
              )
            ||| % config,
          },
        ],
      },
    ],
  },
}
