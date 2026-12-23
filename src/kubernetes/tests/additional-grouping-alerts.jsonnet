// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

local mixin = import '../../../mixin.libsonnet';

local configured = mixin {
  _config+:: {
    // Resource overcommit alerts retain additional grouping only in multi-cluster mode.
    showMultiCluster: true,
    additionalGrouping+: {
      // label_team is both an additional grouping label and an enrichment payload label
      // supplied by group_left(label_team) from kube_pod_labels.
      recordingRules: ['tenant', 'label_team'],
      alertingRules: ['tenant', 'label_team'],
    },
    common_join_labels: ['label_team'],
  },
};

std.manifestYamlDoc(configured.prometheusAlerts)
