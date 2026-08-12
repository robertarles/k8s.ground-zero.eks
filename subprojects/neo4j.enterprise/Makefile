SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config

.PHONY: help deps up down destroy expose verify status forward backup recover test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-9s\033[0m %s\n",$$1,$$2}'

deps: ## Install dev dependencies (helm) via Homebrew
	@command -v helm >/dev/null || brew install helm

up: ## Deploy the 3-core Neo4j Enterprise raft (idempotent); data persists per-core PVCs
	@scripts/up.sh

down: ## Remove the workload but KEEP data/backups PVCs (down && up preserves the graph)
	@scripts/down.sh
	@$(MAKE) --no-print-directory expose || true

destroy: ## Delete the namespace and its data (irreversible) — 'make backup' first if needed
	@scripts/destroy.sh

expose: ## (Re)reconcile the ELBv2 so the neo4j HTTP browser (server-1) is on the ALB
	@$(MAKE) --no-print-directory -C ../elbv2 apply

verify: ## up -> replicate -> kill-one-core self-heal -> down/up -> assert no data loss
	@scripts/verify.sh

status: ## Show all 3 cores' pods, services, statefulsets, PVCs and helm releases
	@kubectl -n neo4j-enterprise get pods,svc,statefulset,pvc -o wide 2>/dev/null || true
	@echo; helm list -n neo4j-enterprise 2>/dev/null || true

forward: ## Port-forward 7474 (browser) + 7687 (bolt) to the seed core (foreground)
	@scripts/forward.sh

backup: ## Online backup of the 'neo4j' database, copied to the host (survives destroy)
	@scripts/backup.sh

recover: ## DR runbook: rebuild 'neo4j' on a fresh cluster from the latest host backup
	@scripts/recover.sh $(ARGS)

test: ## Unit tests (JUnit XML -> reports/testing)
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats

clean: ## Remove reports
	@rm -rf reports
