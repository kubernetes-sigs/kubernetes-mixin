// Copyright kubernetes-mixin Authors
// SPDX-License-Identifier: Apache-2.0

// Command lgtm-check verifies that a running LGTM development environment has
// healthy scrapes, loaded the current rule files, and is producing the
// recording rules needed to validate the mixin.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"strconv"
	"strings"
	"time"

	"gopkg.in/yaml.v3"
)

const expectedCluster = "kubernetes-mixin"

var expectedJobs = []string{
	"cadvisor",
	"kubelet",
	"kube-state-metrics",
	"node-exporter",
	"kube-scheduler",
	"kube-scheduler-resources",
}

var sampleQueries = []struct {
	name string
	expr string
}{
	{"kube_pod_resource_request", "kube_pod_resource_request"},
	{"node_cpu_seconds_total", "node_cpu_seconds_total"},
	{"container_cpu_usage_seconds_total", "container_cpu_usage_seconds_total"},
	{"kubelet_runtime_operations_total", "kubelet_runtime_operations_total"},
	{"scheduler_pod_scheduling_sli_duration_seconds_bucket", "scheduler_pod_scheduling_sli_duration_seconds_bucket"},
	{"node_namespace_pod_container:container_cpu_usage_seconds_total:sum_irate", "node_namespace_pod_container:container_cpu_usage_seconds_total:sum_irate"},
	{"cluster_quantile:scheduler_pod_scheduling_sli_duration_seconds:histogram_quantile", "cluster_quantile:scheduler_pod_scheduling_sli_duration_seconds:histogram_quantile"},
}

type options struct {
	cluster string
	timeout time.Duration
	rules   []string
}

type expectedFile struct {
	Groups []expectedGroup `yaml:"groups"`
}

type expectedGroup struct {
	Name     string            `yaml:"name"`
	Interval string            `yaml:"interval"`
	Limit    int               `yaml:"limit"`
	Labels   map[string]string `yaml:"labels"`
	Rules    []expectedRule    `yaml:"rules"`
}

type expectedRule struct {
	Alert         string            `yaml:"alert"`
	Record        string            `yaml:"record"`
	Expr          string            `yaml:"expr"`
	For           string            `yaml:"for"`
	KeepFiringFor string            `yaml:"keep_firing_for"`
	Labels        map[string]string `yaml:"labels"`
	Annotations   map[string]string `yaml:"annotations"`
}

type expectedGroupKey struct {
	file string
	name string
}

type expectedGroupSpec struct {
	key   expectedGroupKey
	group expectedGroup
}

type runtimeInfo struct {
	ReloadConfigSuccess bool `json:"reloadConfigSuccess"`
}

type liveRules struct {
	Groups []liveGroup `json:"groups"`
}

type liveGroup struct {
	Name     string     `json:"name"`
	File     string     `json:"file"`
	Interval float64    `json:"interval"`
	Limit    int        `json:"limit"`
	Rules    []liveRule `json:"rules"`
}

type liveRule struct {
	Type          string            `json:"type"`
	Name          string            `json:"name"`
	Query         string            `json:"query"`
	Duration      float64           `json:"duration"`
	KeepFiringFor float64           `json:"keepFiringFor"`
	Labels        map[string]string `json:"labels"`
	Annotations   map[string]string `json:"annotations"`
	Health        string            `json:"health"`
	LastError     string            `json:"lastError"`
}

type queryData struct {
	Result []querySample `json:"result"`
}

type querySample struct {
	Metric map[string]string  `json:"metric"`
	Value  [2]json.RawMessage `json:"value"`
}

type checker struct {
	client       *prometheusClient
	expected     map[expectedGroupKey]expectedGroup
	expectedList []expectedGroupSpec
	formatted    map[string]string
}

type prometheusClient struct {
	context string
}

func (c *prometheusClient) get(path string, params url.Values, out any) error {
	proxy := "/api/v1/namespaces/default/services/http:lgtm:9090/proxy/api/v1/" + path
	if len(params) > 0 {
		proxy += "?" + params.Encode()
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "kubectl", "--context", c.context,
		"--request-timeout=10s", "get", "--raw", proxy)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		message := strings.TrimSpace(stderr.String())
		if message == "" {
			message = err.Error()
		}
		return fmt.Errorf("%s: %s", path, message)
	}
	var envelope struct {
		Status    string          `json:"status"`
		Data      json.RawMessage `json:"data"`
		ErrorType string          `json:"errorType"`
		Error     string          `json:"error"`
	}
	if err := json.Unmarshal(stdout.Bytes(), &envelope); err != nil {
		return fmt.Errorf("decode Prometheus %s response: %w", path, err)
	}
	if envelope.Status != "success" {
		return fmt.Errorf("Prometheus %s: %s: %s", path, envelope.ErrorType, envelope.Error)
	}
	if out != nil {
		if err := json.Unmarshal(envelope.Data, out); err != nil {
			return fmt.Errorf("decode Prometheus %s data: %w", path, err)
		}
	}
	return nil
}

