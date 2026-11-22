.PHONY: help test test-helper test-install syntax check

help: ## Show available commands
	@awk 'BEGIN { FS = ":.*## " } /^[a-zA-Z_-]+:.*## / { printf "  %-18s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

test: test-helper test-install ## Run all focused tests

test-helper: ## Run helper flow tests
	@sh tests/commit-candidate.test.sh

test-install: ## Run installer tests
	@sh tests/install.test.sh

syntax: ## Check Python and shell syntax
	@python3 -m py_compile assets/commit-candidate.py scripts/install.py
	@sh -n tests/commit-candidate.test.sh tests/install.test.sh

check: syntax test ## Run syntax and focused tests
