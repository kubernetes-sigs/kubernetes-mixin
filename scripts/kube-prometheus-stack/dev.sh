#!/usr/bin/env bash
# Copyright kubernetes-mixin Authors
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

scripts=$(cd "$(dirname "$0")" && pwd)
cluster=kube-prometheus-stack
work="$scripts/../../tmp/$cluster"
mkdir -p "$work"
export KUBECONFIG="$work/kubeconfig"
# Keep concurrent reloads from writing the same chart or upgrading the same release.
# flock is released when this shell closes fd 9, including after an interruption.
if [[ $1 != port-forward ]]; then
    exec 9>"$work/deploy.lock"
    "${PYTHON:-python3}" -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
fi
case "$1" in
    down)
        exec kind delete cluster --name "$cluster" --kubeconfig "$KUBECONFIG"
        ;;
    up)
        clusters=$(kind get clusters)
        if ! grep -Fxq "$cluster" <<< "$clusters"; then
            "$scripts/../dev-kind.sh" "$cluster"
        fi
        ;;
    reload|port-forward) ;;
    *) exit 2 ;;
esac

kind export kubeconfig --name "$cluster" --kubeconfig "$KUBECONFIG"
if [[ $1 == port-forward ]]; then
    log=$(mktemp)
    stop_forwards() {
        for pid in "${grafana_pid:-}" "${prometheus_pid:-}"; do
            if [[ -n $pid ]]; then kill "$pid" 2>/dev/null || true; fi
        done
        wait || true
    }
    trap 'stop_forwards; rm -f "$log"' EXIT
    trap 'exit 130' INT TERM
    while true; do
        : > "$log"
        kubectl --context "kind-$cluster" -n monitoring port-forward --address 127.0.0.1 svc/kps-grafana 3001:80 2>>"$log" &
        grafana_pid=$!
        kubectl --context "kind-$cluster" -n monitoring port-forward --address 127.0.0.1 svc/kps-prometheus 9091:9090 2>>"$log" &
        prometheus_pid=$!
        # macOS ships Bash 3 without wait -n.
        while kill -0 "$grafana_pid" 2>/dev/null && kill -0 "$prometheus_pid" 2>/dev/null; do
            sleep 1
        done
        stop_forwards
        cat "$log" >&2
        # An upgrade may replace a forwarded pod. Reconnect to its Service.
        grep -q 'lost connection to pod' "$log" || exit 1
    done
fi

"$scripts/sync.sh"
helm --kube-context "kind-$cluster" upgrade --install kps "$work/chart" -n monitoring --create-namespace \
    --values "$scripts/values.yaml" --wait --timeout 10m
"$work/venv/bin/python" "$scripts/check.py"
echo 'Run make kube-prometheus-stack-port-forward and open http://127.0.0.1:3001'
