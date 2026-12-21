#!/bin/bash

# Copyright kubernetes-mixin Authors
# SPDX-License-Identifier: Apache-2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -ex

cp ../prometheus_alerts.yaml provisioning/prometheus/
cp ../prometheus_rules.yaml provisioning/prometheus/

./dev-kind.sh kubernetes-mixin "$PWD"

# Create kube-scheduler service for metrics access
kubectl --context kind-kubernetes-mixin apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: kube-scheduler
  namespace: kube-system
spec:
  selector:
    component: kube-scheduler
  ports:
  - port: 10259
    targetPort: 10259
    protocol: TCP
EOF

# run grafana, prometheus
kubectl --context kind-kubernetes-mixin apply -f lgtm.yaml
# kubectl port-forward service/lgtm 3000:3000 4317:4317 4318:4318 9090:9090

# scrape kube-state-metrics, node_exporter, cAdvisor, kubelet, kube-proxy, kube-apiserver, kube-controller-manager, kube-scheduler... write to prometheus
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update
helm --kube-context kind-kubernetes-mixin upgrade --install otel-collector-deployment open-telemetry/opentelemetry-collector \
    -n default \
    -f otel-collector-deployment.values.yaml

# install kube-state-metrics
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm --kube-context kind-kubernetes-mixin upgrade --install kube-state-metrics prometheus-community/kube-state-metrics \
    -n default

# install node_exporter
helm --kube-context kind-kubernetes-mixin upgrade --install prometheus-node-exporter prometheus-community/prometheus-node-exporter \
    -n default

# TODO OATs:
# https://github.com/grafana/oats

# test metrics in prometheus
# test recording rules in prometheus
# test alerting rules in prometheus
# e2e test dashboards?
