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

// Generation-level regression tests for configurations the mixin has to keep supporting.
// Evaluated by `make config-test`, where a failed assertion fails the build.

local allRulesMixin = import '../lib/rules-all.libsonnet';
local utils = import '../lib/utils.libsonnet';
local mixin = import '../mixin.libsonnet';

local withApiserverWindows(windows) = mixin {
  _config+:: {
    SLOs+: {
      apiserver+: {
        windows: windows,
      },
    },
  },
};

local groupRules(groups, name) =
  local matching = [group.rules for group in groups if group.name == name];
  if std.length(matching) == 0 then error 'no group named %s' % name else matching[0];

local recordNames(rules) = std.set([rule.record for rule in rules]);

local averagedRecords(rules) = std.set([
  rule.record
  for rule in rules
  if std.length(std.findSubstr('avg_over_time', rule.expr)) > 0
]);

local findRules(groups, record) =
  [rule for group in groups for rule in group.rules if rule.record == record];

local findRule(groups, record) =
  local matching = findRules(groups, record);
  if std.length(matching) == 0 then error 'no rule recording %s' % record else matching[0];

local findAlerts(groups, alert) =
  [rule for group in groups for rule in group.rules if std.objectHas(rule, 'alert') && rule.alert == alert];

local findAlert(groups, alert) =
  local matching = findAlerts(groups, alert);
  if std.length(matching) == 0 then error 'no alert named %s' % alert else matching[0];

local extendedWorkloadGroupNames = std.set([
  'k8s.rules.workload',
  'k8s.rules.workload.pods_desired',
  'k8s.rules.workload.pods_phase.pending',
  'k8s.rules.workload.pods_phase.running',
  'k8s.rules.workload.pods_phase.succeeded',
  'k8s.rules.workload.pods_phase.failed',
  'k8s.rules.workload.pods_phase.unknown',
]);

local windowsGroupNames = std.set([
  'windows.node.rules',
  'windows.pod.rules',
]);

local namedGroups(groups, names) = [
  group
  for group in groups
  if std.member(names, group.name)
];

// An empty window list disables the apiserver SLOs. It has to keep emitting no burn rate
// rules and no alerts, rather than failing generation on the empty list.
local noWindows = withApiserverWindows([]);
assert groupRules(noWindows.prometheusRules.groups, 'kube-apiserver-burnrate.rules') == [];
assert groupRules(noWindows.prometheusAlerts.groups, 'kube-apiserver-slos') == [];

// Recording-backed non-API alerts still validate their grouping dependency when API SLO
// windows are disabled, and matching recording/alert grouping remains valid.
local noWindowsAdditionalGrouping = withApiserverWindows([]) {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['tenant'],
      alertingRules: ['tenant'],
    },
  },
};
assert findAlert(noWindowsAdditionalGrouping.prometheusAlerts.groups, 'KubeletPlegDurationHigh').expr ==
       findAlert(mixin.prometheusAlerts.groups, 'KubeletPlegDurationHigh').expr;

// Windows are ordered by duration, so every Prometheus duration literal has to parse:
// sub-second units, units coarser than a day, and compound values.
local exoticWindows = withApiserverWindows([
  { severity: 'critical', 'for': '2m', long: '1m30s', short: '500ms', factor: 14.4 },
  { severity: 'warning', 'for': '3h', long: '2w', short: '1d12h', factor: 1 },
]);
local exoticRules = groupRules(exoticWindows.prometheusRules.groups, 'kube-apiserver-burnrate.rules');

// The shortest window carries the intermediate series, and only windows longer than the
// longest short window are averaged from them.
assert std.member(recordNames(exoticRules), 'cluster_verb:apiserver_request_sli_bad_events:rate500ms');
assert std.member(recordNames(exoticRules), 'cluster_verb:apiserver_request_sli_events:rate500ms');
assert averagedRecords(exoticRules) == std.set(['apiserver_request:burnrate2w']);

// Opting into nativeHistograms replaces all classic _bucket histogram_quantile queries across
// recording rules, alerts, and dashboards with native histogram expressions.
local histogramQuantileExprs(exprs) = [
  expr
  for expr in exprs
  if std.length(std.findSubstr('histogram_quantile(', expr)) > 0
];

local ruleExprs(groups) = [
  rule.expr
  for group in groups
  for rule in group.rules
];

local dashboardTargetExprs(dashboard) =
  local panels =
    (if 'panels' in dashboard then dashboard.panels else []) +
    (if 'rows' in dashboard then [p for r in dashboard.rows for p in r.panels] else []);
  [
    target.expr
    for panel in panels
    if 'targets' in panel
    for target in panel.targets
    if 'expr' in target
  ];

local histogramDashboards = [
  'apiserver.json',
  'controller-manager.json',
  'kubelet.json',
  'proxy.json',
  'scheduler.json',
];

local isNativeHistogramQuantile(expr) =
  std.findSubstr('_bucket', expr) == [] &&
  std.findSubstr('le)', expr) == [] &&
  std.findSubstr('le,', expr) == [];