func loadExpected(paths []string) ([]expectedGroupSpec, map[expectedGroupKey]expectedGroup, error) {
	list := make([]expectedGroupSpec, 0)
	byKey := make(map[expectedGroupKey]expectedGroup)
	for _, path := range paths {
		contents, err := os.ReadFile(path)
		if err != nil {
			return nil, nil, err
		}
		var file expectedFile
		if err := yaml.Unmarshal(contents, &file); err != nil {
			return nil, nil, fmt.Errorf("parse %s: %w", path, err)
		}
		for _, group := range file.Groups {
			key := expectedGroupKey{file: filepath.Base(path), name: group.Name}
			if _, exists := byKey[key]; exists {
				return nil, nil, fmt.Errorf("duplicate expected rule group %s in %s", group.Name, path)
			}
			byKey[key] = group
			list = append(list, expectedGroupSpec{key: key, group: group})
		}
	}
	return list, byKey, nil
}

func normalizeMap(values map[string]string) map[string]string {
	if values == nil {
		return map[string]string{}
	}
	return values
}

func mergeLabels(group, rule map[string]string) map[string]string {
	merged := make(map[string]string, len(group)+len(rule))
	for key, value := range group {
		merged[key] = value
	}
	for key, value := range rule {
		merged[key] = value
	}
	return merged
}

var durationPattern = regexp.MustCompile(`(\d+)(ms|[ywdhms])`)

func seconds(duration string) float64 {
	units := map[string]float64{
		"y": 31536000, "w": 604800, "d": 86400, "h": 3600, "m": 60, "s": 1, "ms": 0.001,
	}
	total := 0.0
	for _, match := range durationPattern.FindAllStringSubmatch(duration, -1) {
		value, _ := strconv.ParseFloat(match[1], 64)
		total += value * units[match[2]]
	}
	return total
}

func (c *checker) formatQuery(query string) (string, error) {
	if formatted, ok := c.formatted[query]; ok {
		return formatted, nil
	}
	var result string
	if err := c.client.get("format_query", url.Values{"query": {query}}, &result); err != nil {
		return "", err
	}
	c.formatted[query] = result
	return result, nil
}

func (c *checker) queryMatches(expected, actual string) (bool, error) {
	if strings.TrimSpace(expected) == strings.TrimSpace(actual) {
		return true, nil
	}
	expectedFormat, err := c.formatQuery(expected)
	if err != nil {
		return false, err
	}
	actualFormat, err := c.formatQuery(actual)
	if err != nil {
		return false, err
	}
	return expectedFormat == actualFormat, nil
}

func (c *checker) checkRules(live liveRules) []error {
	liveByKey := make(map[expectedGroupKey]liveGroup, len(live.Groups))
	for _, group := range live.Groups {
		key := expectedGroupKey{file: filepath.Base(group.File), name: group.Name}
		liveByKey[key] = group
	}
	if len(liveByKey) != len(c.expected) {
		return []error{fmt.Errorf("loaded Prometheus rule groups differ from the current rule files")}
	}
	for key := range c.expected {
		if _, ok := liveByKey[key]; !ok {
			return []error{fmt.Errorf("loaded Prometheus rule groups differ from the current rule files")}
		}
	}
	var errs []error
	for _, spec := range c.expectedList {
		key := spec.key
		group := spec.group
		actual := liveByKey[key]
		if actual.Limit != group.Limit {
			errs = append(errs, fmt.Errorf("%s: loaded rule group limit differs from its specification", key.name))
			continue
		}
		if group.Interval != "" && actual.Interval != seconds(group.Interval) {
			errs = append(errs, fmt.Errorf("%s: loaded rule group interval differs from its specification", key.name))
			continue
		}
		if len(actual.Rules) != len(group.Rules) {
			errs = append(errs, fmt.Errorf("%s: loaded rule group differs from its specification", key.name))
			continue
		}
		for i, expected := range group.Rules {
			rule := actual.Rules[i]
			alert := expected.Alert != ""
			expectedName := expected.Record
			expectedType := "recording"
			if alert {
				expectedName = expected.Alert
				expectedType = "alerting"
			}
			if rule.Type != expectedType || rule.Name != expectedName ||
				!reflect.DeepEqual(normalizeMap(rule.Labels), mergeLabels(group.Labels, expected.Labels)) ||
				!reflect.DeepEqual(normalizeMap(rule.Annotations), normalizeMap(expected.Annotations)) ||
				rule.Duration != seconds(expected.For) ||
				rule.KeepFiringFor != seconds(expected.KeepFiringFor) {
				errs = append(errs, fmt.Errorf("%s: waiting for current definition of %s", key.name, expectedName))
				continue
			}
			matches, err := c.queryMatches(expected.Expr, rule.Query)
			if err != nil {
				errs = append(errs, fmt.Errorf("%s: %v", expectedName, err))
				continue
			}
			if !matches {
				errs = append(errs, fmt.Errorf("%s: waiting for current definition of %s", key.name, expectedName))
			}
		}
	}
	return errs
}

