# Parameters
BATS_FORMATTER ?= pretty

# Executables
DOCKER = docker
DOCKER_COMPOSE = docker compose

# Docker helpers
RUN_BUN = $(DOCKER_COMPOSE) run --rm bun
RUN_BUN_SH = $(DOCKER_COMPOSE) run --rm --entrypoint sh bun -lc
EXEC_BUN = $(DOCKER_COMPOSE) exec -T bun
BUN = $(RUN_BUN) bun
BUN_RUN = $(BUN) run
BUN_X = $(BUN) x

# rust-code-analysis metrics gate
RCA_VERSION = 0.0.25
RCA_SCOPE = src/
RCA_EXCLUDES = **/node_modules/** **/dist/** **/build/**
METRICS_POLICY_PATH = config/metrics-policy.json

# Mutation testing shards: CI fans test-mutation-shard out into MUTATION_SHARD_TOTAL
# parallel jobs, then merge-mutation-reports re-enforces the real break gate once
# over the union of every shard. See stryker.shard.config.mjs and
# scripts/ci/merge-mutation-reports.ts.
MUTATION_SHARD_TOTAL ?= 1
MUTATION_SHARD_INDEX ?= 0
MUTATION_REPORTS_DIR = reports/mutation

GITLEAKS_IMAGE = ghcr.io/gitleaks/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f
SECRETS_SCANNER = scripts/ci/scan-secrets.sh
SECRETS_LOG_OPTS ?=

TRIVY_IMAGE = aquasec/trivy:0.74.0@sha256:62b1e65e8869bc4b4c6aa4fa2b21595256c7c2f6018a9d9ad61caf87187c1969
TRIVY_CACHE_DIR ?= $(CURDIR)/.trivy-cache
TRIVY_SEVERITY = HIGH,CRITICAL
TRIVY_REPORT_DIR = reports/trivy
TRIVY_ENV = TRIVY_IMAGE="$(TRIVY_IMAGE)" TRIVY_CACHE_DIR="$(TRIVY_CACHE_DIR)" TRIVY_SEVERITY="$(TRIVY_SEVERITY)" TRIVY_REPORT_DIR="$(TRIVY_REPORT_DIR)"
VULNERABILITY_SCANNER = scripts/ci/scan-vulnerabilities.sh
DEPENDENCY_AUDIT_REPORTER = scripts/ci/report-dependency-audit.sh

# Release packaging. The tarball is written outside build/ on purpose: `files`
# publishes build/, so packing into it would fold the previous release's archive
# into the next one.
PACKAGE_DIR = dist
PACKAGE_VERIFIER = scripts/ci/verify-package-tarball.sh
LICENSE_CHECKER = scripts/ci/check-licenses.ts

# Release signing (S20.1). cosign runs on the host: scripts/ci/install-cosign.sh installs the pin.
RELEASE_DIR ?= $(PACKAGE_DIR)

# Shared Renovate preset for crm and website (S20.3).
RENOVATE_IMAGE = renovate/renovate:45.23.2@sha256:160dba96ab1334b6834bdcb33bea918178b358633d8e127a1aa03c3872640a80
RENOVATE_PRESET = .github/renovate/ui-toolkit-consumer.json

# Aggregate gate sets: the local definition of the merge bar. `ci` is the fast
# pre-push set, `verify` is everything a merge requires. The pull-request workflows
# invoke these same gate targets directly rather than calling ci/verify, so
# tests/bats/aggregate_gate_targets.bats holds the two definitions together: it
# fails when a workflow runs a gate `verify` cannot reach.
CI_GATES = lint build test-unit test-integration test-bats
VERIFY_EXTRA_GATES = test-mutation test-e2e test-visual test-storybook test-memory-leak lighthouse-desktop lighthouse-mobile \
	lint-secrets scan-secrets-history lint-vulns scan-image-bun scan-image-playwright scan-image-rca test-a11y \
	package lint-licenses test-release-signing validate-renovate-preset
VERIFY_GATES = $(CI_GATES) $(VERIFY_EXTRA_GATES)
GATE_SET_NAME = gates
GATE_SET =
MAKE_GATE = $(MAKE) --no-print-directory

# Misc
.DEFAULT_GOAL = help
.RECIPEPREFIX +=
.PHONY: help build package lint lint-next lint-tsc lint-md format-check lint-test-structure git-hooks-install \
	storybook-start storybook-build generate-ts-doc test-e2e test-e2e-local \
	test-unit test-integration copy-coverage test-mutation test-memory-leak test-visual test-visual-update \
	test-storybook test-a11y \
	lighthouse-desktop lighthouse-mobile copy-lighthouse-reports copy-storybook-static load-storybook-static \
	install update playwright-install test-bats \
	up down sh ps logs new-logs start start-bun stop load-tests run-storybook-playwright \
	lint-dep-ranges lint-peer-ranges lint-unused-deps lint-i18n-keys lint-release-version lint-deps lint-metrics lint-metrics-run lint-ci-paths \
	test-mutation-shard copy-mutation-report stage-mutation-reports merge-mutation-reports \
	ci verify run-gates lint-secrets scan-secrets-history \
	lint-vulns scan-image-bun scan-image-playwright scan-image-rca report-dependency-audit lint-licenses \
	sign-release verify-release test-release-signing lint-not-deployable lint-renovate-preset validate-renovate-preset

PLAYWRIGHT_TEST_ARGS =
PLAYWRIGHT_RUN_FLAGS =
# Command the shared helper runs against the booted Storybook. Playwright specs are
# the default; `test-storybook` swaps in the Storybook interaction-suite gate.
PLAYWRIGHT_RUN_CMD ?= bun x playwright test

run-storybook-playwright:
	@test -n "$(PLAYWRIGHT_TEST_TARGET)"
	@set -eu; \
		$(DOCKER_COMPOSE) build playwright; \
		$(DOCKER_COMPOSE) rm -sf storybook >/dev/null 2>&1 || true; \
		$(DOCKER_COMPOSE) up -d --build storybook; \
		trap "$(DOCKER_COMPOSE) rm -sf storybook >/dev/null 2>&1 || true" EXIT; \
		if ! $(DOCKER_COMPOSE) run --rm playwright sh -lc "bun x wait-on --timeout 360000 http-get://storybook:6006/iframe.html"; then \
			$(DOCKER_COMPOSE) logs storybook; \
			exit 1; \
		fi; \
		$(DOCKER_COMPOSE) run --rm $(PLAYWRIGHT_RUN_FLAGS) playwright $(PLAYWRIGHT_RUN_CMD) $(PLAYWRIGHT_TEST_TARGET) $(PLAYWRIGHT_TEST_ARGS)

help:
	@printf "\033[33mUsage:\033[0m\n  make [target] [arg=\"val\"...]\n\n\033[33mTargets:\033[0m\n"
	@grep -E '^[-a-zA-Z0-9_\.\/]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[32m%-20s\033[0m %s\n", $$1, $$2}'

ci: ## Run the fast pre-push gate set: lint, build, unit, integration, and Bats.
	@$(MAKE) --no-print-directory run-gates GATE_SET_NAME=ci GATE_SET="$(CI_GATES)"

verify: ## Run every gate a merge requires: make ci plus mutation, e2e, visual, memory-leak, and Lighthouse.
	@$(MAKE) --no-print-directory run-gates GATE_SET_NAME=verify GATE_SET="$(VERIFY_GATES)"

run-gates: ## Run each target in GATE_SET in order, then print a gate summary (used by ci and verify).
	@test -n "$(GATE_SET)" || { echo "run-gates needs a non-empty GATE_SET; run 'make ci' or 'make verify'" >&2; exit 1; }
	@name="$(GATE_SET_NAME)"; \
		failed=""; \
		summary=""; \
		for gate in $(GATE_SET); do \
			if [ -n "$$failed" ]; then \
				summary="$$summary$$gate\tskipped\n"; \
				continue; \
			fi; \
			printf '==> %s: make %s\n' "$$name" "$$gate"; \
			if $(MAKE_GATE) $$gate; then \
				summary="$$summary$$gate\tpass\n"; \
			else \
				summary="$$summary$$gate\tFAIL\n"; \
				failed="$$gate"; \
			fi; \
		done; \
		printf '\n%s gate summary\n' "$$name"; \
		printf '%b' "$$summary" | awk -F'\t' '{ printf "  %-20s %s\n", $$1, $$2 }'; \
		if [ -n "$$failed" ]; then \
			printf '\n%s FAILED at gate: %s\n' "$$name" "$$failed" >&2; \
			exit 1; \
		fi; \
		printf '\n%s PASSED: every gate is green\n' "$$name"

build: ## Build the project inside the docker container.
	$(RUN_BUN) node ./build.config.mjs

lint: lint-next lint-tsc lint-md format-check lint-dep-ranges lint-peer-ranges lint-unused-deps lint-i18n-keys lint-test-structure lint-release-version lint-deps lint-metrics lint-ci-paths lint-not-deployable lint-renovate-preset ## Run all linters inside the docker container.

lint-next: ## Run ESLint inside the docker container.
	@$(RUN_BUN_SH) '\
		set -e; \
		targets=""; \
		for dir in src scripts tests; do \
			if [ ! -d "$$dir" ]; then \
				echo "Expected lint directory $$dir is missing; refusing to report a vacuous pass."; \
				exit 1; \
			fi; \
			targets="$$targets $$dir"; \
		done; \
		files=$$(find $$targets -type f \( -name "*.js" -o -name "*.jsx" -o -name "*.mjs" -o -name "*.ts" -o -name "*.tsx" \)); \
		if [ -z "$$files" ]; then \
			echo "No lint files found under$$targets; refusing to report a vacuous pass."; \
			exit 1; \
		fi; \
		bun x eslint --max-warnings 0 $$files \
	'

lint-tsc: ## Run the TypeScript linter inside the docker container.
	$(BUN_X) tsc --newLine LF

lint-md: ## Run the Markdown linter inside the docker container.
	$(RUN_BUN_SH) 'bun x markdownlint "**/*.md"'