local classicRuleExprs = histogramQuantileExprs(ruleExprs(mixin.prometheusRules.groups));
local classicAlertExprs = histogramQuantileExprs(ruleExprs(mixin.prometheusAlerts.groups));
local classicDashboardAllExprs = [
  dashboardTargetExprs(mixin.grafanaDashboards[d])
  for d in histogramDashboards
];
local classicDashboardExprs = [
  histogramQuantileExprs(exprs)
  for exprs in classicDashboardAllExprs
];

assert std.length(classicRuleExprs) == 14;
assert std.all([std.length(std.findSubstr('_bucket', expr)) > 0 for expr in classicRuleExprs]);
assert std.length(classicAlertExprs) == 3;
assert std.all([std.length(std.findSubstr('_bucket', expr)) > 0 for expr in classicAlertExprs]);
assert [std.length(exprs) for exprs in classicDashboardExprs] == [1, 3, 8, 4, 6];
assert std.length([
  expr
  for exprs in classicDashboardAllExprs
  for expr in exprs
  if std.length(std.findSubstr('_count{', expr)) > 0
]) == 11;

local withNativeHistograms = mixin {
  _config+:: {
    nativeHistograms: true,
  },
};
local nativeRuleExprs = histogramQuantileExprs(ruleExprs(withNativeHistograms.prometheusRules.groups));
local nativeAlertExprs = histogramQuantileExprs(ruleExprs(withNativeHistograms.prometheusAlerts.groups));
local nativeDashboardAllExprs = [
  dashboardTargetExprs(withNativeHistograms.grafanaDashboards[d])
  for d in histogramDashboards
];
local nativeDashboardExprs = [
  histogramQuantileExprs(exprs)
  for exprs in nativeDashboardAllExprs
];

assert std.length(nativeRuleExprs) == 14;
assert std.all([isNativeHistogramQuantile(expr) for expr in nativeRuleExprs]);
assert std.length(nativeAlertExprs) == 3;
assert std.all([isNativeHistogramQuantile(expr) for expr in nativeAlertExprs]);
assert [std.length(exprs) for exprs in nativeDashboardExprs] == [1, 3, 8, 4, 6];
assert std.all([
  isNativeHistogramQuantile(expr)
  for exprs in nativeDashboardExprs
  for expr in exprs
]);
assert std.all([
  std.findSubstr('_bucket', expr) == [] && std.findSubstr('_count{', expr) == []
  for exprs in nativeDashboardAllExprs
  for expr in exprs
]);
assert std.length(
  std.findSubstr(
    'histogram_count(apiserver_client_certificate_expiration_seconds',
    std.manifestJsonEx(groupRules(withNativeHistograms.prometheusAlerts.groups, 'kubernetes-system-apiserver'), '  ')
  )
) > 0;
local nativeKubeletStartupExprs = [
  rule.expr
  for rule in groupRules(withNativeHistograms.prometheusAlerts.groups, 'kubernetes-system-kubelet')
  if rule.alert == 'KubeletPodStartUpLatencyHigh'
];
assert std.length(nativeKubeletStartupExprs) == 1;
assert std.length(std.findSubstr('topk by (cluster, instance)', nativeKubeletStartupExprs[0])) > 0;
assert std.length(std.findSubstr('histogram_count(rate(kubelet_pod_start_sli_duration_seconds', nativeKubeletStartupExprs[0])) > 0;

// Valid Prometheus label-name boundaries remain accepted on both configuration paths.
local validGroupingLabels = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['_', '_tenant9', 'A0'],
      alertingRules: ['_', '_tenant9', 'A0'],
    },
  },
};
assert std.length(validGroupingLabels.prometheusRules.groups) > 0;
assert std.length(validGroupingLabels.prometheusAlerts.groups) > 0;

// Overriding additionalGrouping without `+` leaves the lists it does not define empty, and the
// label-enrichment wrapper works with a configuration that has no additionalGrouping at all.
local replacedGrouping(additionalGrouping) = mixin {
  _config+:: {
    additionalGrouping: additionalGrouping,
  },
};
assert std.length(replacedGrouping({ recordingRules: ['tenant'] }).prometheusRules.groups) > 0;
assert std.length(replacedGrouping({ recordingRules: ['tenant'] }).prometheusAlerts.groups) > 0;
assert std.length(replacedGrouping({}).prometheusAlerts.groups) > 0;
assert utils.wrap_rule_for_labels(
  { alert: 'KubePodCrashLooping', expr: 'up' },
  { pods_join_labels: ['label_team'], namespaceLabel: 'namespace', clusterLabel: 'cluster' }
).expr == '(up) * on (pod,namespace,cluster) group_left(label_team) kube_pod_labels';

// Callers that do not pass additionalLabels, such as other mixins wrapping their own alerts, keep
// their matching labels even when additionalGrouping is configured.
local wrapperConfig = {
  pods_join_labels: ['label_team'],
  namespaceLabel: 'namespace',
  clusterLabel: 'cluster',
  additionalGrouping: { alertingRules: ['tenant'] },
};
assert utils.wrap_rule_for_labels({ alert: 'KubePodCrashLooping', expr: 'up' }, wrapperConfig).expr ==
       '(up) * on (pod,namespace,cluster) group_left(label_team) kube_pod_labels';