func (c *checker) checkRuleHealth(live liveRules) []error {
	var errs []error
	pending := 0
	for _, group := range live.Groups {
		for _, rule := range group.Rules {
			switch rule.Health {
			case "err":
				message := rule.LastError
				if message == "" {
					message = "rule evaluation failed"
				}
				errs = append(errs, fmt.Errorf("%s: %s", rule.Name, message))
			case "ok":
			default:
				pending++
			}
		}
	}
	if pending > 0 {
		errs = append(errs, fmt.Errorf("%d rules awaiting evaluation", pending))
	}
	return errs
}

func (c *checker) query(expr string) ([]querySample, error) {
	var data queryData
	if err := c.client.get("query", url.Values{"query": {expr}}, &data); err != nil {
		return nil, err
	}
	return data.Result, nil
}

func sampleValue(sample querySample) (float64, error) {
	var raw string
	if err := json.Unmarshal(sample.Value[1], &raw); err != nil {
		return 0, err
	}
	return strconv.ParseFloat(raw, 64)
}

func jobRegex() string {
	return strings.Join(expectedJobs, "|")
}

func (c *checker) checkUp() []error {
	samples, err := c.query("up")
	if err != nil {
		return []error{err}
	}
	expected := make(map[string]bool, len(expectedJobs))
	for _, job := range expectedJobs {
		expected[job] = false
	}
	var errs []error
	for _, sample := range samples {
		job := sample.Metric["job"]
		if _, ok := expected[job]; !ok {
			continue
		}
		expected[job] = true
		value, err := sampleValue(sample)
		if err != nil {
			errs = append(errs, fmt.Errorf("%s: decode up value: %w", job, err))
			continue
		}
		if value != 1 {
			errs = append(errs, fmt.Errorf("%s: up is %v, want 1", job, value))
		}
		if sample.Metric["cluster"] != expectedCluster {
			errs = append(errs, fmt.Errorf("%s: missing cluster=%q label", job, expectedCluster))
		}
	}
	for _, job := range expectedJobs {
		if !expected[job] {
			errs = append(errs, fmt.Errorf("%s: no up samples", job))
		}
	}
	return errs
}

func (c *checker) checkJobSamples() []error {
	expr := fmt.Sprintf(`count by (job) ({__name__!~"up|scrape_.*|target_info", job=~"%s"})`, jobRegex())
	samples, err := c.query(expr)
	if err != nil {
		return []error{err}
	}
	seen := make(map[string]bool, len(expectedJobs))
	for _, sample := range samples {
		seen[sample.Metric["job"]] = true
	}
	var errs []error
	for _, job := range expectedJobs {
		if !seen[job] {
			errs = append(errs, fmt.Errorf("%s: no samples", job))
		}
	}
	return errs
}

func (c *checker) checkSamples() []error {
	var errs []error
	for _, query := range sampleQueries {
		samples, err := c.query(query.expr)
		if err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", query.name, err))
			continue
		}
		if len(samples) == 0 {
			errs = append(errs, fmt.Errorf("%s: no samples", query.name))
		}
	}
	return errs
}

func (c *checker) checkOnce() []error {
	var info runtimeInfo
	if err := c.client.get("status/runtimeinfo", nil, &info); err != nil {
		return []error{err}
	}
	var errs []error
	if !info.ReloadConfigSuccess {
		errs = append(errs, fmt.Errorf("the last Prometheus configuration reload failed"))
	}
	var live liveRules
	if err := c.client.get("rules", nil, &live); err != nil {
		errs = append(errs, err)
	} else {
		errs = append(errs, c.checkRules(live)...)
		errs = append(errs, c.checkRuleHealth(live)...)
	}
	errs = append(errs, c.checkUp()...)
	errs = append(errs, c.checkJobSamples()...)
	errs = append(errs, c.checkSamples()...)
	return errs
}

func main() {
	flags := flag.NewFlagSet(os.Args[0], flag.ExitOnError)
	cluster := flags.String("cluster", "kubernetes-mixin", "kind cluster name")
	timeout := flags.Duration("timeout", 300*time.Second, "readiness timeout")
	rules := flags.String("rules", "prometheus_rules.yaml", "generated rule file to verify")
	alerts := flags.String("alerts", "prometheus_alerts.yaml", "generated alert file to verify")
	if err := flags.Parse(os.Args[1:]); err != nil {
		os.Exit(2)
	}

	expectedList, expectedByKey, err := loadExpected([]string{*rules, *alerts})
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	c := &checker{
		client:       &prometheusClient{context: "kind-" + *cluster},
		expected:     expectedByKey,
		expectedList: expectedList,
		formatted:    make(map[string]string),
	}
	deadline := time.Now().Add(*timeout)
	for {
		errs := c.checkOnce()
		if len(errs) == 0 {
			fmt.Printf("%s: scrape targets, samples and recording rules are healthy.\n", *cluster)
			return
		}
		if time.Now().After(deadline) {
			for _, err := range errs {
				fmt.Fprintln(os.Stderr, err)
			}
			os.Exit(1)
		}
		messages := make([]string, 0, len(errs))
		for _, err := range errs {
			messages = append(messages, err.Error())
		}
		fmt.Printf("Waiting for Prometheus in %s: %s\n", *cluster, strings.Join(messages, "; "))
		time.Sleep(10 * time.Second)
	}
}
