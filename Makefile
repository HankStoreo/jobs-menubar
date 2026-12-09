# Command contract: setup, dev, fmt, lint, type, test, test-some, check. check is the fast gate and runs offline.
# bin/, app/, docs/status-file.md, docs/media/panel.gif, examples/, tests/, registry.sample.json, README.md and .gitignore are
# exported from the maintainer's source (see .gitattributes): fmt and lint leave them alone.
.DEFAULT_GOAL := help
BUNDLE_ID ?= com.example.jobs-menubar

.PHONY: help setup dev fmt lint type test test-py test-app test-some build media check check-version check-links check-trailers

help: ## List the commands
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

setup: ## Point git at the repo's hooks (they chain to any local .git/hooks)
	git config core.hooksPath .githooks

dev: ## Build the app and open it (BUNDLE_ID=com.yourname.jobs-menubar)
	app/build.sh $(BUNDLE_ID) && open app/Jobs.app

fmt: ## Nothing to format: the code is exported, and this repo's own files are shell and Markdown
	@echo "fmt: no formatter (exported code is formatted at its source)"

lint: ## Shell syntax of the repo's own scripts
	@for f in .githooks/* tooling/*.sh; do sh -n "$$f" || exit 1; done; echo "lint: ok"

type: ## Swift type-checks in the build; Python has no type checker here
	@echo "type: swiftc type-checks in make build"

test-py: ## bin/jobs tests (Python 3.9 standard library)
	/usr/bin/python3 -m unittest discover -s tests

test-app: ## The app's decode, colour and card check
	app/tests/run.sh

test: test-py test-app ## Both suites

test-some: ## One Python test: make test-some T=test_jobs.SomeTest
	/usr/bin/python3 -m unittest -v $(T)

build: ## Build and ad-hoc sign app/Jobs.app
	app/build.sh $(BUNDLE_ID)

media: build ## Remake docs/media/panel.gif from the fixtures (needs gifski and ffmpeg)
	app/media.sh docs/media

check-version: ## The version in app/build.sh is CHANGELOG.md's latest
	@sh tooling/check-version.sh

check-links: ## Every relative link in the Markdown files resolves
	@/usr/bin/python3 tooling/check-links.py

check-trailers: ## No AI attribution in any commit message
	@sh tooling/check-trailers.sh --history

check: lint check-version check-links test build ## The fast gate: offline, no credentials
