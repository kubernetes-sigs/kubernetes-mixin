#!/usr/bin/env bash
# Copyright kubernetes-mixin Authors
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

scripts=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$scripts/../.." && pwd)
work="$root/tmp/kube-prometheus-stack"
mkdir -p "$work/sources" "$work/inputs"
cd "$work"

# Fetch the release source so the chart's generator scripts are available.
chart_version=$(helm dependency list "$scripts" | awk '$1 == "kube-prometheus-stack" {print $2}')
if [[ ! $chart_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Expected an exact kube-prometheus-stack release in $scripts/Chart.yaml" >&2
    exit 1
fi
chart_ref="kube-prometheus-stack-$chart_version"

fetch_source() {
    local repo=$1 rev=$2 dest="sources/${1##*/}-$2"
    if [[ ! -d "$dest" ]]; then
        local stage
        stage=$(mktemp -d "$work/sources/download.XXXXXX")
        if ! curl --fail --location --silent --show-error --retry 3 \
            "https://codeload.github.com/$repo/tar.gz/$rev" |
            tar -xz --strip-components=1 -C "$stage"; then
            rm -rf "$stage"
            return 1
        fi
        mv "$stage" "$dest"
    fi
}

fetch_source prometheus-community/helm-charts "$chart_ref"
upstream="$work/sources/helm-charts-$chart_ref/charts/kube-prometheus-stack"
# Preserve downloaded Helm dependencies between reloads.
if [[ ! -f chart/.source-revision ]] || [[ $(cat chart/.source-revision) != "$chart_ref" ]]; then
    rm -rf chart
    cp -R "$upstream" chart
    helm dependency build --skip-refresh chart
    echo "$chart_ref" > chart/.source-revision
fi

if [[ ! -x venv/bin/python ]]; then "${PYTHON:-python3}" -m venv venv; fi
venv/bin/python -m pip install --disable-pip-version-check -q -r chart/hack/requirements.txt

# Take dependency revisions from the chart's own sync configuration.
read_ref() {
    venv/bin/python -c 'import sys; sys.path.insert(0, "chart/hack"); import sync_prometheus_rules as rules; print(rules.refs["ref." + sys.argv[1]])' "$1"
}
kp_ref=$(read_ref kube-prometheus)
etcd_ref=$(read_ref etcd)
fetch_source prometheus-operator/kube-prometheus "$kp_ref"
fetch_source etcd-io/etcd "$etcd_ref"
kp="$work/sources/kube-prometheus-$kp_ref"
etcd="$work/sources/etcd-$etcd_ref"
rm -f inputs/{kube-prometheus,etcd}.git
ln -s "$kp" inputs/kube-prometheus.git
ln -s "$etcd" inputs/etcd.git

# Install the downstream lockfile once, then substitute this checkout at its
# actual import path. Jsonnet still resolves shared libraries from downstream.
mixin="$kp/vendor/github.com/kubernetes-monitoring/kubernetes-mixin"
if [[ ! -L "$mixin" ]] || [[ $(readlink "$mixin") != "$root" ]]; then
    (cd "$kp" && jb install)
    [[ -d "$mixin" ]]
    rm -rf "$mixin"
    ln -s "$root" "$mixin"
fi
(cd "$etcd/contrib/mixin" && jb install)

# The Windows dashboard generator writes _mixin.jsonnet into its input tree.
# Give it a private root and vendor directory, including uncommitted sources.
direct="$work/inputs/kubernetes-mixin.git"
mkdir -p "$direct"
rsync -a --delete --exclude='/.git' --exclude='/.context' --exclude='/tmp' \
    --exclude='/vendor' --exclude='/.vale' --exclude='/dashboards_out' "$root/" "$direct/"
(cd "$direct" && jb install)

(cd "$kp" && jsonnet -J vendor -e "(import 'example.jsonnet')['grafana-dashboardDefinitions']") \
    > inputs/grafana-dashboardDefinitions.json

# Reapply the adapter to pristine scripts. It changes input acquisition only.
cp "$upstream"/hack/sync_*.py chart/hack/
(cd chart/hack && patch -s -p0 < "$scripts/local-sources.patch")
find chart/templates/prometheus chart/templates/grafana -type f \
    \( -path '*/rules-*/*.yaml' -o -path '*/dashboards-*/*.yaml' \) -delete
venv/bin/python chart/hack/sync_prometheus_rules.py
venv/bin/python chart/hack/sync_grafana_dashboards.py
