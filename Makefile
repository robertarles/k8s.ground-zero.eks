SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

# Repo-local kubeconfig — never touch ~/.kube/config.
export KUBECONFIG := $(CURDIR)/.kube/config

# Substrate pins live in cluster/floci.env (image digests, region, ports).
include cluster/floci.env
export

REPORTS      := reports
TEST_REPORTS := $(REPORTS)/testing
COV_REPORTS  := $(REPORTS)/coverage

.PHONY: help deps deps-dev aws-env aws-profile preflight floci-up floci-down audit-binds \
        cluster-up cluster-down cluster-recreate kubeconfig kubeconfig-merge status info \
        backup restore pf-protect pf-unprotect pf-protect-persist test coverage reports-index clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-18s\033[0m %s\n",$$1,$$2}'

deps: ## Check for and install runtime deps to run the lab (docker, docker-compose, aws, kubectl, floci image) — asks before each install
	@scripts/deps.sh

deps-dev: ## Install dev-only dependencies (bats, kcov) via Homebrew — not required to run the lab
	@command -v bats >/dev/null || brew install bats-core
	@command -v kcov >/dev/null || brew install kcov

aws-env: aws-profile ## Print shell exports AND persist the 'groundzero' AWS profile (non-shell tools use the profile; eval "$$(make aws-env)" for this shell)
	@echo "export AWS_ENDPOINT_URL=http://$(FLOCI_BIND):$(FLOCI_PORT)"
	@echo "export AWS_DEFAULT_REGION=$(AWS_DEFAULT_REGION)"
	@echo "export AWS_ACCESS_KEY_ID=$(AWS_ACCESS_KEY_ID)"
	@echo "export AWS_SECRET_ACCESS_KEY=$(AWS_SECRET_ACCESS_KEY)"
	@# Also point kubectl at the repo-local kubeconfig — otherwise kubectl falls
	@# back to ~/.kube/config, which has no context for this cluster.
	@echo "export KUBECONFIG=$(KUBECONFIG)"

aws-profile: ## Configure a local ~/.aws 'groundzero' profile for Floci (never touches other profiles)
	@scripts/aws-profile.sh

preflight: ## Verify docker (Colima), aws/kubectl/jq, and Floci reachability
	@scripts/preflight.sh

floci-up: ## Start Floci from the pinned, loopback-only compose (idempotent)
	@scripts/floci-up.sh

floci-down: ## Stop Floci (keeps state; 'make floci-down ARGS=--purge' drops it)
	@scripts/floci-down.sh $(ARGS)

audit-binds: ## Fail-closed exposure guard: refuse any 0.0.0.0 bind on lab resources
	@scripts/audit-binds.sh

cluster-up: floci-up ## Bring up Floci + the emulated EKS cluster + kubeconfig (idempotent)
	@scripts/floci-up.sh
	@scripts/preflight.sh
	@scripts/cluster-up.sh
	@scripts/kubeconfig.sh
	@kubectl wait --for=condition=Ready nodes --all --timeout=120s
	@$(MAKE) --no-print-directory status
	@# Fail-closed exposure gate. Floci's child containers (k3s API, ECR) always
	@# publish 0.0.0.0, so this exits nonzero unless the exposure is acknowledged
	@# (ALLOW_EXPOSED=1) or mitigated at the firewall ('make pf-protect').
	@echo "== exposure check =="
	@scripts/audit-binds.sh

cluster-down: ## Delete the emulated EKS cluster and the repo-local kubeconfig
	@scripts/cluster-down.sh

cluster-recreate: ## Delete then recreate the cluster from scratch
	@$(MAKE) --no-print-directory cluster-down
	@$(MAKE) --no-print-directory cluster-up

kubeconfig: ## (Re)write ./.kube/config for the emulated EKS cluster
	@scripts/kubeconfig.sh

kubeconfig-merge: ## Print this lab merged with ~/.kube/config (read-only preview -- prints only, never writes)
	@KUBECONFIG="$$HOME/.kube/config:$(KUBECONFIG)" kubectl config view --merge --flatten
	@echo "# ^ preview only -- nothing was written to disk." >&2
	@echo "# To actually use this merged view:" >&2
	@echo "#   - point a GUI app (Lens, VS Code, etc.) at a file containing the above, or" >&2
	@echo "#   - make it your default: BACK UP FIRST, then" >&2
	@echo "#       cp ~/.kube/config ~/.kube/config.bak.\$$(date +%s) && make kubeconfig-merge > ~/.kube/config" >&2
	@echo "# Re-run after 'make cluster-recreate' -- this cluster's cert/endpoint can change." >&2

status: ## Show cluster nodes and info (warns if k3s image is unpinned)
	@kubectl get nodes -o wide || true
	@echo
	@docker ps --format '{{.Names}}\t{{.Image}}' | grep -q 'rancher/k3s:latest' \
		&& echo "WARN: k3s runs rancher/k3s:latest (unpinned — see cluster/floci.env)" || true

info: ## Print connection info (URLs, ports, credentials) for every subproject/cluster-infra module that has any
	@for d in subprojects/*/ cluster-infra/*/; do \
		name="$$(basename "$$d")"; \
		if [ -f "$$d/Makefile" ] && grep -qE '^info:' "$$d/Makefile"; then \
			echo "== $$name =="; \
			$(MAKE) --no-print-directory -C "$$d" info; \
			echo; \
		fi; \
	done

backup: ## Back up the k3s data volume to the host persistence root
	@scripts/backup.sh

restore: ## Restore the k3s data volume from a host backup (cluster must be down)
	@scripts/restore.sh

pf-protect: ## Install a macOS pf backstop blocking lab ports on non-loopback ifaces (sudo)
	@scripts/pf-protect.sh

pf-unprotect: ## Remove the macOS pf backstop (sudo)
	@scripts/pf-protect.sh --remove

pf-protect-persist: ## One-time (sudo): reapply pf-protect on every boot, no sudo needed again ('make pf-protect-persist ARGS=--remove' to undo)
	@scripts/pf-protect-persist.sh $(ARGS)

test: ## Run unit + live smoke tests (JUnit XML -> reports/testing)
	@mkdir -p $(TEST_REPORTS)
	@# cluster.bats skips its live cases gracefully when no cluster is up.
	@bats --report-formatter junit --output $(TEST_REPORTS) test/lib.bats test/cluster.bats

coverage: ## Unit-test scripts/lib.sh under kcov (lcov -> reports/coverage), fail < 90%
	@scripts/coverage.sh

reports-index: ## Generate reports/index.html linking test + coverage reports
	@scripts/reports-index.sh

clean: ## Remove generated reports
	@rm -rf $(REPORTS)