format-check: ## Check Prettier formatting inside the docker container.
	$(BUN_X) prettier . --check

lint-dep-ranges: ## Enforce caret (^) version ranges in package.json inside the docker container.
	$(BUN) scripts/ci/check-dependency-ranges.ts

lint-peer-ranges: ## Fail when a devDependency floor or installed version falls outside its peerDependency range, inside the docker container.
	$(BUN) scripts/ci/check-peer-compatibility.ts

lint-unused-deps: ## Fail on package.json dependencies nothing references, inside the docker container.
	$(BUN) scripts/ci/check-unused-dependencies.ts

lint-i18n-keys: ## Fail on a literal t()/i18nKey in src/ that src/locales/localization.json does not translate, inside the docker container.
	$(BUN) scripts/ci/check-i18n-keys.ts

lint-test-structure: ## Verify every test file lives under the root tests/ tree.
	sh ./scripts/check-test-structure.sh

lint-release-version: ## Verify package.json's version is at least as high as every release tag.
	bash scripts/ci/check-release-version.sh .

lint-ci-paths: ## Verify every repo path referenced by the Makefile and CI workflows exists.
	$(BUN) scripts/ci/check-referenced-paths.ts

lint-not-deployable: ## Fail when the library gains a chart, a platform workflow call or an image push, or Storybook leaves GitHub Pages.
	bash scripts/ci/check-not-deployable.sh .

