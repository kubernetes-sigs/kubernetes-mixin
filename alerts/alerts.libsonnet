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

(import 'apps_alerts.libsonnet') +
(import 'resource_alerts.libsonnet') +
(import 'storage_alerts.libsonnet') +
(import 'system_alerts.libsonnet') +
(import 'kube_apiserver.libsonnet') +
(import 'kubelet.libsonnet') +
(import 'kube_scheduler.libsonnet') +
(import 'kube_controller_manager.libsonnet') +
(import 'kube_proxy.libsonnet') +

// OTel alerts are added when _config.otel.enabled is true
(import 'otel/kubelet.libsonnet') +
{
  assert $._config.prometheus.enabled || $._config.otel.enabled : 'at least one of _config.prometheus.enabled and _config.otel.enabled must be true',
  prometheusAlerts::
    local prometheusGroups = super.prometheusAlerts.groups;
    {
      groups:
        (if $._config.prometheus.enabled then prometheusGroups else []) +
        (if $._config.otel.enabled then $.otel.prometheusAlerts.groups else []),
    },
} +

(import '../lib/add-runbook-links.libsonnet')
