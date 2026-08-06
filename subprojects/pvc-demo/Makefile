SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config

.PHONY: help up verify down test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-8s\033[0m %s\n",$$1,$$2}'

up: ## Create the namespace, PVC (local-path), and keeper pod
	@kubectl apply -f manifests/demo.yaml
	@kubectl -n pvc-demo rollout status deploy/keeper --timeout=120s

verify: ## Bind a PVC, write a marker, restart the pod, and read it back
	@scripts/verify.sh

down: ## Remove the demo (keeps nothing — local-path is node-local)
	@kubectl delete -f manifests/demo.yaml --ignore-not-found

test: ## Unit tests (JUnit XML -> reports/testing)
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats

clean: ## Remove reports
	@rm -rf reports