lint-renovate-preset: ## Fail when the shared bump preset could automerge or offer an unsigned or prerelease version, inside the docker container.
	$(RUN_BUN) bash scripts/ci/check-renovate-preset.sh $(RENOVATE_PRESET)

validate-renovate-preset: ## Validate the shared bump preset with the pinned Renovate image (host-only, Docker).
	$(DOCKER) run --rm -v "$(CURDIR)/$(RENOVATE_PRESET):/preset/preset.json:ro" $(RENOVATE_IMAGE) \
		renovate-config-validator --strict --no-global /preset/preset.json

lint-deps: ## Run dependency-cruiser graph-hygiene gate inside the docker container.
	$(BUN_X) depcruise --config .dependency-cruiser.js src

lint-metrics: ## Run rust-code-analysis complexity gate inside the rca container.
	$(DOCKER_COMPOSE) run --rm rca make lint-metrics-run

lint-metrics-run: ## Evaluate metrics policy (run inside rca container via make lint-metrics).
	export RCA_BIN=/usr/local/bin/rust-code-analysis-cli; \
	export RCA_SCOPE=$(RCA_SCOPE); \
	export RCA_EXCLUDES="$(RCA_EXCLUDES)"; \
	export METRICS_POLICY=$(METRICS_POLICY_PATH); \
	export METRICS_POLICY_SCHEMA=config/metrics-policy.schema.json; \
	sh scripts/lint-metrics.sh