assert utils.wrap_rule_for_labels({ alert: 'KubePodCrashLooping', expr: 'up' }, wrapperConfig, ['tenant']).expr ==
       '(up) * on (pod, namespace, cluster, tenant) group_left(label_team) kube_pod_labels';

local additionalGrouping = (mixin + (import '../rules/windows.libsonnet')) {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['tenant', 'namespace', 'tenant'],
    },
  },
};

// Expressions without existing grouping or matching are unchanged by additional grouping.
local defaultWindowsMemory = findRule((mixin + (import '../rules/windows.libsonnet')).prometheusRules.groups, 'node:windows_node_memory_utilisation:ratio');
local groupedWindowsMemory = findRule(additionalGrouping.prometheusRules.groups, 'node:windows_node_memory_utilisation:ratio');
assert std.length(std.findSubstr('scalar(sum(', defaultWindowsMemory.expr)) == 1;
assert groupedWindowsMemory.expr == defaultWindowsMemory.expr;

// Labels supplied through group_left remain payload labels instead of becoming match keys.
// Render the applicable recording rules without kube-scheduler, whose `without(instance, pod)`
// aggregation intentionally rejects this conflict-focused configuration.
local conflictingGrouping = (
  (import '../config.libsonnet') +
  (import '../rules/kube_apiserver.libsonnet') +
  (import '../rules/apps.libsonnet') +
  (import '../rules/node.libsonnet') +
  (import '../rules/kubelet.libsonnet') +
  (import '../rules/windows.libsonnet')
) {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['node', 'owner_name', 'owner_kind', 'container', 'pod', 'namespace'],
    },
  },
};
local conflictingWindowsAvailable = findRule(conflictingGrouping.prometheusRules.groups, 'windows_pod_container_available');
assert std.length(std.findSubstr('on(container_id, cluster, node, owner_name, owner_kind)', conflictingWindowsAvailable.expr)) == 1;
assert std.length(std.findSubstr('group_left(container, pod, namespace)', conflictingWindowsAvailable.expr)) == 1;
local conflictingAvailability = findRule(conflictingGrouping.prometheusRules.groups, 'apiserver_request:availability30d');
assert std.length(std.findSubstr('sum by (cluster, node, owner_name, owner_kind, container, pod, namespace)', conflictingAvailability.expr)) > 0;
local conflictingKubelet = findRule(conflictingGrouping.prometheusRules.groups, 'node_quantile:kubelet_pleg_relist_duration_seconds:histogram_quantile');
assert std.length(std.findSubstr('on(cluster, instance, owner_name, owner_kind, container, pod, namespace) group_left (node)', conflictingKubelet.expr)) == 1;
local conflictingNodeCPU = findRule(conflictingGrouping.prometheusRules.groups, 'node:node_num_cpu:sum');
assert std.length(std.findSubstr('on (cluster, namespace, pod, owner_name, owner_kind) group_left(node)', conflictingNodeCPU.expr)) == 1;
assert std.length(std.findSubstr('topk by(cluster, namespace, pod, owner_name, owner_kind)', conflictingNodeCPU.expr)) == 1;
local conflictingPodPhase = findRule(conflictingGrouping.prometheusRules.groups, 'cluster:namespace:pod_memory:active:kube_pod_container_resource_requests');
assert std.length(std.findSubstr('on (namespace, pod, cluster, owner_name, owner_kind)', conflictingPodPhase.expr)) == 1;
local conflictingPodOwners = findRules(conflictingGrouping.prometheusRules.groups, 'namespace_workload_pod:kube_pod_owner:relabel');
assert std.length(conflictingPodOwners) == 8;
assert std.length(std.findSubstr('on (cluster, replicaset, namespace, node, container) group_left(owner_name) topk by(cluster, replicaset, namespace, node, container)', conflictingPodOwners[0].expr)) == 1;
assert std.length(std.findSubstr('on (cluster, namespace, job_name, node, container) group_left()', conflictingPodOwners[4].expr)) == 1;
assert std.length(std.findSubstr('group by (cluster, namespace, job_name, node, container)', conflictingPodOwners[4].expr)) == 1;
assert std.length(std.findSubstr('on (cluster, namespace, job_name, node, container) group_left(owner_kind, owner_name)', conflictingPodOwners[7].expr)) == 1;

// Aggregations using `without` are outside of additional grouping and remain unchanged.
assert groupRules(additionalGrouping.prometheusRules.groups, 'kube-scheduler.rules') ==
       groupRules(mixin.prometheusRules.groups, 'kube-scheduler.rules');

local alertGrouping = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['tenant'],
      alertingRules: ['tenant', 'cluster', 'tenant'],
    },
    common_join_labels: ['label_team'],
  },
};
local alertGroups = alertGrouping.prometheusAlerts.groups;

