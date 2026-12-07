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
    kubeletSelector: 'job="kubelet"',
  },

  prometheusRules+:: {
    local grouping = utils.grouping(
      $._config,
      'recordingRules',
      'kubelet recording rules',
      ['le', 'quantile']
    ),
    local config = $._config {
      groupingClusterInstance: grouping.by([$._config.clusterLabel, 'instance']),
      groupingClusterInstanceLe: grouping.by([$._config.clusterLabel, 'instance', 'le']),
      groupingClusterInstanceLeNode: grouping.by([$._config.clusterLabel, 'instance', 'le', 'node']),
      groupingClusterInstanceNode: grouping.by([$._config.clusterLabel, 'instance', 'node']),
      matchingClusterInstance: grouping.by([$._config.clusterLabel, 'instance'], ['node', 'operation_type']),
    },

    groups+: [
      {
        name: 'kubelet.rules',
        rules: [
          {
            record: 'node_quantile:kubelet_pleg_relist_duration_seconds:histogram_quantile',
            expr: (if $._config.useInfoForNodes && $._config.nativeHistograms then |||
                     histogram_quantile(
                       %(quantile)s,
                       sum by (%(groupingClusterInstanceNode)s) (
                         %(series)s
                       )
                     )
                   ||| else if $._config.useInfoForNodes then |||
                     histogram_quantile(
                       %(quantile)s,
                       sum by (%(groupingClusterInstanceLeNode)s) (
                         %(series)s
                       )
                     )
                   ||| else if $._config.nativeHistograms then |||
                     histogram_quantile(
                       %(quantile)s,
                       sum(rate(kubelet_pleg_relist_duration_seconds{%(kubeletSelector)s}[5m])) by (%(groupingClusterInstance)s)
                       * on(%(matchingClusterInstance)s) group_left (node)
                       max by (%(groupingClusterInstanceNode)s) (kubelet_node_name{%(kubeletSelector)s})
                     )
                   ||| else |||
                     histogram_quantile(
                       %(quantile)s,
                       sum(rate(kubelet_pleg_relist_duration_seconds_bucket{%(kubeletSelector)s}[5m])) by (%(groupingClusterInstanceLe)s)
                       * on(%(matchingClusterInstance)s) group_left (node)
                       max by (%(groupingClusterInstanceNode)s) (kubelet_node_name{%(kubeletSelector)s})
                     )
                   |||) % ({
                             quantile: quantile,
                             // Only the info() branches use it.
                             series: utils.nodeFromInfo($._config, 'rate(kubelet_pleg_relist_duration_seconds%s{%s}[5m])' % [if $._config.nativeHistograms then '' else '_bucket', $._config.kubeletSelector], 4),
                           } + config),
            labels: {
              quantile: quantile,
            },
          }
          for quantile in ['0.99', '0.9', '0.5']
        ],
      },
    ],
  },
}