lint-secrets: ## Scan the working tree for committed secrets with gitleaks (host-only, Docker).
	@GITLEAKS_IMAGE="$(GITLEAKS_IMAGE)" SECRETS_MODE=tree bash $(SECRETS_SCANNER)

scan-secrets-history: ## Scan every commit reachable from HEAD (or SECRETS_LOG_OPTS) for secrets with gitleaks (host-only, Docker; needs a full clone).
	@GITLEAKS_IMAGE="$(GITLEAKS_IMAGE)" SECRETS_MODE=history SECRETS_LOG_OPTS="$(SECRETS_LOG_OPTS)" bash $(SECRETS_SCANNER)

lint-vulns: ## Fail on a fixable HIGH/CRITICAL CVE in the production dependency closure of bun.lock (host-only, Docker).
	@$(TRIVY_ENV) SCAN_TARGET=lockfile bash $(VULNERABILITY_SCANNER)

scan-image-bun: ## Build the bun CI image and fail on a fixable HIGH/CRITICAL CVE in its OS packages (host-only, Docker).
	@$(TRIVY_ENV) SCAN_TARGET=image SCAN_SERVICE=bun bash $(VULNERABILITY_SCANNER)

scan-image-playwright: ## Build the Playwright CI image and fail on a fixable HIGH/CRITICAL CVE in its OS packages (host-only, Docker).
	@$(TRIVY_ENV) SCAN_TARGET=image SCAN_SERVICE=playwright bash $(VULNERABILITY_SCANNER)

scan-image-rca: ## Build the rca CI image and fail on a fixable HIGH/CRITICAL CVE in its OS packages (host-only, Docker).
	@$(TRIVY_ENV) SCAN_TARGET=image SCAN_SERVICE=rca bash $(VULNERABILITY_SCANNER)

report-dependency-audit: ## Report every fixable HIGH/CRITICAL CVE in the full lockfile, dev tooling included, to one tracking issue (host-only, Docker; needs gh).
	@$(TRIVY_ENV) bash $(DEPENDENCY_AUDIT_REPORTER)

# Host-side on purpose: the bun image bakes the repo without .git (.dockerignore) and has no
# bind mount, so hooks written inside a container are thrown away with it. Husky 9 dropped the
# `install` subcommand; `bun install` runs this same command through package.json's `prepare`.
git-hooks-install: ## Install the Husky git hooks in this clone (host, not Docker).
	bun x husky

storybook-start: ## Start Storybook inside the docker container.
	$(BUN_X) storybook dev -p 6006

storybook-build: ## Build Storybook inside the docker container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -n "$$container_id" ]; then \
		$(EXEC_BUN) bun x storybook build; \
	else \
		$(BUN_X) storybook build; \
	fi

copy-storybook-static: ## Copy the built Storybook out of the running bun container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; run 'make start-bun' first"; \
		exit 1; \
	fi; \
	rm -rf ./storybook-static; \
	$(DOCKER_COMPOSE) cp bun:/app/storybook-static ./storybook-static

load-storybook-static: ## Copy a built Storybook from the host into the running bun container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; run 'make start-bun' first"; \
		exit 1; \
	fi; \
	if [ ! -f ./storybook-static/index.json ]; then \
		echo "storybook-static/index.json is missing; run 'make storybook-build' and 'make copy-storybook-static' first"; \
		exit 1; \
	fi; \
	$(DOCKER_COMPOSE) exec -T --user root bun rm -rf /app/storybook-static; \
	$(DOCKER_COMPOSE) cp ./storybook-static bun:/app/storybook-static

generate-ts-doc: ## Generate TypeScript documentation inside the docker container.
	$(BUN_X) api-extractor run --local --verbose

# Uses the long-running bun service rather than `run --rm`: the service has no
# volume mount, so a throwaway container would take the tarball down with it.
# Everything is produced inside the container, then copied back to the host.
package: ## Build and copy the publishable npm tarball out of the running bun container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; run 'make start-bun' first"; \
		exit 1; \
	fi; \
	$(EXEC_BUN) sh -lc 'rm -rf $(PACKAGE_DIR) build && mkdir -p $(PACKAGE_DIR)' \
		&& $(EXEC_BUN) node ./build.config.mjs \
		&& $(EXEC_BUN) npm pack --pack-destination $(PACKAGE_DIR) \
		&& $(EXEC_BUN) sh $(PACKAGE_VERIFIER) $(PACKAGE_DIR) \
		&& rm -rf ./$(PACKAGE_DIR) \
		&& $(DOCKER_COMPOSE) cp bun:/app/$(PACKAGE_DIR) ./$(PACKAGE_DIR)