// Alert aggregations, matching, and final label-enrichment joins retain the configured
// dimension without duplicating labels already present in the query-specific list.
local groupedPodNotReady = findAlert(alertGroups, 'KubePodNotReady');
assert std.length(std.findSubstr('sum by (namespace, pod, job, cluster, tenant)', groupedPodNotReady.expr)) == 1;
assert std.length(std.findSubstr('on(namespace, pod, cluster, tenant)', groupedPodNotReady.expr)) == 3;
assert std.length(std.findSubstr('on (pod, namespace, cluster, tenant) group_left(label_team)', groupedPodNotReady.expr)) == 1;
assert std.length(std.findSubstr('tenant, tenant', groupedPodNotReady.expr)) == 0;

local groupedAPIBurn = findAlerts(alertGroups, 'KubeAPIErrorBudgetBurn')[0];
assert std.length(std.findSubstr('sum by(cluster, tenant)', groupedAPIBurn.expr)) == 2;
assert std.length(std.findSubstr('and on(cluster, tenant)', groupedAPIBurn.expr)) == 1;

// Native labels emitted by a recording pipeline remain valid alert-only grouping dimensions.
local nativeAPIVerbGrouping = ((import '../config.libsonnet') + (import '../alerts/kube_apiserver.libsonnet')) {
  _config+:: {
    kubeApiserverSelector: 'job="kube-apiserver"',
    additionalGrouping+: {
      alertingRules: ['verb'],
    },
  },
};
local groupedAPIVerb = findAlerts(nativeAPIVerbGrouping.prometheusAlerts.groups, 'KubeAPIErrorBudgetBurn')[0];
assert std.length(std.findSubstr('sum by(cluster, verb)', groupedAPIVerb.expr)) == 2;
assert std.length(std.findSubstr('and on(cluster, verb)', groupedAPIVerb.expr)) == 1;

local groupedCertificate = findAlerts(alertGroups, 'KubeClientCertificateExpiration')[0];
assert std.length(std.findSubstr('sum without (namespace, service, endpoint)', groupedCertificate.expr)) == 1;
assert std.length(std.findSubstr('on(job, cluster, instance, tenant)', groupedCertificate.expr)) == 1;

local groupedKubeletLatency = findAlert(alertGroups, 'KubeletPodStartUpLatencyHigh');
assert std.length(std.findSubstr('sum by (cluster, instance, le, tenant)', groupedKubeletLatency.expr)) == 1;
assert std.length(std.findSubstr('on(cluster, instance, tenant) group_left(node)', groupedKubeletLatency.expr)) == 1;

local groupedQuota = findAlert(alertGroups, 'KubeQuotaAlmostFull');
assert std.length(std.findSubstr('topk by (cluster, namespace, resource, resourcequota, tenant)', groupedQuota.expr)) == 2;
assert std.length(std.findSubstr('on (cluster, namespace, resource, resourcequota, tenant)', groupedQuota.expr)) == 1;
assert std.length(std.findSubstr('max without (instance, job, type)', groupedQuota.expr)) == 2;
// Single-cluster overcommit alerts intentionally aggregate globally. Additional dimensions are
// retained only by the multi-cluster expressions.
local singleClusterOvercommit = findAlert(alertGroups, 'KubeCPUOvercommit');
assert std.length(std.findSubstr('count(max by (node)', singleClusterOvercommit.expr)) == 1;
assert std.length(std.findSubstr('by (node, tenant)', singleClusterOvercommit.expr)) == 0;

local multiClusterAlertGrouping = mixin {
  _config+:: {
    showMultiCluster: true,
    additionalGrouping+: {
      recordingRules: ['tenant'],
      alertingRules: ['tenant'],
    },
  },
};
local groupedMultiClusterOvercommit = findAlert(multiClusterAlertGrouping.prometheusAlerts.groups, 'KubeCPUOvercommit');
assert std.length(std.findSubstr('sum by(cluster, tenant)', groupedMultiClusterOvercommit.expr)) == 3;
assert std.length(std.findSubstr('count by (cluster, tenant) (max by (cluster, node, tenant)', groupedMultiClusterOvercommit.expr)) == 1;

local nativeClusterAlertGrouping = mixin {
  _config+:: {
    showMultiCluster: true,
    additionalGrouping+: {
      alertingRules: ['cluster'],
    },
  },
};
local groupedNativeClusterOvercommit = findAlert(nativeClusterAlertGrouping.prometheusAlerts.groups, 'KubeCPUOvercommit');
assert std.length(std.findSubstr('sum by(cluster)', groupedNativeClusterOvercommit.expr)) == 3;

local groupedVolume = findAlerts(alertGroups, 'KubePersistentVolumeFillingUp')[0];
assert std.length(std.findSubstr('unless on(cluster, namespace, persistentvolumeclaim, tenant)', groupedVolume.expr)) == 2;
local groupedVersion = findAlert(alertGroups, 'KubeVersionMismatch');
assert std.length(std.findSubstr('count by (cluster, tenant) (count by (git_version, cluster, tenant)', groupedVersion.expr)) == 1;
local groupedClientErrors = findAlert(alertGroups, 'KubeClientErrors');
assert std.length(std.findSubstr('by (cluster, instance, job, namespace, tenant)', groupedClientErrors.expr)) == 2;

