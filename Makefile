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

BIN_DIR ?= $(shell pwd)/tmp/bin

JSONNET_VENDOR=vendor
GRAFANA_DASHBOARD_LINTER_VERSION=v0.1.0
GRAFANA_DASHBOARD_LINTER_BIN=$(BIN_DIR)/dashboard-linter
JB_BIN=$(BIN_DIR)/jb
JSONNET_BIN=$(BIN_DIR)/jsonnet
JSONNETLINT_BIN=$(BIN_DIR)/jsonnet-lint
JSONNETFMT_BIN=$(BIN_DIR)/jsonnetfmt
MD_FILES = $(shell find . \( -type d -name '.vale' -o -type d -name 'tmp' -o -type d -name 'vendor' \) -prune -o -type f -name "*.md" -print)
MARKDOWNFMT_BIN=$(BIN_DIR)/markdownfmt
VALE_BIN=$(BIN_DIR)/vale
PROMTOOL_BIN=$(BIN_DIR)/promtool
PINT_BIN=$(BIN_DIR)/pint
METRICS_BIN=$(BIN_DIR)/required-metrics
LGTM_CHECK_BIN=$(BIN_DIR)/lgtm-check
METRICS_FILE=metrics.txt
MIXIN_SOURCES=mixin.libsonnet config.libsonnet lib/utils.libsonnet
ADDITIONAL_GROUPING_RULES=tmp/additional-grouping-rules.yaml
ADDITIONAL_GROUPING_ALERTS=tmp/additional-grouping-alerts.yaml
ALL_RULES_FILE=tmp/prometheus_rules_all.yaml
TOOLING=$(JB_BIN) $(JSONNETLINT_BIN) $(JSONNET_BIN) $(JSONNETFMT_BIN) $(PROMTOOL_BIN) $(MARKDOWNFMT_BIN) $(VALE_BIN) $(PINT_BIN)
NPROC ?= $(shell nproc 2>/dev/null || sysctl -n hw.logicalcpu 2>/dev/null || echo 4)
JSONNETFMT_ARGS=-n 2 --max-blank-lines 2 --string-style s --comment-style s
SRC_DIR ?=dashboards
OUT_DIR ?=dashboards_out
# The LGTM environment's kind cluster, for dev-reload and dev-down.
DEV_CLUSTER ?= kubernetes-mixin

.PHONY: all
all: fmt generate lint test

.PHONY: dev
dev: generate lint
	@cd scripts && ./lgtm.sh && \
	echo '' && \
	echo '╔═══════════════════════════════════════════════════════════════╗' && \
	echo '║             🚀 Development Environment Ready! 🚀              ║' && \
	echo '║                                                               ║' && \
	echo '║   Run `make dev-port-forward`                                 ║' && \
	echo '║   Grafana will be available at http://localhost:3000          ║' && \
	echo '║                                                               ║' && \
	echo '║   Data will be available in a few minutes.                    ║' && \
	echo '║                                                               ║' && \
	echo '║   Dashboards will refresh every 10s, run `make generate`      ║' && \
	echo '║   and refresh your browser to see the changes.                ║' && \
	echo '║                                                               ║' && \
	echo '║   Alert and recording rules require `make dev-reload`.        ║' && \
	echo '║                                                               ║' && \
	echo '╚═══════════════════════════════════════════════════════════════╝'

.PHONY: dev-port-forward
dev-port-forward:
	kubectl --context kind-kubernetes-mixin wait --for=condition=Ready pods -l app=lgtm --timeout=300s
	kubectl --context kind-kubernetes-mixin port-forward service/lgtm 3000:3000 4317:4317 4318:4318 9090:9090

dev-reload: clean-dashboards clean-alerts clean-rules generate lint $(LGTM_CHECK_BIN)
	@cp -v prometheus_alerts.yaml scripts/provisioning/prometheus/ && \
	cp -v prometheus_rules.yaml scripts/provisioning/prometheus/ && \
	kubectl --context kind-$(DEV_CLUSTER) apply -f scripts/lgtm.yaml && \
	kubectl --context kind-$(DEV_CLUSTER) rollout restart deployment/lgtm && \
	echo '╔═══════════════════════════════════════════════════════════════╗' && \
	echo '║                                                               ║' && \
	echo '║           🔄 Reloading Alert and Recording Rules...           ║' && \
	echo '║                                                               ║' && \
	echo '╚═══════════════════════════════════════════════════════════════╝' && \
	kubectl --context kind-$(DEV_CLUSTER) rollout status deployment/lgtm && \
	$(LGTM_CHECK_BIN) --cluster $(DEV_CLUSTER)