lint-licenses: ## Fail the packed tarball on a disallowed or unattributed licence, a LICENSE/SPDX mismatch, an internal URL, a proprietary marker or a secret (after make package).
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; run 'make start-bun' and 'make package' first"; \
		exit 1; \
	fi; \
	$(EXEC_BUN) bun $(LICENSE_CHECKER) $(PACKAGE_DIR)
	@GITLEAKS_IMAGE="$(GITLEAKS_IMAGE)" SECRETS_MODE=package SECRETS_PACKAGE_DIR="$(PACKAGE_DIR)" bash $(SECRETS_SCANNER)

sign-release: ## Sign the tarball in RELEASE_DIR with the organisation key and keylessly (release workflow only; needs cosign).
	@bash scripts/ci/sign-release-tarball.sh "$(RELEASE_DIR)"

verify-release: ## Verify the tarball in RELEASE_DIR against its signature bundles and the committed public key (host-only; needs cosign).
	@bash scripts/ci/verify-release-signatures.sh "$(RELEASE_DIR)"

test-release-signing: ## Rehearse signing with a throwaway key and prove the verifier rejects bad tarballs (host-only, Linux x86_64).
	@bash scripts/ci/rehearse-release-signing.sh

test-e2e: PLAYWRIGHT_TEST_TARGET = ./tests/e2e
test-e2e: ## Start Storybook and run e2e tests inside a Docker container.
	@$(MAKE) --no-print-directory run-storybook-playwright PLAYWRIGHT_TEST_TARGET="$(PLAYWRIGHT_TEST_TARGET)"

test-e2e-local: ## Open the local Playwright runner inside the docker container.
	$(DOCKER_COMPOSE) run --rm --build playwright bun x playwright test ./tests/e2e

test-unit: ## Run Jest unit tests inside the docker container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -n "$$container_id" ]; then \
		$(EXEC_BUN) node ./node_modules/jest/bin/jest.js --verbose; \
	else \
		$(RUN_BUN) node ./node_modules/jest/bin/jest.js --verbose; \
	fi

test-integration: ## Run Jest integration (composition) tests inside the docker container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -n "$$container_id" ]; then \
		$(EXEC_BUN) node ./node_modules/jest/bin/jest.js --config jest.integration.config.ts --verbose; \
	else \
		$(RUN_BUN) node ./node_modules/jest/bin/jest.js --config jest.integration.config.ts --verbose; \
	fi

copy-coverage: ## Copy the Jest coverage directory from the docker container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; start docker before copying coverage"; \
		exit 1; \
	fi; \
	if ! $(EXEC_BUN) test -d /app/coverage; then \
		echo "coverage directory was not generated; skipping copy"; \
		exit 0; \
	fi; \
	$(DOCKER_COMPOSE) cp bun:/app/coverage ./coverage

test-mutation: ## Run mutation tests inside the docker container.
	$(BUN_X) stryker run

test-mutation-shard: ## Run mutation shard MUTATION_SHARD_INDEX of MUTATION_SHARD_TOTAL in the running bun container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; run 'make start-bun' first so the shard report can be copied out"; \
		exit 1; \
	fi; \
	$(DOCKER_COMPOSE) exec -T -e MUTATION_SHARD_INDEX=$(MUTATION_SHARD_INDEX) -e MUTATION_SHARD_TOTAL=$(MUTATION_SHARD_TOTAL) bun bun x stryker run stryker.shard.config.mjs

copy-mutation-report: ## Copy mutation shard MUTATION_SHARD_INDEX's JSON report from the docker container to the host.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; start docker before copying the report"; \
		exit 1; \
	fi; \
	mkdir -p $(MUTATION_REPORTS_DIR); \
	$(DOCKER_COMPOSE) cp "bun:/app/$(MUTATION_REPORTS_DIR)/mutation-shard-$(MUTATION_SHARD_INDEX).json" "$(MUTATION_REPORTS_DIR)/mutation-shard-$(MUTATION_SHARD_INDEX).json"