local joinedWithoutAlertGrouping = mixin {
  _config+:: {
    common_join_labels: ['label_team'],
  },
};
local ungroupedWrappedPod = findAlert(joinedWithoutAlertGrouping.prometheusAlerts.groups, 'KubePodCrashLooping');
assert std.length(std.findSubstr('on (pod,namespace,cluster) group_left(label_team)', ungroupedWrappedPod.expr)) == 1;

local groupedWrappedAlert = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['label_team', 'tenant'],
      alertingRules: ['label_team', 'tenant'],
    },
    common_join_labels: ['label_team'],
  },
};
local groupedWrappedPod = findAlert(groupedWrappedAlert.prometheusAlerts.groups, 'KubePodCrashLooping');
assert std.length(std.findSubstr('on (pod, namespace, cluster, tenant) group_left(label_team)', groupedWrappedPod.expr)) == 1;
assert std.length(std.findSubstr('on (', groupedWrappedPod.expr)) == 1;

// Query-specific labels that remain valid dimensions are retained without being copied into
// unsafe matching lists when they are payload labels.
local conflictingAlertGrouping = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['eviction_signal', 'operation_type', 'label_team', 'tenant'],
      alertingRules: ['eviction_signal', 'operation_type', 'label_team', 'tenant'],
    },
    common_join_labels: ['label_team'],
  },
};
local conflictingAlertGroups = conflictingAlertGrouping.prometheusAlerts.groups;
local conflictingPodAlert = findAlert(conflictingAlertGroups, 'KubePodNotReady');
// label_team is supplied by the enrichment join only, so it is left out of every list of the alert's
// own expression and appears only in group_left(label_team).
assert std.length(std.findSubstr('on(namespace, pod, cluster, eviction_signal, operation_type, tenant)', conflictingPodAlert.expr)) == 3;
assert std.length(std.findSubstr('sum by (namespace, pod, job, cluster, eviction_signal, operation_type, tenant)', conflictingPodAlert.expr)) == 1;
assert std.length(std.findSubstr('on (pod, namespace, cluster, eviction_signal, operation_type, tenant) group_left(label_team)', conflictingPodAlert.expr)) == 1;
assert std.length(std.findSubstr('label_team', conflictingPodAlert.expr)) == 1;
local conflictingHPA = findAlert(conflictingAlertGroups, 'KubeHpaMaxedOut');
assert std.length(std.findSubstr('on(namespace, horizontalpodautoscaler, cluster, eviction_signal, operation_type, tenant)', conflictingHPA.expr)) == 2;
assert std.length(std.findSubstr('label_team', conflictingHPA.expr)) == 1;
local conflictingStatefulSet = findAlert(conflictingAlertGroups, 'KubeStatefulSetUpdateNotRolledOut');
assert std.length(std.findSubstr('label_team', conflictingStatefulSet.expr)) == 1;
local conflictingJob = findAlert(conflictingAlertGroups, 'KubeJobNotCompleted');
assert std.length(std.findSubstr('label_team', conflictingJob.expr)) == 1;
local conflictingKubeletLatency = findAlert(conflictingAlertGroups, 'KubeletPodStartUpLatencyHigh');
assert std.length(std.findSubstr('on(cluster, instance, label_team, tenant) group_left(node)', conflictingKubeletLatency.expr)) == 1;
local conflictingVersion = findAlert(conflictingAlertGroups, 'KubeVersionMismatch');
assert std.length(std.findSubstr('count by (cluster, eviction_signal, operation_type, label_team, tenant)', conflictingVersion.expr)) == 1;
local conflictingClient = findAlert(conflictingAlertGroups, 'KubeClientErrors');
assert std.length(std.findSubstr('by (cluster, instance, job, namespace, eviction_signal, operation_type, label_team, tenant)', conflictingClient.expr)) == 2;
local conflictingVolume = findAlerts(conflictingAlertGroups, 'KubePersistentVolumeFillingUp')[0];
assert std.length(std.findSubstr('unless on(cluster, namespace, persistentvolumeclaim, eviction_signal, operation_type, label_team, tenant)', conflictingVolume.expr)) == 2;

