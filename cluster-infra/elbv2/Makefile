SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT := $(abspath $(CURDIR)/../..)
export KUBECONFIG := $(ROOT)/.kube/config

.PHONY: help demo-up apply verify demo status routes info down demo-down test clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-11s\033[0m %s\n",$$1,$$2}'

demo-up: ## Deploy the two demo backends (whoami-a, whoami-b)
	@kubectl apply -f manifests/demo.yaml
	@kubectl -n elbv2-demo rollout status deploy/whoami-a --timeout=120s
	@kubectl -n elbv2-demo rollout status deploy/whoami-b --timeout=120s

apply: ## Reconcile routes.conf -> ALB + target groups + listener/rules (runs audit-binds)
	@scripts/apply.sh

verify: ## Wait for healthy targets and curl the ALB to prove path routing
	@scripts/verify.sh

demo: demo-up apply verify ## Full demo: backends -> reconcile -> verified curl through the ALB

status: ## Show ALB, listeners, target health, managed services
	@scripts/status.sh

routes: ## Print the effective routes (this subproject + sibling fragments)
	@source scripts/lib.sh && route_sources "$(ROOT)" | while read -r f; do [ -f "$$f" ] && cat "$$f"; done | (source scripts/lib.sh; routes_clean)

info: ## Print every currently-defined route as a full URL (all subprojects' ALB exposures)
	@source scripts/lib.sh && route_sources "$(ROOT)" | while read -r f; do [ -f "$$f" ] && cat "$$f"; done | (source scripts/lib.sh; routes_clean) \
		| awk '{path=($$6==""?"/":$$6); printf "%-24s http://127.0.0.1:%s%s  (-> %s/%s:%s)\n", $$1, $$2, path, $$3, $$4, $$5}'

down: ## Remove the ALB, target groups, and managed services
	@scripts/down.sh

demo-down: ## Remove the demo backends
	@kubectl delete -f manifests/demo.yaml --ignore-not-found

test: ## Unit tests (JUnit XML -> reports/testing)
	@mkdir -p reports/testing
	@bats --report-formatter junit --output reports/testing test/lib.bats

clean: ## Remove reports
	@rm -rf reports
