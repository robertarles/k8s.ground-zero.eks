SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config

.PHONY: help up down destroy expose verify status forward info test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-9s\033[0m %s\n",$$1,$$2}'

up: ## Deploy neo4j (idempotent); data persists in the local-path PVC
	@scripts/up.sh

down: ## Remove the workload but KEEP the PVC/data (down && up preserves data)
	@scripts/down.sh
	@$(MAKE) --no-print-directory expose || true

destroy: ## Delete the namespace and its data (irreversible)
	@kubectl delete namespace notes-graph --ignore-not-found

expose: ## (Re)reconcile the ELBv2 so the neo4j HTTP browser is on the ALB
	@$(MAKE) --no-print-directory -C ../../cluster-infra/elbv2 apply

verify: ## up -> write marker -> down/up -> assert data survived; check ALB
	@scripts/verify.sh

status: ## Show neo4j pods, service, PVC
	@kubectl -n notes-graph get pods,svc,statefulset,pvc -o wide 2>/dev/null || true

forward: ## Port-forward 7474 (browser) + 7687 (bolt) to localhost (foreground)
	@scripts/forward.sh

info: ## Print connection info -- URLs + default login (no browser, no port-forward)
	@scripts/info.sh

test: ## Unit tests (JUnit XML -> reports/testing)
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats

clean: ## Remove reports
	@rm -rf reports