// A label is left out of the alert's own expression only for the kinds whose join labels supply it.
// Here only the pod alerts are enriched with label_team, so the other kinds keep it as a grouping
// and matching label.
local podOnlyEnrichment = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['label_team'],
      alertingRules: ['label_team'],
    },
    pods_join_labels: ['label_team'],
  },
};
local podOnlyGroups = podOnlyEnrichment.prometheusAlerts.groups;
local podOnlyPod = findAlert(podOnlyGroups, 'KubePodNotReady');
assert std.length(std.findSubstr('label_team', podOnlyPod.expr)) == 1;
assert std.length(std.findSubstr('on (pod,namespace,cluster) group_left(label_team)', podOnlyPod.expr)) == 1;
local podOnlyStatefulSet = findAlert(podOnlyGroups, 'KubeStatefulSetUpdateNotRolledOut');
assert std.length(std.findSubstr('max by(namespace, statefulset, job, cluster, label_team)', podOnlyStatefulSet.expr)) == 1;
assert std.length(std.findSubstr('on(namespace, statefulset, job, cluster, label_team)', podOnlyStatefulSet.expr)) == 2;
assert std.length(std.findSubstr('group_left', podOnlyStatefulSet.expr)) == 0;
local podOnlyJob = findAlert(podOnlyGroups, 'KubeJobNotCompleted');
assert std.length(std.findSubstr('max by(namespace, job_name, cluster, label_team)', podOnlyJob.expr)) == 2;
assert std.length(std.findSubstr('group_left', podOnlyJob.expr)) == 0;
local podOnlyHPA = findAlert(podOnlyGroups, 'KubeHpaMaxedOut');
assert std.length(std.findSubstr('on(namespace, horizontalpodautoscaler, cluster, label_team)', podOnlyHPA.expr)) == 2;
assert std.length(std.findSubstr('group_left', podOnlyHPA.expr)) == 0;

// Without any enrichment the label is an ordinary grouping label of the alert's own expression.
local noEnrichment = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['label_team'],
      alertingRules: ['label_team'],
    },
  },
};
local noEnrichmentPod = findAlert(noEnrichment.prometheusAlerts.groups, 'KubePodNotReady');
assert std.length(std.findSubstr('sum by (namespace, pod, job, cluster, label_team)', noEnrichmentPod.expr)) == 1;
assert std.length(std.findSubstr('on(namespace, pod, cluster, label_team)', noEnrichmentPod.expr)) == 3;
assert std.length(std.findSubstr('group_left(label_team)', noEnrichmentPod.expr)) == 0;

// The enrichment labels of a kind come from its configured join labels, and are empty without them.
assert utils.enrichmentLabels({ pods_join_labels: ['label_team'] }, 'pod') == ['label_team'];
assert utils.enrichmentLabels({ pods_join_labels: ['label_team'] }, 'job') == [];
assert utils.enrichmentLabels({}, 'pod') == [];

// The native histogram variants of the grouping-aware expressions retain the additional labels in
// the same clauses as their classic counterparts, only without the `le` buckets.
local nativeGrouping = withNativeHistograms {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['tenant'],
      alertingRules: ['tenant'],
    },
  },
};
local nativeAPIServerQuantiles = findRules(nativeGrouping.prometheusRules.groups, 'cluster_quantile:apiserver_request_sli_duration_seconds:histogram_quantile');
assert std.length(nativeAPIServerQuantiles) == 2;
assert std.all([
  std.length(std.findSubstr('sum by (cluster, resource, tenant) (rate(apiserver_request_sli_duration_seconds{', rule.expr)) == 1
  for rule in nativeAPIServerQuantiles
]);
local nativePLEG = findRule(nativeGrouping.prometheusRules.groups, 'node_quantile:kubelet_pleg_relist_duration_seconds:histogram_quantile');
assert std.length(std.findSubstr('[5m])) by (cluster, instance, tenant)', nativePLEG.expr)) == 1;
assert std.length(std.findSubstr('on(cluster, instance, tenant) group_left (node)', nativePLEG.expr)) == 1;
assert std.length(std.findSubstr('max by (cluster, instance, node, tenant)', nativePLEG.expr)) == 1;
local nativeCertificates = findAlerts(nativeGrouping.prometheusAlerts.groups, 'KubeClientCertificateExpiration');
assert std.length(nativeCertificates) == 2;
assert std.all([
  std.length(std.findSubstr('on(job, cluster, instance, tenant) histogram_count(', rule.expr)) == 1
  for rule in nativeCertificates
]);
local nativeStartup = findAlert(nativeGrouping.prometheusAlerts.groups, 'KubeletPodStartUpLatencyHigh');
assert std.length(std.findSubstr('sum by (cluster, instance, tenant)', nativeStartup.expr)) == 1;
assert std.length(std.findSubstr('topk by (cluster, instance, tenant)', nativeStartup.expr)) == 1;
assert std.length(std.findSubstr('on(cluster, instance, tenant) group_left(node)', nativeStartup.expr)) == 1;
assert std.length(std.findSubstr('topk by (cluster, instance, node, tenant)', nativeStartup.expr)) == 1;

// Extended workload recording rules are opt-in, but all groups have to render in the
// maximal rules profile used by repository validation and tests.
local defaultExtendedWorkloadGroups = namedGroups(mixin.prometheusRules.groups, extendedWorkloadGroupNames);
local enabledExtendedWorkloadGroups = namedGroups(allRulesMixin.prometheusRules.groups, extendedWorkloadGroupNames);
assert defaultExtendedWorkloadGroups == [];
assert std.set([group.name for group in enabledExtendedWorkloadGroups]) == extendedWorkloadGroupNames;

