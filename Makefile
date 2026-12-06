# Dev checks. Needs: brew install shellcheck shfmt bats-core
# 'make check' only reads the repo and runs tests in temp dirs; it never touches the live system.
SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c

SH_FILES := $(shell find . -path ./.git -prune -o -type f \
	\( -name '*.sh' -o -name '*.bash' -o -path './tools/*' -o -path './.githooks/*' -o -path './tests/stubs/*' \) -print | sort)
BATS_FILES := $(shell find tests -name '*.bats' | sort)

.PHONY: check lint fmt fmt-check sizes test hooks

check: lint fmt-check sizes test

lint:
	shellcheck $(SH_FILES) $(BATS_FILES)
	@echo "shellcheck OK"

fmt:
	shfmt -w $(SH_FILES) $(BATS_FILES)

fmt-check:
	shfmt -d $(SH_FILES) $(BATS_FILES)
	@echo "shfmt OK"

sizes:
	tools/check-sizes.sh $(SH_FILES) $(BATS_FILES)

test:
	bats tests

# Opt-in: run 'make check' before every commit.
hooks:
	git config core.hooksPath .githooks
	@echo "pre-commit hook enabled (.githooks/pre-commit)"
