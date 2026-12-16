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

local mixin = import '../mixin.libsonnet';

local alertNames(alerts) = std.set([rule.alert for group in alerts.groups for rule in group.rules]);

local prometheusOnly = mixin;
local mixed = mixin { _config+:: { queryTypes+: { otel+: { enabled: true } } } };
local otelOnly = mixin { _config+:: { queryTypes+: { prometheus+: { enabled: false }, otel+: { enabled: true } } } };

assert alertNames(otelOnly.prometheusAlerts) == alertNames(otelOnly.otel.prometheusAlerts) : 'with only otel enabled, prometheusAlerts must contain exactly the otel alerts, got %s' % [alertNames(otelOnly.prometheusAlerts)];

assert alertNames(mixed.prometheusAlerts) == std.setUnion(alertNames(prometheusOnly.prometheusAlerts), alertNames(otelOnly.prometheusAlerts)) : 'with both enabled, prometheusAlerts must contain the prometheus and otel alerts, got %s' % [alertNames(mixed.prometheusAlerts)];

std.manifestYamlDoc(otelOnly.prometheusAlerts)
