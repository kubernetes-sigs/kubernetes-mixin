# Copyright kubernetes-mixin Authors
# SPDX-License-Identifier: Apache-2.0
"""Check the chart's live scrape targets and mixin recording rules."""

import json
import re
import subprocess
import time
from functools import lru_cache
from pathlib import Path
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
        "-l", selector, "-o", "json",
    ])
    return json.loads(output)["items"]


@lru_cache(maxsize=None)
def format_query(query):
    return prometheus("format_query", query=query)


def seconds(duration):
    # Kubernetes has already validated these Prometheus duration strings.
    units = {"y": 31536000, "w": 604800, "d": 86400, "h": 3600,
             "m": 60, "s": 1, "ms": 0.001}
    return sum(int(n) * units[u] for n, u in re.findall(r"(\d+)(ms|[ywdhms])", duration))


def loaded_rule_matches(spec, live, group_labels):
    alert = "alert" in spec
    query = str(spec["expr"])
    return (
        live["type"] == ("alerting" if alert else "recording")
        and live["name"] == spec["alert" if alert else "record"]
        and live.get("labels", {}) == {**group_labels, **spec.get("labels", {})}
        and live.get("annotations", {}) == spec.get("annotations", {})
        and live.get("duration", 0) == seconds(spec.get("for", "0s"))
        and live.get("keepFiringFor", 0) == seconds(spec.get("keep_firing_for", "0s"))
        and (query == live["query"] or format_query(query) == format_query(live["query"]))
    )


def loaded_rule_errors(expected, live_groups):
    live = {(Path(g["file"]).name, g["name"]): g for g in live_groups}
    desired = {(file, g["name"]): g for file, groups in expected.items() for g in groups}
    if live.keys() != desired.keys():
        return ["loaded Prometheus rule groups differ from the current PrometheusRules"]
    for key, group in desired.items():
        actual = live[key]
        rules = group["rules"]
        if (actual["limit"] != group.get("limit", 0)
                or ("interval" in group and actual["interval"] != seconds(group["interval"]))
                or len(actual["rules"]) != len(rules)):
            return [f"{key[1]}: loaded rule group differs from its specification"]
        for spec, rule in zip(rules, actual["rules"]):
            if not loaded_rule_matches(spec, rule, group.get("labels", {})):
                return [f"{key[1]}: waiting for current definition of {spec.get('alert', spec.get('record'))}"]
    return []


def rules_ready(expected, live_groups):
    # Helm can finish before the Operator publishes the new rules, or before
    # kubelet projects those ConfigMaps and Prometheus reloads them.
    published = {}
    for cm in resources("configmaps", "prometheus-name=kps-prometheus,managed-by=prometheus-operator"):
        for filename, contents in cm.get("data", {}).items():
            if filename.endswith(".yaml"):
                published[filename] = yaml.safe_load(contents)["groups"]
    if not expected or published != expected:
        return ["waiting for the Operator to publish the current PrometheusRules"]
    if not prometheus("status/runtimeinfo")["reloadConfigSuccess"]:
        return ["the last Prometheus configuration reload failed"]
    return loaded_rule_errors(expected, live_groups)


def problems(expected):
    targets = prometheus("targets", state="active")["activeTargets"]
    live_groups = prometheus("rules")["groups"]
    errors = rules_ready(expected, live_groups)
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
    for group in live_groups:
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


def main():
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


if __name__ == "__main__":
    main()
