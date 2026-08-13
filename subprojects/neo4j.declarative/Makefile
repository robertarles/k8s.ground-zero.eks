SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config
TF := terraform -chdir=$(CURDIR)
SERVERS := server-1 server-2 server-3

.PHONY: help deps init up down destroy expose verify status forward backup recover sync test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-9s\033[0m %s\n",$$1,$$2}'

deps: ## Install dev dependencies (terraform) via Homebrew
	@command -v terraform >/dev/null || brew install terraform

init: ## terraform init (idempotent; run automatically by 'up')
	@scripts/preflight.sh
	@$(TF) init -input=false

up: init ## Apply the ArgoCD Application objects (idempotent), wait for ArgoCD sync + raft formation
	@$(TF) apply -auto-approve
	@echo "waiting for ArgoCD to sync all 3 Applications..."
	@for s in $(SERVERS); do \
		kubectl -n argocd wait --for=jsonpath='{.status.sync.status}'=Synced application/neo4j-declarative-$$s --timeout=120s; \
	done
	@echo "waiting for all 3 cores to become Ready (raft formation)..."
	@for s in $(SERVERS); do \
		kubectl -n neo4j-declarative rollout status statefulset/$$s --timeout=600s; \
	done
	@echo "neo4j declarative cluster up (3/3 cores), ArgoCD-reconciled."
	@echo "expose the HTTP browser via the ALB: 'make expose'  (Bolt: 'make forward')"

down: ## Remove the workload via ArgoCD cascade-delete but KEEP data/backups PVCs
	@kubectl -n argocd delete application $(SERVERS:%=neo4j-declarative-%) --wait=true --ignore-not-found
	@$(MAKE) --no-print-directory expose || true

destroy: ## Delete everything Terraform manages, including the namespace and its data (irreversible)
	@$(TF) destroy -auto-approve

expose: ## (Re)reconcile the ELBv2 so the neo4j HTTP browser (server-1) is on the ALB
	@$(MAKE) --no-print-directory -C ../elbv2 apply

verify: ## up -> replicate -> kill-one-core self-heal -> down/up -> assert no data loss
	@scripts/verify.sh

status: ## Show all 3 cores' pods/svc/statefulset/PVCs, ArgoCD Application sync status, and terraform state
	@kubectl -n neo4j-declarative get pods,svc,statefulset,pvc -o wide 2>/dev/null || true
	@echo; kubectl -n argocd get application -l app.kubernetes.io/part-of=neo4j-declarative -o wide 2>/dev/null || true
	@echo; $(TF) state list 2>/dev/null || true

forward: ## Port-forward 7474 (browser) + 7687 (bolt) to the seed core (foreground)
	@scripts/forward.sh

backup: ## Online backup of the 'neo4j' database, copied to the host (survives destroy)
	@scripts/backup.sh

recover: ## DR runbook: rebuild 'neo4j' on a fresh cluster from the latest host backup
	@scripts/recover.sh $(ARGS)

sync: ## Force ArgoCD to re-check git now instead of waiting for its poll interval: make sync ARGS="server-1"
	@for s in $(if $(ARGS),$(ARGS),$(SERVERS)); do \
		kubectl -n argocd annotate application neo4j-declarative-$$s argocd.argoproj.io/refresh=hard --overwrite; \
	done

test: ## Unit tests (JUnit XML -> reports/testing) + terraform fmt/validate
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats
	@terraform fmt -check -recursive .
	@$(TF) validate

clean: ## Remove reports
	@rm -rf reports
