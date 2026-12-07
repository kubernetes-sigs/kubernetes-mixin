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

// Removes duplicates while keeping the first occurrence of each element in place.
local unique(items) = std.foldl(
  function(acc, item) if std.member(acc, item) then acc else acc + [item],
  items,
  []
);

// The configured labels of one kind, which are empty when the configuration does not define them,
// for example after overriding additionalGrouping without `+`. Fails when the configuration is not
// an object of lists.
local configuredGroupingLabels(config, kind) =
  local additionalGrouping = std.get(config, 'additionalGrouping', {});
  local labels =
    if std.type(additionalGrouping) != 'object'
    then error 'additionalGrouping must be an object, got %s' % std.type(additionalGrouping)
    else std.get(additionalGrouping, kind, []);
  if std.type(labels) != 'array'
  then error 'additionalGrouping.%s must be an array of Prometheus label name strings, got %s' % [kind, std.type(labels)]
  else labels;

local groupingLabels(queryLabels, additionalLabels) =
  std.join(', ', unique(queryLabels + additionalLabels));

local withoutLabels(labels, excludedLabels) =
  [label for label in labels if !std.member(excludedLabels, label)];

// Returns the labels, or fails with the message and the conflicting labels when there are any.
local failOnConflicts(labels, conflicts, message) =
  if std.length(conflicts) > 0
  then error '%s: %s' % [message, std.join(', ', unique(conflicts))]
  else labels;

local validateGroupingLabels(labels, groupingConfig) =
  local isLetter(char) =
    (char >= 'a' && char <= 'z') ||
    (char >= 'A' && char <= 'Z');
  local isDigit(char) = char >= '0' && char <= '9';
  local validLabelName(label) =
    local chars = std.stringChars(label);
    std.length(chars) > 0 &&
    (isLetter(chars[0]) || chars[0] == '_') &&
    std.all([isLetter(char) || isDigit(char) || char == '_' for char in chars]);
  local reservedLabelName(label) =
    local chars = std.stringChars(label);
    std.length(chars) > 2 &&
    (chars[0] == '_') && (chars[1] == '_');
  [
    if std.type(label) != 'string'
    then error '%s must contain only Prometheus label name strings, got %s' % [groupingConfig, std.type(label)]
    else if !validLabelName(label)
    then error '%s contains an invalid Prometheus label name: %s' % [groupingConfig, label]
    else if reservedLabelName(label)
    then error '%s contains a reserved Prometheus label name that should not be used for grouping: %s' % [groupingConfig, label]
    else label
    for label in labels
  ];

local rejectGroupingLabels(labels, rejectedLabels, context, groupingConfig) =
  failOnConflicts(
    labels,
    [label for label in labels if std.member(rejectedLabels, label)],
    '%s contains labels that cannot be preserved in %s' % [groupingConfig, context]
  );

local rejectLabelsExcludedByWithout(labels, excludedLabels, context, groupingConfig) =
  failOnConflicts(
    labels,
    [label for label in labels if std.member(excludedLabels, label)],
    '%s contains labels removed by without() aggregations in %s' % [groupingConfig, context]
  );

// The kind of resource a rule is enriched for: the hidden `kind` field of the rule when present,
// otherwise detected from the alert name.
local ruleKind(rule) =
  if 'kind' in rule then rule.kind
  // Handle Alerts
  else if std.objectHas(rule, 'alert') then
    if std.startsWith(rule.alert, 'KubePod') then 'pod'
    else if std.startsWith(rule.alert, 'KubeContainer') then 'pod'
    else if std.startsWith(rule.alert, 'KubeStateful') then 'statefulset'
    else if std.startsWith(rule.alert, 'KubeDeploy') then 'deployment'
    else if std.startsWith(rule.alert, 'KubeDaemon') then 'daemonset'
    else if std.startsWith(rule.alert, 'KubeHpa') then 'horizontalpodautoscaler'
    else if std.startsWith(rule.alert, 'KubeJob') then 'job'
    else 'none'
  else 'none';

local requireAlertGroupingInRecordingRules(labels, recordingLabels, context) =
  failOnConflicts(
    labels,
    [label for label in labels if !std.member(recordingLabels, label)],
    'additionalGrouping.alertingRules labels used by recording-backed alerts must also be configured in additionalGrouping.recordingRules for %s' % context
  );