stage-mutation-reports: ## Copy host shard reports into the running bun container ahead of the merge gate.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; start docker before staging reports"; \
		exit 1; \
	fi; \
	$(DOCKER_COMPOSE) exec -T bun mkdir -p $(MUTATION_REPORTS_DIR); \
	$(DOCKER_COMPOSE) cp "$(MUTATION_REPORTS_DIR)/." "bun:/app/$(MUTATION_REPORTS_DIR)"

merge-mutation-reports: ## Merge mutation shard reports and enforce the mutation-score gate in the running bun container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; run 'make start-bun' first"; \
		exit 1; \
	fi; \
	$(DOCKER_COMPOSE) exec -T -e MUTATION_SHARD_TOTAL=$(MUTATION_SHARD_TOTAL) bun bun scripts/ci/merge-mutation-reports.ts

test-memory-leak: ## Start the app and run Memlab inside a Docker container.
	INSTALL_CHROMIUM=true $(DOCKER_COMPOSE) build bun
	@$(RUN_BUN_SH) '\
		set -e; \
		CI=1 bun x storybook dev --ci --host 0.0.0.0 -p 3000 >/tmp/ui-toolkit-app.log 2>&1 & \
		pid=$$!; \
		trap "kill $$pid >/dev/null 2>&1 || true" EXIT; \
		if ! bun x wait-on --timeout 180000 http://127.0.0.1:3000; then \
			cat /tmp/ui-toolkit-app.log; \
			exit 1; \
		fi; \
		MEMLAB_WEBSITE_URL=http://127.0.0.1:3000 bun ./tests/memory-leak/run-memlab-tests.js \
	'

LHCI_SHARD ?= 1/1
LIGHTHOUSE_BUILD_UNLESS_PRESENT = test -f storybook-static/index.json || bun x storybook build
LIGHTHOUSE_DESKTOP = $(LIGHTHOUSE_BUILD_UNLESS_PRESENT) && LHCI_FORM_FACTOR=desktop LHCI_SHARD=$(LHCI_SHARD) bun x lhci autorun --collect.settings.preset=desktop
LIGHTHOUSE_MOBILE = $(LIGHTHOUSE_BUILD_UNLESS_PRESENT) && LHCI_FORM_FACTOR=mobile LHCI_SHARD=$(LHCI_SHARD) bun x lhci autorun --collect.settings.formFactor=mobile

lighthouse-desktop: ## Run desktop Lighthouse checks inside the docker container (LHCI_SHARD=<index>/<count> selects a slice of the stories).
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -n "$$container_id" ]; then \
		$(EXEC_BUN) sh -lc '$(LIGHTHOUSE_DESKTOP)'; \
	else \
		$(RUN_BUN_SH) '$(LIGHTHOUSE_DESKTOP)'; \
	fi

lighthouse-mobile: ## Run mobile Lighthouse checks inside the docker container (LHCI_SHARD=<index>/<count> selects a slice of the stories).
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -n "$$container_id" ]; then \
		$(EXEC_BUN) sh -lc '$(LIGHTHOUSE_MOBILE)'; \
	else \
		$(RUN_BUN_SH) '$(LIGHTHOUSE_MOBILE)'; \
	fi

copy-lighthouse-reports: ## Copy the Lighthouse CI results directory from the docker container.
	@container_id=$$($(DOCKER_COMPOSE) ps -q bun); \
	if [ -z "$$container_id" ]; then \
		echo "bun service is not running; start docker before copying Lighthouse reports"; \
		exit 1; \
	fi; \
	if ! $(EXEC_BUN) test -d /app/.lighthouseci; then \
		echo "Lighthouse results directory was not generated; skipping copy"; \
		exit 0; \
	fi; \
	rm -rf ./.lighthouseci; \
	$(DOCKER_COMPOSE) cp bun:/app/.lighthouseci ./.lighthouseci

install: ## Install dependencies inside the docker container.
	$(RUN_BUN) bun install --frozen-lockfile

update: ## Update dependencies inside the docker container.
	$(BUN) update

playwright-install: ## Build the Playwright runner image with browsers and system dependencies.
	$(DOCKER_COMPOSE) build playwright