// Windows recording rules are optional for consumers but are part of the maximal profile.
local defaultWindowsGroups = namedGroups(mixin.prometheusRules.groups, windowsGroupNames);
local enabledWindowsGroups = namedGroups(allRulesMixin.prometheusRules.groups, windowsGroupNames);
assert defaultWindowsGroups == [];
assert std.set([group.name for group in enabledWindowsGroups]) == windowsGroupNames;

// Extended workload recording rules retain additional grouping labels in the same by(), on() and
// topk by() clauses as the other application rules, and never copy them into group_left() payloads.
local extendedGrouping = allRulesMixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['tenant', 'namespace', 'tenant'],
    },
  },
};
local extendedRulesOf(mixin) = [
  rule
  for group in namedGroups(mixin.prometheusRules.groups, extendedWorkloadGroupNames)
  for rule in group.rules
];
local extendedWorkloadRule(mixin, record, workloadType) = [
  rule
  for rule in extendedRulesOf(mixin)
  if rule.record == record && std.get(std.get(rule, 'labels', {}), 'workload_type', '') == workloadType
][0];
local countIn(rule, text) = std.length(std.findSubstr(text, rule.expr));

assert std.length(extendedRulesOf(extendedGrouping)) == std.length(extendedRulesOf(allRulesMixin));
assert std.all([countIn(rule, 'tenant') > 0 for rule in extendedRulesOf(extendedGrouping)]);
assert std.all([countIn(rule, 'tenant, tenant') == 0 for rule in extendedRulesOf(extendedGrouping)]);
assert std.all([countIn(rule, 'namespace, namespace') == 0 for rule in extendedRulesOf(extendedGrouping)]);
// The payload of group_left() is supplied by the right-hand side, so the label is never added to it.
local groupLeftPayloads(expr) = [std.split(part, ')')[0] for part in std.split(expr, 'group_left')[1:]];
local extendedPayloads = [
  payload
  for rule in extendedRulesOf(extendedGrouping)
  for payload in groupLeftPayloads(rule.expr)
];
assert std.length(extendedPayloads) > 0;
assert std.all([std.length(std.findSubstr('tenant', payload)) == 0 for payload in extendedPayloads]);

local groupedDeployment = extendedWorkloadRule(extendedGrouping, 'namespace_workload:kube_pod_owner:derived', 'deployment');
assert countIn(groupedDeployment, 'max by (cluster, namespace, workload, workload_is_controller, tenant) (') == 1;
assert countIn(groupedDeployment, 'on (cluster, namespace, replicaset, owner_is_controller, tenant) group_left (owner_name)') == 1;
assert countIn(groupedDeployment, 'topk by (cluster, namespace, replicaset, owner_is_controller, tenant)') == 1;
assert countIn(groupedDeployment, 'max by (cluster, namespace, replicaset, owner_name, owner_is_controller, tenant)') == 1;

// A filtering join does not carry owner payload and so matches on the identity labels only.
local groupedBareJob = extendedWorkloadRule(extendedGrouping, 'namespace_workload:kube_pod_owner:derived', 'job');
assert countIn(groupedBareJob, 'on (cluster, namespace, job_name, tenant) group_left ()') == 1;
assert countIn(groupedBareJob, 'unless on (cluster, namespace, job_name, tenant)') == 1;

local groupedReady = extendedWorkloadRule(extendedGrouping, 'namespace_workload:kube_pods_ready:sum', 'statefulset');
assert countIn(groupedReady, 'sum by (cluster, namespace, workload, workload_is_controller, tenant)') == 1;
assert countIn(groupedReady, 'on (cluster, namespace, pod, tenant) group_left (workload, workload_is_controller)') == 1;
assert countIn(groupedReady, 'topk by (cluster, namespace, pod, tenant)') == 1;

local groupedPhase = [
  rule
  for rule in extendedRulesOf(extendedGrouping)
  if rule.record == 'namespace_workload:kube_pods_phase:sum' && !('workload_type' in rule.labels)
][0];
assert countIn(groupedPhase, 'sum by (cluster, namespace, workload, workload_is_controller, workload_type, phase, tenant)') == 1;
assert countIn(groupedPhase, 'max by (cluster, namespace, pod, phase, tenant)') == 1;
assert countIn(groupedPhase, 'on (cluster, namespace, pod, tenant) group_left (workload, workload_is_controller, workload_type)') == 1;

local groupedDesired = extendedWorkloadRule(extendedGrouping, 'namespace_workload:kube_pods_desired:sum', 'replicaset');
assert countIn(groupedDesired, 'topk by(cluster, namespace, workload, workload_type, tenant)') == 2;
assert countIn(groupedDesired, 'sum by (cluster, namespace, workload, workload_type, tenant)') == 1;
assert countIn(groupedDesired, 'topk by(cluster, namespace, replicaset, tenant)') == 1;
assert countIn(groupedDesired, 'and on (cluster, namespace, workload, workload_type, tenant)') == 1;

