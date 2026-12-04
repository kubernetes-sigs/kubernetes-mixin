# Copyright kubernetes-mixin Authors
# SPDX-License-Identifier: Apache-2.0
"""Check the chart's live scrape targets and mixin recording rules."""

import json
import subprocess
import time
from datetime import datetime
from urllib.parse import urlencode, urlsplit

import yaml

KUBECTL = ["kubectl", "--context", "kind-kube-prometheus-stack", "--request-timeout=10s"]


def prometheus(path, **params):
    proxy = "/api/v1/namespaces/monitoring/services/http:kps-prometheus:http-web/proxy"
    result = subprocess.check_output(
        [*KUBECTL, "get", "--raw",
         f"{proxy}/api/v1/{path}?{urlencode(params)}"], text=True,
    )
    return json.loads(result)["data"]


def resources(kind, selector):
    output = subprocess.check_output([
        *KUBECTL, "-n", "monitoring", "get", kind,
        "-l", selector, "--show-managed-fields", "-o", "json",
    ])
    return json.loads(output)["items"]


def timestamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def rules_ready(expected):
    # Helm can finish before the Operator publishes the new rules, or before
    # kubelet projects those ConfigMaps and Prometheus reloads them.
    published = {}
    changes = []
    for cm in resources("configmaps", "prometheus-name=kps-prometheus,managed-by=prometheus-operator"):
        for filename, contents in cm.get("data", {}).items():
            if filename.endswith(".yaml"):
                published[filename] = yaml.safe_load(contents)["groups"]
        changes.extend(timestamp(entry["time"]) for entry in cm["metadata"]["managedFields"])
    if not expected or published != expected:
        return ["waiting for the Operator to publish the current PrometheusRules"]
    runtime = prometheus("status/runtimeinfo")
    if not runtime["reloadConfigSuccess"] or timestamp(runtime["lastConfigTime"]) < max(changes):
        return ["waiting for Prometheus to load the current rule files"]
    return []


def problems(expected):
    targets = prometheus("targets", state="active")["activeTargets"]
    errors = rules_ready(expected)
    for job, path in [
        ("apiserver", "/metrics"),
        ("kube-controller-manager", "/metrics"),
        ("kube-scheduler", "/metrics"),
        ("kube-scheduler", "/metrics/resources"),
        ("kube-etcd", "/metrics"),
    ]:
        matched = [t for t in targets if t["labels"].get("job") == job
                   and urlsplit(t["scrapeUrl"]).path == path]
        healthy = {t["labels"]["instance"] for t in matched if t["health"] == "up"}
        if len(healthy) != 3:
            detail = ", ".join(t["lastError"] for t in matched if t["lastError"])
            errors.append(f"{job}{path}: {len(healthy)}/3 healthy instances {detail}".strip())
    pending = 0
    for group in prometheus("rules")["groups"]:
        for rule in group["rules"]:
            if rule["health"] == "err":
                errors.append(f"{rule['name']}: {rule['lastError']}")
            elif rule["health"] != "ok":
                pending += 1
    if pending:
        errors.append(f"{pending} rules awaiting evaluation")
    # A syntactically valid recording rule can still select no live series.
    for metric in ["kube_pod_resource_request",
                   "node_namespace_pod_container:container_cpu_usage_seconds_total:sum_irate"]:
        if not prometheus("query", query=metric)["result"]:
            errors.append(f"{metric}: no samples")
    return errors


expected = {}
for resource in resources("prometheusrules", "release=kps"):
    meta = resource["metadata"]
    filename = f"{meta['namespace']}-{meta['name']}-{meta['uid']}.yaml"
    expected[filename] = resource["spec"]["groups"]

deadline = time.monotonic() + 300
while True:
    try:
        errors = problems(expected)
    except subprocess.CalledProcessError as exc:
        errors = [str(exc)]
    if not errors:
        print("Control-plane targets, scheduler resource metrics and recording rules are healthy.")
        break
    if time.monotonic() >= deadline:
        raise SystemExit("\n".join(errors))
    print("Waiting for Prometheus: " + "; ".join(errors), flush=True)
    time.sleep(10)