.PHONY: dev-check dev-otlp-check
dev-check: $(LGTM_CHECK_BIN) prometheus_rules.yaml prometheus_alerts.yaml
	$(LGTM_CHECK_BIN) --cluster $(DEV_CLUSTER)

dev-otlp-check:
	$(MAKE) dev-check DEV_CLUSTER=kubernetes-mixin-otlp

.PHONY: dev-down
dev-down:
	kind delete cluster --name $(DEV_CLUSTER)

# The LGTM environment again, in its own cluster, with the collector sending
# OTLP instead of remote writing (scripts/otel-collector-otlp.values.yaml).
.PHONY: dev-otlp dev-otlp-port-forward dev-otlp-reload dev-otlp-down
dev-otlp: generate lint
	@cd scripts && ./lgtm.sh kubernetes-mixin-otlp otel-collector-otlp.values.yaml && \
	echo 'Run `make dev-otlp-port-forward` and open http://localhost:3002'

dev-otlp-port-forward:
	kubectl --context kind-kubernetes-mixin-otlp wait --for=condition=Ready pods -l app=lgtm --timeout=300s
	kubectl --context kind-kubernetes-mixin-otlp port-forward service/lgtm 3002:3000 9092:9090

dev-otlp-reload:
	$(MAKE) dev-reload DEV_CLUSTER=kubernetes-mixin-otlp

dev-otlp-down:
	$(MAKE) dev-down DEV_CLUSTER=kubernetes-mixin-otlp

.PHONY: kube-prometheus-stack kube-prometheus-stack-reload kube-prometheus-stack-port-forward kube-prometheus-stack-down
kube-prometheus-stack: $(JB_BIN) $(JSONNET_BIN)
	PATH="$(BIN_DIR):$$PATH" ./scripts/kube-prometheus-stack/dev.sh up

kube-prometheus-stack-reload: $(JB_BIN) $(JSONNET_BIN)
	PATH="$(BIN_DIR):$$PATH" ./scripts/kube-prometheus-stack/dev.sh reload

kube-prometheus-stack-port-forward:
	./scripts/kube-prometheus-stack/dev.sh port-forward

kube-prometheus-stack-down:
	./scripts/kube-prometheus-stack/dev.sh down

clean-alerts:
	rm -f prometheus_alerts.yaml

clean-rules:
	rm -f prometheus_rules.yaml
	rm -f $(ALL_RULES_FILE)

