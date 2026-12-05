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

# kind can't report which runtime it will use, so mirror its selection logic:
# KIND_EXPERIMENTAL_PROVIDER if set, otherwise the first available of docker,
# nerdctl (or finch), podman. A runtime is available when `<tool> -v` prints
# "<tool> version ..." (so e.g. podman's docker shim doesn't count as docker).
# See DetectNodeProvider in sigs.k8s.io/kind/pkg/cluster/provider.go.
runtime_available() {
    local out
    out=$("$1" -v 2>/dev/null) || return 1
    [ "$(printf '%s\n' "$out" | wc -l)" -eq 1 ] && [[ "$out" == "$2 version"* ]]
}
kind_runtime=""
case "${KIND_EXPERIMENTAL_PROVIDER:-}" in
    "") candidates="docker nerdctl finch podman" ;;
    nerdctl) candidates="nerdctl finch" ;;
    *) candidates="$KIND_EXPERIMENTAL_PROVIDER" ;;
esac
for r in $candidates; do
    case "$r" in
        docker) prefix="Docker" ;;
        *) prefix="$r" ;;
    esac
    if runtime_available "$r" "$prefix"; then
        kind_runtime="$r"
        break
    fi
done
if [ -z "$kind_runtime" ]; then
    echo "ERROR: no usable container runtime for kind (tried: $candidates)" >&2
    exit 1
fi

# Multi-node kind clusters exhaust the default inotify limits ("too many open
# files"). Read them via a container so we see the kernel kind will actually
# use: the host on Linux, the container VM on macOS/Windows.
# https://kind.sigs.k8s.io/docs/user/known-issues/#pod-errors-due-to-too-many-open-files
inotify_limits=$("$kind_runtime" run --rm docker.io/library/busybox \
    sh -c 'echo $(cat /proc/sys/fs/inotify/max_user_instances /proc/sys/fs/inotify/max_user_watches)')
read -r inotify_instances inotify_watches <<< "$inotify_limits"
if ! [[ "$inotify_instances" =~ ^[0-9]+$ && "$inotify_watches" =~ ^[0-9]+$ ]]; then
    echo "ERROR: could not read inotify limits using $kind_runtime (got: '$inotify_limits')" >&2
    exit 1
fi
if [ "$inotify_instances" -lt 512 ] || [ "$inotify_watches" -lt 524288 ]; then
    set +x
    echo "ERROR: inotify limits too low for a multi-node kind cluster" >&2
    echo "  fs.inotify.max_user_instances = $inotify_instances (need >= 512)" >&2
    echo "  fs.inotify.max_user_watches   = $inotify_watches (need >= 524288)" >&2
    if [ "$(uname -s)" = "Linux" ]; then
        echo "Raise them with:" >&2
        echo "  sudo sysctl fs.inotify.max_user_instances=512 fs.inotify.max_user_watches=524288" >&2
        echo "To persist across reboots, add them to /etc/sysctl.conf:" >&2
        echo "  printf 'fs.inotify.max_user_watches = 524288\nfs.inotify.max_user_instances = 512\n' | sudo tee -a /etc/sysctl.conf" >&2
    else
        echo "Raise them inside your container runtime VM (Docker Desktop, Colima, Podman machine, etc.); see:" >&2
        echo "  https://kind.sigs.k8s.io/docs/user/known-issues/#pod-errors-due-to-too-many-open-files" >&2
    fi
    exit 1
fi

cp ../prometheus_alerts.yaml provisioning/prometheus/
cp ../prometheus_rules.yaml provisioning/prometheus/

# Create kind cluster (3 control-plane, 1 worker) with kube-scheduler resource
# metrics enabled. Mounts are only needed on the worker, where lgtm runs.
kind create cluster --name kubernetes-mixin --config - <<EOF
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
kubeadmConfigPatches:
  - |
    kind: ClusterConfiguration
    scheduler:
      extraArgs:
        authorization-always-allow-paths: "/metrics,/metrics/resources"
        bind-address: "0.0.0.0"
nodes:
  - role: control-plane
  - role: control-plane
  - role: control-plane
  - role: worker
    extraMounts:
    - hostPath: "$PWD/provisioning"
      containerPath: /kubernetes-mixin/provisioning
    - hostPath: "$PWD/../dashboards_out"
      containerPath: /kubernetes-mixin/dashboards_out
EOF

# Wait for cluster to be ready
kubectl wait --for=condition=Ready nodes --all --timeout=600s

# Create kube-scheduler service for metrics access
kubectl apply -f - <<EOF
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
kubectl apply -f lgtm.yaml
# kubectl port-forward service/lgtm 3000:3000 4317:4317 4318:4318 9090:9090

# scrape kube-state-metrics, node_exporter, cAdvisor, kubelet, kube-proxy, kube-apiserver, kube-controller-manager, kube-scheduler... write to prometheus
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update
helm upgrade --install otel-collector-deployment open-telemetry/opentelemetry-collector \
    -n default \
    -f otel-collector-deployment.values.yaml

# install kube-state-metrics
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install kube-state-metrics prometheus-community/kube-state-metrics \
    -n default

# install node_exporter
helm upgrade --install prometheus-node-exporter prometheus-community/prometheus-node-exporter \
    -n default

# TODO OATs:
# https://github.com/grafana/oats

# test metrics in prometheus
# test recording rules in prometheus
# test alerting rules in prometheus
# e2e test dashboards?