{
  mapRuleGroups(f): {
    groups: [
      group {
        rules: [
          f(rule)
          for rule in super.rules
        ],
      }
      for group in super.groups
    ],
  },

  // Validates the configured additional grouping labels of one kind ('recordingRules' or
  // 'alertingRules') for a module. Labels are rejected when they are not valid label names,
  // when the module's without() aggregations drop them (removedByWithout), or when the
  // module's queries consume, overwrite or otherwise cannot preserve them (rejected). The
  // labels every rule of the kind reserves are rejected implicitly. Returns the validated
  // labels, a by() helper that appends them, minus any per-rule exclusions, to a list of
  // query labels, and requireRecorded() for alerts that read recording rules.
  grouping(config, kind, context, rejected=[], removedByWithout=[])::
    local name = 'additionalGrouping.' + kind;
    local reserved = if kind == 'alertingRules' then ['__name__', 'alertname', 'severity'] else ['__name__'];
    local labels = rejectGroupingLabels(
      rejectLabelsExcludedByWithout(
        validateGroupingLabels(configuredGroupingLabels(config, kind), name),
        removedByWithout,
        context,
        name
      ),
      reserved + rejected,
      context,
      name
    );
    {
      labels: labels,
      by(queryLabels, excluded=[]):: groupingLabels(queryLabels, withoutLabels(labels, excluded)),
      // Checks that the labels, minus the inherentlyRecordedLabels, which the alert does not read from
      // recording rules, are also configured for the recording rules that back the alert.
      requireRecorded(inherentlyRecordedLabels, alertContext)::
        requireAlertGroupingInRecordingRules(
          withoutLabels(labels, inherentlyRecordedLabels),
          configuredGroupingLabels(config, 'recordingRules'),
          alertContext
        ),
    },

  humanizeSeconds(s)::
    if s > 60 * 60 * 24
    then '%.1f days' % (s / 60 / 60 / 24)
    else '%.1f hours' % (s / 60 / 60),

  // The labels that wrap_rule_for_labels copies onto the rules of the kind, such as 'pod', from the
  // kube_<kind>_labels metric. Only that metric carries them, so a rule must not group or match its
  // own metrics by them. Configurations without a list for the kind do not enrich it.
  enrichmentLabels(config, kind):: std.get(config, '%ss_join_labels' % kind, []),

  // Handle adding `group left` to join labels into rule by wrapping the rule in () * on(xxx) group_left(xxx) kube_xxx_labels
  // If kind of rule is not defined try to detect rule type by alert name
  // additionalLabels are extra matching labels, such as the validated grouping.labels of the
  // calling module. They default to none, so callers outside the mixin keep their existing
  // matching labels regardless of additionalGrouping.
  // Rules that group by additional labels render their expression with enrichmentLabels() of the
  // same kind excluded, which the hidden `kind` field of the rule keeps consistent with this wrapper.
  wrap_rule_for_labels(rule, config, additionalLabels=[]):
    // Detect Kind of rule from name unless hidden `kind field is passed in the rule`
    local kind = ruleKind(rule);

    local labels = {
      join_labels: config['%ss_join_labels' % kind],
      // since the label 'job' is reserved, the resource with kind Job uses the label 'job_name' instead
      on_labels: ['%s' % (if kind == 'job' then 'job_name' else kind), '%s' % config.namespaceLabel, '%s' % config.clusterLabel],
      metric: 'kube_%s_labels' % kind,
    };
    local additionalMatchingLabels = withoutLabels(
      additionalLabels,
      labels.join_labels + ['alertname'] + (if std.objectHas(rule, 'labels') then std.objectFields(rule.labels) else [])
    );
    local matchingLabels =
      if std.length(additionalMatchingLabels) == 0
      then std.join(',', labels.on_labels)
      else groupingLabels(labels.on_labels, additionalMatchingLabels);

    // Failed to identify kind - return raw rule
    if kind == 'none' then rule
    // No join labels passed in the config - return raw rule
    else if std.length(labels.join_labels) == 0 then rule
    // Wrap expr with join group left
    else
      rule {
        local expr = super.expr,
        expr: '(%(expr)s) * on (%(on)s) group_left(%(join)s) %(metric)s' % {
          expr: expr,
          on: matchingLabels,
          join: std.join(',', labels.join_labels),
          metric: labels.metric,
        },
      },

  // nodeFromInfo is expr, an instant vector, with each series' node from the resource it was sent with, as the label
  // node, as the joins with kube_pod_info or kubelet_node_name give it, for config.useInfoForNodes. By default, a
  // series without a node is dropped, as the joins drop it; keepUnmatched keeps it, for alerts that must still fire
  // without a node. Lines after the first are indented by indent, for the query it's put in.
  nodeFromInfo(config, expr, indent=0, keepUnmatched=false)::
    assert std.isString(config.infoNodeLabel) && std.length(config.infoNodeLabel) > 0 : 'infoNodeLabel must be a non-empty string';
    // Legacy Prometheus label names can appear unquoted in matchers; UTF-8 names such as k8s.node.name must be quoted.
    local isLegacyLabelName(s) =
      std.all([
        local c = std.codepoint(s[i]);
        (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || (i > 0 && c >= 48 && c <= 57)
        for i in std.range(0, std.length(s) - 1)
      ]);
    local label = config.infoNodeLabel;
    local matcher = if keepUnmatched then '.*' else '.+';
    local infoComment =
      if keepUnmatched
      then "# Each series' node, from its resource's target_info, keeping series without one."
      else "# Each series' node, from its resource's target_info. One without a node is dropped, as by the joins.";
    local labelMatcher = if isLegacyLabelName(label) then label else std.escapeStringJson(label);
    local labelStr = std.escapeStringJson(label);
    local query =
      // Skip the rename when target_info already names the label node; stripping it afterwards would delete node.
      if label == 'node' then |||
        %(infoComment)s
        info(%(expr)s, {node=~"%(matcher)s"})
      ||| % {
        infoComment: infoComment,
        expr: expr,
        matcher: matcher,
      } else |||
        label_replace(
          label_replace(
            %(infoComment)s
            info(%(expr)s, {%(labelMatcher)s=~"%(matcher)s"}),
            # As the label node, as the joins give it.
            "node", "$1", %(labelStr)s, "(.+)"
          ),
          # Without the resource's own label, which the joins don't give.
          %(labelStr)s, "", "", ""
        )
      ||| % {
        infoComment: infoComment,
        expr: expr,
        labelMatcher: labelMatcher,
        labelStr: labelStr,
        matcher: matcher,
      };
    std.join('\n' + std.repeat(' ', indent), std.split(std.rstripChars(query, '\n'), '\n')),

  // if showMultiCluster is true in config, return the string, otherwise return an empty string
  ifShowMultiCluster(config, string)::
    if config.showMultiCluster then string else '',
}