test-bats: ## Run Bats coverage for Makefile shell flows and coverage contracts inside the docker container.
	$(DOCKER_COMPOSE) run --rm --build bun bun x bats --formatter $(BATS_FORMATTER) -r tests/bats

test-visual: PLAYWRIGHT_TEST_TARGET = ./tests/visual
test-visual: PLAYWRIGHT_TEST_ARGS = --project=chromium
test-visual: ## Start Storybook and run visual tests inside a Docker container.
	@$(MAKE) --no-print-directory run-storybook-playwright PLAYWRIGHT_TEST_TARGET="$(PLAYWRIGHT_TEST_TARGET)" PLAYWRIGHT_TEST_ARGS="$(PLAYWRIGHT_TEST_ARGS)"

test-visual-update: PLAYWRIGHT_TEST_TARGET = ./tests/visual
test-visual-update: PLAYWRIGHT_TEST_ARGS = --project=chromium --update-snapshots
test-visual-update: PLAYWRIGHT_RUN_FLAGS = --volume $(CURDIR)/tests:/app/tests
test-visual-update: ## Start Storybook and update the Playwright visual snapshots (chromium) inside a Docker container.
	@$(MAKE) --no-print-directory run-storybook-playwright PLAYWRIGHT_TEST_TARGET="$(PLAYWRIGHT_TEST_TARGET)" PLAYWRIGHT_TEST_ARGS="$(PLAYWRIGHT_TEST_ARGS)" PLAYWRIGHT_RUN_FLAGS="$(PLAYWRIGHT_RUN_FLAGS)"

A11Y_UNIT_SUITES = tests/unit/core-controls-axe-violations.test.tsx
A11Y_INTEGRATION_SUITES = tests/integration/components/ui-form-axe-violations.integration.test.tsx

test-a11y: PLAYWRIGHT_TEST_TARGET = ./tests/a11y
test-a11y: PLAYWRIGHT_TEST_ARGS = --project=chromium
test-a11y: ## Run the axe-core a11y gates (jest-axe in jsdom, then every Storybook story iframe) inside Docker.
	$(RUN_BUN) node ./node_modules/jest/bin/jest.js --coverage=false --verbose $(A11Y_UNIT_SUITES)
	$(RUN_BUN) node ./node_modules/jest/bin/jest.js --config jest.integration.config.ts --coverage=false --verbose $(A11Y_INTEGRATION_SUITES)
	@$(MAKE) --no-print-directory run-storybook-playwright PLAYWRIGHT_TEST_TARGET="$(PLAYWRIGHT_TEST_TARGET)" PLAYWRIGHT_TEST_ARGS="$(PLAYWRIGHT_TEST_ARGS)"

test-storybook: PLAYWRIGHT_RUN_CMD = bun scripts/ci/run-storybook-interactions.ts
test-storybook: PLAYWRIGHT_TEST_TARGET = tests/storybook/interaction-stories.json
test-storybook: ## Start Storybook and run the story interaction (play function) tests in a Docker container.
	@$(MAKE) --no-print-directory run-storybook-playwright PLAYWRIGHT_RUN_CMD="$(PLAYWRIGHT_RUN_CMD)" PLAYWRIGHT_TEST_TARGET="$(PLAYWRIGHT_TEST_TARGET)"

up: ## Start the docker hub (Bun).
	$(DOCKER_COMPOSE) up -d --build

down: ## Stop the docker hub.
	$(DOCKER_COMPOSE) down --remove-orphans

sh: ## Open a shell inside the docker container.
	@$(DOCKER_COMPOSE) run --rm --entrypoint sh bun

ps: ## Show docker compose services.
	@$(DOCKER_COMPOSE) ps

logs: ## Show all docker compose logs.
	@$(DOCKER_COMPOSE) logs --follow

new-logs: ## Show live docker compose logs without history.
	@$(DOCKER_COMPOSE) logs --tail=0 --follow

start: up ## Start docker.

start-bun: ## Build and start only the Bun service (skips Storybook/Playwright builds for bun-only jobs).
	$(DOCKER_COMPOSE) up -d --build bun

stop: ## Stop docker services.
	$(DOCKER_COMPOSE) stop

load-tests: ## Report the deliberately omitted load-test tier (see tests/load/README.md).
	@echo "Load tests are deliberately not implemented for a component library."
	@echo "Rationale and the alternative coverage: tests/load/README.md"