clean-dashboards:
	rm -f $(OUT_DIR)/*.json*
	rm -f $(OUT_DIR)/.dashboards-generated

# Find all libsonnet files recursively in the dashboards directory
DASHBOARD_SOURCES = $(shell find $(SRC_DIR) -name '*.libsonnet' 2>/dev/null)

.PHONY: generate
generate: prometheus_alerts.yaml prometheus_rules.yaml $(OUT_DIR)/.dashboards-generated $(METRICS_FILE)

$(JSONNET_VENDOR): $(JB_BIN) jsonnetfile.json
	$(JB_BIN) install

.PHONY: fmt
fmt: jsonnet-fmt markdownfmt

.PHONY: jsonnet-fmt
jsonnet-fmt: $(JSONNETFMT_BIN)
	@find . -name 'tmp' -prune -o -name 'vendor' -prune -o -name '*.libsonnet' -print -o -name '*.jsonnet' -print | \
		xargs -n 1 -P $(NPROC) -- $(JSONNETFMT_BIN) $(JSONNETFMT_ARGS) -i

.PHONY: markdownfmt
markdownfmt: $(MARKDOWNFMT_BIN)
	@for file in $(MD_FILES); do $(MARKDOWNFMT_BIN) -w -gofmt $$file; done

prometheus_alerts.yaml: $(JSONNET_BIN) $(MIXIN_SOURCES) lib/alerts.jsonnet alerts/*.libsonnet
	@$(JSONNET_BIN) -J vendor -S lib/alerts.jsonnet > $@

prometheus_rules.yaml: $(JSONNET_BIN) $(MIXIN_SOURCES) lib/rules.jsonnet rules/*.libsonnet
	@$(JSONNET_BIN) -J vendor -S lib/rules.jsonnet > $@

$(ALL_RULES_FILE): $(JSONNET_BIN) $(MIXIN_SOURCES) lib/rules-all.jsonnet lib/rules-all.libsonnet rules/*.libsonnet
	@mkdir -p $(dir $@)
	@$(JSONNET_BIN) -J vendor -S lib/rules-all.jsonnet > $@

tmp/additional-grouping-%.yaml: tests/additional-grouping-%.jsonnet $(JSONNET_BIN) $(JSONNET_VENDOR) $(MIXIN_SOURCES) lib/rules-all.libsonnet rules/*.libsonnet alerts/*.libsonnet
	@mkdir -p $(@D)
	@$(JSONNET_BIN) -J vendor -S $< > $@.tmp && mv $@.tmp $@

$(OUT_DIR)/.dashboards-generated: $(JSONNET_BIN) $(JSONNET_VENDOR) mixin.libsonnet lib/dashboards.jsonnet $(DASHBOARD_SOURCES)
	@mkdir -p $(OUT_DIR)
	@$(JSONNET_BIN) -J vendor -m $(OUT_DIR) lib/dashboards.jsonnet
	@touch $@

$(METRICS_BIN): scripts/metrics/*.go scripts/go.mod scripts/go.sum | $(BIN_DIR)
	@cd scripts && go build -o $(METRICS_BIN) ./metrics

$(LGTM_CHECK_BIN): scripts/lgtm-check/*.go scripts/go.mod scripts/go.sum | $(BIN_DIR)
	@cd scripts && go build -o $(LGTM_CHECK_BIN) ./lgtm-check

$(METRICS_FILE): $(METRICS_BIN) prometheus_alerts.yaml $(ALL_RULES_FILE) $(OUT_DIR)/.dashboards-generated
	@$(METRICS_BIN) \
		-rules prometheus_alerts.yaml \
		-rules $(ALL_RULES_FILE) \
		-dashboards $(OUT_DIR) \
		-output $@

.PHONY: metrics
metrics: $(METRICS_FILE)

.PHONY: lint
lint: jsonnet-lint alerts-lint dashboards-lint vale pint-lint

.PHONY: jsonnet-lint
jsonnet-lint: $(JSONNETLINT_BIN) $(JSONNET_VENDOR)
	@find . -name 'tmp' -prune -o -name 'vendor' -prune -o -name '*.libsonnet' -print -o -name '*.jsonnet' -print | \
		xargs -n 1 -P $(NPROC) -- $(JSONNETLINT_BIN) -J vendor

.PHONY: alerts-lint
alerts-lint: $(PROMTOOL_BIN) prometheus_alerts.yaml $(ALL_RULES_FILE)
	@$(PROMTOOL_BIN) check rules $(ALL_RULES_FILE)
	@$(PROMTOOL_BIN) check rules prometheus_alerts.yaml

$(OUT_DIR)/.lint: $(OUT_DIR)/.dashboards-generated
	@cp .lint $@

.PHONY: dashboards-lint
dashboards-lint: $(GRAFANA_DASHBOARD_LINTER_BIN) $(OUT_DIR)/.lint
	# Replace $$interval:$$resolution var with $$__rate_interval to make dashboard-linter happy.
	@sed -i -e 's/$$interval:$$resolution/$$__rate_interval/g' $(OUT_DIR)/*.json
	@find $(OUT_DIR) -name '*.json' -print0 | xargs -n 1 -P $(NPROC) -0 $(GRAFANA_DASHBOARD_LINTER_BIN) lint --strict

.PHONY: vale
vale: $(VALE_BIN)
	@mkdir -p .vale/styles && \
		$(VALE_BIN) sync && \
		$(VALE_BIN) $(MD_FILES)

.PHONY: pint-lint
pint-lint: prometheus_alerts.yaml $(ALL_RULES_FILE) $(PINT_BIN)
	@# Pint will not exit with a non-zero status code if there are linting issues.
	@output=$$($(PINT_BIN) -n -o -l WARN lint prometheus_alerts.yaml $(ALL_RULES_FILE) 2>&1); \
	if [ -n "$$output" ]; then \
		echo "\n$$output"; \
		exit 1; \
	fi

.PHONY: clean
clean:
	# Remove all files and directories ignored by git.
	git clean -Xfd .

.PHONY: config-test
config-test: $(JSONNET_BIN) $(JSONNET_VENDOR)
	@$(JSONNET_BIN) -J vendor tests/config-test.jsonnet > /dev/null
	@cd scripts && go test ./configtest

.PHONY: test
test: $(PROMTOOL_BIN) config-test dashboards-test prometheus_alerts.yaml $(ALL_RULES_FILE) $(ADDITIONAL_GROUPING_RULES) $(ADDITIONAL_GROUPING_ALERTS)
	@cd scripts && go test ./metrics
	@$(PROMTOOL_BIN) test rules tests/*.yaml

.PHONY: dashboards-test
dashboards-test: $(JSONNET_BIN) $(PROMTOOL_BIN)
	@tmp=$$(mktemp -d) && \
		trap 'rm -rf "$$tmp"' EXIT && \
		for f in tests/dashboards/*-test.jsonnet; do \
			$(JSONNET_BIN) -S "$$f" > "$$tmp/$$(basename "$$f" .jsonnet).yaml" || exit 1; \
		done && \
		$(PROMTOOL_BIN) test rules "$$tmp"/*.yaml

$(BIN_DIR):
	mkdir -p $(BIN_DIR)

.PHONY: build-tools
build-tools: $(BIN_DIR)
	@echo Installing tools from scripts/tools.go
	@cd scripts && go list -e -mod=mod -tags tools -f '{{ range .Imports }}{{ printf "%s\n" .}}{{end}}' ./ | xargs -t -P $(NPROC) -I % go build -mod=mod -o $(BIN_DIR) %

$(TOOLING): $(BIN_DIR)
	@$(MAKE) build-tools

# dashboard-linter is distributed as a prebuilt binary; building from source is
# unsupported upstream because its go.mod uses a `replace` directive.
DASHBOARD_LINTER_OS = $(shell uname -s | tr '[:upper:]' '[:lower:]')
DASHBOARD_LINTER_ARCH = $(shell uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
DASHBOARD_LINTER_ARCHIVE = dashboard-linter_$(GRAFANA_DASHBOARD_LINTER_VERSION:v%=%)_$(DASHBOARD_LINTER_OS)_$(DASHBOARD_LINTER_ARCH).tar.gz
DASHBOARD_LINTER_URL = https://github.com/grafana/dashboard-linter/releases/download/$(GRAFANA_DASHBOARD_LINTER_VERSION)/$(DASHBOARD_LINTER_ARCHIVE)

$(GRAFANA_DASHBOARD_LINTER_BIN): | $(BIN_DIR)
	@echo "Downloading dashboard-linter $(GRAFANA_DASHBOARD_LINTER_VERSION) ($(DASHBOARD_LINTER_OS)/$(DASHBOARD_LINTER_ARCH))"
	@tmp=$$(mktemp -d) && \
		curl -sSfL "$(DASHBOARD_LINTER_URL)" -o "$$tmp/$(DASHBOARD_LINTER_ARCHIVE)" && \
		curl -sSfL "https://github.com/grafana/dashboard-linter/releases/download/$(GRAFANA_DASHBOARD_LINTER_VERSION)/checksums.txt" -o "$$tmp/checksums.txt" && \
		(cd "$$tmp" && grep "  $(DASHBOARD_LINTER_ARCHIVE)$$" checksums.txt | shasum -a 256 -c -) && \
		tar -xzf "$$tmp/$(DASHBOARD_LINTER_ARCHIVE)" -C "$(BIN_DIR)" dashboard-linter && \
		rm -rf "$$tmp"

########################################
# "check-with-upstream" workflow checks.
########################################

check-selectors-ksm:
	@./scripts/check-selectors-ksm.sh