// Replicaset, job and workload spec metrics have no pod label, so a configured pod label is only
// added to the clauses over pod metrics. Render the application rules alone, because the
// kube-scheduler rules drop the pod label with a `without` aggregation.
local podGrouping = (
  (import '../config.libsonnet') +
  (import '../rules/apps.libsonnet')
) {
  _config+:: {
    includeExtendedWorkloadRecordingRules: true,
    additionalGrouping+: {
      recordingRules: ['pod'],
    },
  },
};
local podGroupedDesired = extendedWorkloadRule(podGrouping, 'namespace_workload:kube_pods_desired:sum', 'replicaset');
assert countIn(podGroupedDesired, 'pod') == 0;
local podGroupedDeployment = extendedWorkloadRule(podGrouping, 'namespace_workload:kube_pod_owner:derived', 'deployment');
assert countIn(podGroupedDeployment, 'on (cluster, namespace, replicaset, owner_is_controller) group_left (owner_name)') == 1;
assert countIn(podGroupedDeployment, 'max by (cluster, namespace, replicaset, owner_name, owner_is_controller) (') == 1;
assert countIn(podGroupedDeployment, 'max by (cluster, namespace, pod, replicaset, owner_is_controller) (') == 1;

// Configurations that only the default profile renders keep the labels the extended rules reject.
local ownerLabelGrouping = mixin {
  _config+:: {
    additionalGrouping+: {
      recordingRules: ['owner_kind', 'owner_name'],
    },
  },
};
assert std.length(ownerLabelGrouping.prometheusRules.groups) > 0;

// Render with showMultiCluster enabled so the gated multi-cluster dashboard is included in the
// drill-down link check.
local dashboardsWithMultiCluster = mixin {
  _config+:: {
    showMultiCluster: true,
  },
};
local dashboardPanels(dashboard) =
  (if 'panels' in dashboard then dashboard.panels else []) +
  (if 'rows' in dashboard then [panel for row in dashboard.rows for panel in row.panels] else []);
local dashboardLinkUrls(dashboard) = [
  link.url
  for panel in dashboardPanels(dashboard)
  if 'fieldConfig' in panel
  for override in std.get(panel.fieldConfig, 'overrides', [])
  for prop in std.get(override, 'properties', [])
  if std.get(prop, 'id', '') == 'links'
  for link in prop.value
];
local dashboardLinkUrlList = [
  url
  for name in std.objectFields(dashboardsWithMultiCluster.grafanaDashboards)
  for url in dashboardLinkUrls(dashboardsWithMultiCluster.grafanaDashboards[name])
];
local multiClusterLinkUrls = dashboardLinkUrls(dashboardsWithMultiCluster.grafanaDashboards['k8s-resources-multicluster.json']);
local interpolationExpressions(url) =
  [std.split(part, '}')[0] for part in std.split(url, '${')[1:]];
// Drill-down links interpolate row and dashboard values into URL query parameters. Grafana's
// default uriencode format leaves reserved characters unescaped, so require an explicit
// percentencode format on every value; the datasource variable already uses queryparam.
local allowedFormats = ['percentencode', 'queryparam'];
local hasExplicitFormat(expr) =
  std.length([format for format in allowedFormats if std.endsWith(expr, ':' + format)]) > 0;
local bareVariableTokens(url) =
  [token for token in std.split(url, '$')[1:] if !std.startsWith(token, '{')];
assert std.length(dashboardLinkUrlList) > 0 : 'expected dashboard drill-down links';
assert std.length(multiClusterLinkUrls) > 0 : 'expected multi-cluster drill-down links';
assert std.all([std.length(bareVariableTokens(url)) == 0 for url in dashboardLinkUrlList]) :
       'drill-down links must use ${var:format} interpolation';
assert std.all([
  hasExplicitFormat(expr)
  for url in dashboardLinkUrlList
  for expr in interpolationExpressions(url)
]) :
       'drill-down link values must use an explicit encoding format';

// A negative PSI threshold leaves that pressure alert out and keeps the other one.
local alertNames(groups) = std.set([rule.alert for rule in groupRules(groups, 'kubernetes-resources')]);
local withPressurePercents(memory, io) = mixin {
  _config+:: {
    containerMemoryPressurePercent: memory,
    containerIOPressurePercent: io,
  },
};
local defaultAlerts = alertNames(mixin.prometheusAlerts.groups);
local noMemoryAlerts = alertNames(withPressurePercents(-1, 10).prometheusAlerts.groups);
local noPressureAlerts = alertNames(withPressurePercents(-1, -1).prometheusAlerts.groups);
assert std.member(defaultAlerts, 'KubeContainerMemoryPressure');
assert std.member(defaultAlerts, 'KubeContainerIOPressure');
assert !std.member(noMemoryAlerts, 'KubeContainerMemoryPressure');
assert std.member(noMemoryAlerts, 'KubeContainerIOPressure');
assert std.setDiff(defaultAlerts, noPressureAlerts) == std.set(['KubeContainerMemoryPressure', 'KubeContainerIOPressure']);

true
