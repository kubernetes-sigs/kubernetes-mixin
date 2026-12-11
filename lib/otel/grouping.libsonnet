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

local prometheusLabelNameChars = std.set(std.stringChars('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'));

local isValidPrometheusLabelName(attribute) =
  std.isString(attribute)
  && !std.isEmpty(attribute)
  && !std.member(std.stringChars('0123456789'), attribute[0])
  && std.all([std.member(prometheusLabelNameChars, char) for char in std.stringChars(attribute)]);

local resolveGroupingAttributes(config) =
  local groupingAttributes = std.get(std.get(config, 'custom', {}), 'groupingAttributes', []);
  local notStrings = [attribute for attribute in groupingAttributes if !std.isString(attribute)];
  assert notStrings == [] : 'custom.groupingAttributes must be label name strings, got %s' % [notStrings];
  local dottedAttributes = [attribute for attribute in groupingAttributes if std.member(attribute, '.')];
  assert dottedAttributes == [] : 'custom.groupingAttributes %s look like OTel attribute names; use their Prometheus form (deployment.environment.name -> deployment_environment_name)' % [dottedAttributes];
  local invalidAttributes = [attribute for attribute in groupingAttributes if !isValidPrometheusLabelName(attribute)];
  assert invalidAttributes == [] : 'custom.groupingAttributes must be valid Prometheus label names, got %s' % [invalidAttributes];
  groupingAttributes;

{
  maybeWithGrouping(by, config)::
    local groupingAttributes = resolveGroupingAttributes(config);
    if groupingAttributes == [] || by == null then by
    else by + [attribute for attribute in std.set(groupingAttributes) if !std.member(by, attribute)],
}
