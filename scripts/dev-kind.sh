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

set -euo pipefail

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
# shellcheck disable=SC2016 # Read the container kernel's limits.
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
        printf '%s\n' "  printf 'fs.inotify.max_user_watches = 524288\nfs.inotify.max_user_instances = 512\n' | sudo tee -a /etc/sysctl.conf" >&2
    else
        echo "Raise them inside your container runtime VM (Docker Desktop, Colima, Podman machine, etc.); see:" >&2
        echo "  https://kind.sigs.k8s.io/docs/user/known-issues/#pod-errors-due-to-too-many-open-files" >&2
    fi
    exit 1
fi

name=$1
# LGTM's Collector scrapes the scheduler anonymously. The Helm chart uses its
# ServiceAccount and RBAC, including for /metrics/resources.
scheduler_auth=""
if [[ $# -eq 2 ]]; then
    scheduler_auth='        authorization-always-allow-paths: "/metrics,/metrics/resources"'
fi
# The LGTM backend also mounts its provisioning and generated dashboards.
{
    cat <<EOF
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
kubeadmConfigPatches:
  - |
    kind: ClusterConfiguration
    scheduler:
      extraArgs:
$scheduler_auth
        bind-address: "0.0.0.0"
    controllerManager:
      extraArgs:
        bind-address: "0.0.0.0"
    etcd:
      local:
        extraArgs:
          listen-metrics-urls: "http://0.0.0.0:2381"
  - |
    kind: KubeProxyConfiguration
    metricsBindAddress: "0.0.0.0:10249"
nodes:
  - role: control-plane
  - role: control-plane
  - role: control-plane
  - role: worker
EOF
    if [[ $# -eq 2 ]]; then
        cat <<EOF
    extraMounts:
    - hostPath: "$2/provisioning"
      containerPath: /kubernetes-mixin/provisioning
    - hostPath: "$2/../dashboards_out"
      containerPath: /kubernetes-mixin/dashboards_out
EOF
    fi
} | kind create cluster --name "$name" --config -

kubectl --context "kind-$name" wait --for=condition=Ready nodes --all --timeout=600s
