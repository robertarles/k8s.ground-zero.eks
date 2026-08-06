SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config

# Overridable knobs.
REPO  ?= notes-graph
TAG   ?= dev
NS    ?= ecr-demo
IMAGE ?= busybox:1.36
export REPO TAG NS IMAGE

.PHONY: help repo push verify demo ls down trust test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-12s\033[0m %s\n",$$1,$$2}'

repo: ## Create the ECR repository (idempotent)
	@scripts/repo.sh

push: ## Log in and push $(IMAGE) as $(REPO):$(TAG)
	@scripts/push.sh

verify: ## Pull the AWS-native ECR ref in-cluster and assert digest match
	@scripts/verify.sh

demo: repo push verify ## Full round-trip: repo -> push -> in-cluster pull + digest check

ls: ## List images in the repository (registry catalog)
	@curl -s "http://localhost:$${ECR_PORT:-5100}/v2/$(REPO)/tags/list" || true
	@echo

down: ## Delete the verify pod/namespace and the ECR repository
	@scripts/down.sh

trust: ## (optional, disruptive) allow host Docker to push to the ECR DNS host
	@scripts/trust.sh

test: ## Unit tests (JUnit XML -> reports/testing)
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats

clean: ## Remove build artifacts and reports
	@rm -rf .build reports
