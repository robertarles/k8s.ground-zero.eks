SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config
TF := terraform -chdir=$(CURDIR)

.PHONY: help deps init up down destroy bootstrap-repo expose open forward creds status test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-15s\033[0m %s\n",$$1,$$2}'

deps: ## Install dev dependencies (terraform, helm) via Homebrew
	@command -v terraform >/dev/null || brew install terraform
	@command -v helm >/dev/null || brew install helm

init: ## terraform init (idempotent; run automatically by 'up')
	@scripts/preflight.sh
	@$(TF) init -input=false

up: init ## Install Gitea + ArgoCD (idempotent), wait for both rollouts
	@$(TF) apply -auto-approve
	@kubectl -n git-server rollout status deploy/gitea --timeout=180s
	@kubectl -n argocd rollout status deploy/argocd-server --timeout=180s
	@kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=180s
	@kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=180s
	@echo "gitops controllers up. Next: 'make expose' then 'make bootstrap-repo' (or 'make open' for the ArgoCD UI)."

down: ## Remove Gitea + ArgoCD (keeps their namespaces/PVCs)
	@$(TF) destroy -auto-approve -target='helm_release.gitea' -target='helm_release.argocd'

destroy: ## Full teardown: Gitea + ArgoCD + their namespaces/PVCs (irreversible for Gitea's repo data)
	@$(TF) destroy -auto-approve

bootstrap-repo: ## ONE-TIME: add a git remote to this monorepo checkout, first push (repo auto-created)
	@scripts/bootstrap-repo.sh

expose: ## (Re)reconcile the ELBv2 so Gitea + the ArgoCD UI are on the ALB
	@$(MAKE) --no-print-directory -C ../elbv2 apply

open: ## Open the ArgoCD UI (ALB) in the default browser; prints prereqs if unreachable
	@scripts/open.sh

forward: ## Port-forward the ArgoCD UI to localhost:8085 (foreground), print the initial admin password
	@scripts/forward.sh

creds: ## Print the ArgoCD UI URL(s) + admin login (no browser, no port-forward)
	@scripts/creds.sh

status: ## Show gitea/argocd pods, services, and ArgoCD Application sync status
	@scripts/status.sh

test: ## Unit tests (JUnit XML -> reports/testing) + terraform fmt/validate
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats
	@terraform fmt -check -recursive .
	@$(TF) validate

clean: ## Remove reports
	@rm -rf reports
