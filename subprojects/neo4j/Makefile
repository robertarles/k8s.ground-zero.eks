SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config
TF := terraform -chdir=$(CURDIR)
# Raft topology -- read from servers.yaml (git-watched by ArgoCD's
# ApplicationSet), not hardcoded here. Add/remove a core by editing that
# file, not this Makefile.
SERVERS := $(shell sed -n 's/^- server: *//p' $(CURDIR)/servers.yaml)

.PHONY: help deps init up down destroy expose open info verify status forward unforward backup recover sync test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-9s\033[0m %s\n",$$1,$$2}'

deps: ## Install dev dependencies (terraform) via Homebrew
	@command -v terraform >/dev/null || brew install terraform

init: ## terraform init (idempotent; run automatically by 'up')
	@scripts/lab/preflight.sh
	@$(TF) init -input=false

up: init ## Apply the ArgoCD ApplicationSet (idempotent), wait for ArgoCD to generate+sync Applications and raft formation
	@$(TF) apply -auto-approve
	@echo "waiting for the ApplicationSet to generate Applications for: $(SERVERS)"
	@for s in $(SERVERS); do \
		for i in $$(seq 1 30); do kubectl -n argocd get application heimdall-$$s >/dev/null 2>&1 && break; sleep 2; done; \
		kubectl -n argocd get application heimdall-$$s >/dev/null 2>&1 || { echo "heimdall-$$s never appeared -- check 'kubectl -n argocd get applicationset heimdall-neo4j -o yaml'" >&2; exit 1; }; \
	done
	@echo "waiting for ArgoCD to sync all Applications..."
	@for s in $(SERVERS); do \
		kubectl -n argocd wait --for=jsonpath='{.status.sync.status}'=Synced application/heimdall-$$s --timeout=120s; \
	done
	@echo "waiting for all cores to become Ready (raft formation)..."
	@for s in $(SERVERS); do \
		kubectl -n neo4j-heimdall rollout status statefulset/$$s --timeout=600s; \
	done
	@echo "neo4j-heimdall cluster up ($(words $(SERVERS))/$(words $(SERVERS)) cores), ArgoCD-reconciled."
	@scripts/lab/forward.sh --daemon

down: ## Remove the workload via ArgoCD cascade-delete but KEEP data/backups PVCs
	@scripts/lab/forward.sh --stop || true
	@$(TF) destroy -auto-approve -target='kubectl_manifest.argocd_applicationset'
	@$(MAKE) --no-print-directory expose || true

destroy: ## Delete everything Terraform manages, including the namespace and its data (irreversible)
	@scripts/lab/forward.sh --stop || true
	@$(TF) destroy -auto-approve

status: ## Show all cores' pods/svc/statefulset/PVCs, ArgoCD ApplicationSet+Application status, terraform state, and the background port-forward
	@kubectl -n neo4j-heimdall get pods,svc,statefulset,pvc -o wide 2>/dev/null || true
	@echo; kubectl -n argocd get applicationset heimdall-neo4j 2>/dev/null || true
	@echo; kubectl -n argocd get application -l app.kubernetes.io/part-of=neo4j-heimdall -o wide 2>/dev/null || true
	@echo; $(TF) state list 2>/dev/null || true
	@echo; if [ -f .state/forward.pid ] && kill -0 "$$(cat .state/forward.pid)" 2>/dev/null; then \
		echo "background port-forward: running (pid $$(cat .state/forward.pid)) -- http://127.0.0.1:7474/browser/  bolt://127.0.0.1:7687"; \
	else \
		echo "background port-forward: not running -- 'make up' starts it, or run 'scripts/lab/forward.sh --daemon'"; \
	fi

# --- Lab-only targets below ---------------------------------------------
# Everything from here down is Floci-lab operational tooling (scripts/lab/):
# ALB exposure (no real Ingress/ALB controller in Floci), laptop-driven
# backup/recover, and the self-heal test harness. None of this travels with
# the reusable neo4j content (values/*.yaml, chart reference, servers.yaml
# topology, ApplicationSet template) into a real dev/prod deployment — see
# k8s.ground-zero.eks-6btr and k8s.ground-zero.eks-2f2l.

expose: ## [lab-only, optional] (Re)reconcile the ELBv2 so the neo4j HTTP browser (neo4j-server-1) is also on the ALB
	@$(MAKE) --no-print-directory -C ../../cluster-infra/elbv2 apply

open: ## [lab-only] Open the neo4j browser (localhost, forwarded by 'make up') in the default browser
	@scripts/lab/open.sh

info: ## [lab-only] Print connection info -- URLs + default login (no browser)
	@scripts/lab/info.sh

verify: ## [lab-only] up -> replicate -> kill-one-core self-heal -> down/up -> assert no data loss
	@scripts/lab/verify.sh

forward: ## [lab-only] Port-forward 7474 (browser) + 7687 (bolt) to the seed core (foreground; 'make up' already does this in the background)
	@scripts/lab/forward.sh

unforward: ## [lab-only] Stop the background port-forward started by 'make up', without tearing down the cluster
	@scripts/lab/forward.sh --stop

backup: ## [lab-only] Online backup of the 'neo4j' database, copied to the host (survives destroy)
	@scripts/lab/backup.sh

recover: ## [lab-only] DR runbook: rebuild 'neo4j' on a fresh cluster from the latest host backup
	@scripts/lab/recover.sh $(ARGS)

sync: ## Force ArgoCD to re-check git now instead of waiting for its poll interval: make sync ARGS="neo4j-server-1"
	@for s in $(if $(ARGS),$(ARGS),$(SERVERS)); do \
		kubectl -n argocd annotate application heimdall-$$s argocd.argoproj.io/refresh=hard --overwrite; \
	done

test: ## Unit tests (JUnit XML -> reports/testing) + terraform fmt/validate
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lab/lib.bats
	@terraform fmt -check -recursive .
	@$(TF) validate

clean: ## Remove reports
	@rm -rf reports
