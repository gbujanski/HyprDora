QT_BIN ?= /usr/lib64/qt6/bin
DEV_DIR := $(CURDIR)/build/dev/config
RPM_DIR := $(CURDIR)/build/rpm
# The released version; hyprdora-release follows Fedora's instead.
VERSION := $(shell sed -n 's/^%global base_version *//p' packaging/hyprdora.spec)
# Local builds are snapshots after that release: the time, the commit, and whether files changed since.
SNAPSHOT := $(shell date +%Y%m%d.%H%M%S).git$(shell git rev-parse --short HEAD)$(shell git diff --quiet HEAD 2>/dev/null || echo .dirty)
# The Fedora release to build for; another one builds hyprdora-release ahead of an upgrade.
FEDORA ?= $(shell rpm -E %fedora)
ISO_DIR := $(CURDIR)/build/iso
ISO_SOURCE ?= $(ISO_DIR)/source/Fedora-Everything-netinst-x86_64-44-1.7.iso
ISO_OUT ?= $(ISO_DIR)/hyprdora-$(VERSION).iso
KICKSTART ?= kickstart/hyprdora.ks

# What the targets need from Fedora, installed by make deps here and in CI alike, so the list cannot fall
# behind; the package's build requirements are read from its spec. StyLua is not packaged in Fedora.
DEPS_LINT := git-core make findutils diffutils curl unzip python3 qt6-qtdeclarative-devel ShellCheck ruff
DEPS_UNIT := git-core make findutils python3 qt6-qtdeclarative-devel
DEPS_RPM := git-core make rpm-build tar gzip findutils sed
DEPS_ISO := lorax createrepo_c cpio curl gnupg2 gnupg2-verify
# What the nested tests need beside the installed package; openssl makes the certificate of a test's own server,
# iproute the network between KDE Connect and a test's phone.
DEPS_TEST := bubblewrap wtype openssl iproute
# What the nested tests need where the package is not installed, as in CI: a session to run in, jq, and what the package
# requires, read from its spec.
DEPS_NESTED := make rpm-build findutils seatd jq
DEPS_SECRETS := git-core gitleaks
SUDO := $(if $(filter 0,$(shell id -u)),,sudo)
DNF := $(SUDO) dnf -y --setopt=install_weak_deps=False
STYLUA_DIR ?= $(HOME)/.local/bin
# A missing tool stops a target at once with what to run, rather than "command not found" halfway.
need = $(if $(shell command -v $(1) 2>/dev/null),,$(error $(1) is missing: run make $(or $(2),deps)))

QML_FILES := $(shell find shell tests -name '*.qml' 2>/dev/null)
SHELL_FILES := $(shell find shell/scripts kickstart configs packaging tools tests -name '*.sh' 2>/dev/null) bin/hyprdora tools/test-bin/secret-tool tools/test-bin/systemctl tools/test-bin/timedatectl tools/test-bin/xdg-open tools/test-bin/busctl $(wildcard tools/test-screens/*) .githooks/pre-commit
PYTHON_FILES := $(shell find shell/scripts configs/nautilus configs/boot-unlock configs/portal configs/calendar configs/extras packaging/logo tools -name '*.py' 2>/dev/null)
LUA_FILES := $(shell find hypr configs/nvim tools -name '*.lua' 2>/dev/null)

.DEFAULT_GOAL := help
.PHONY: help deps deps-lint deps-unit deps-rpm deps-test deps-nested deps-secrets deps-iso hooks dev emoji lint lint-changed lint-qml lint-quoting lint-sizes lint-shell lint-python lint-lua lint-i18n lint-make lint-links lint-roadmap lint-guard lint-tests test test-integration test-system secrets archive rpm install iso

help:
	@echo "make deps   install what lint, test, rpm and install need"
	@echo "make deps-iso  install what iso needs"
	@echo "make deps-secrets  install what secrets needs"
	@echo "make deps-nested  install what test-integration needs in a container, repositories included"
	@echo "make hooks  check every commit with lint and test before it is made"
	@echo "make dev    run the shell in a nested Hyprland"
	@echo "make emoji  write the emoji picker's data (needs unicode-emoji and cldr-emoji-annotation)"
	@echo "make lint   run all linters on existing files"
	@echo "make lint-changed  the same, on the files changed since the last commit"
	@echo "make test   run the tests that need no screen"
	@echo "make test-integration  run the tests of the shell in a nested Hyprland"
	@echo "make test-system  run the tests in the encrypted test machine, which take long"
	@echo "make secrets  look for keys and passwords in all commits"
	@echo "make rpm    build RPM packages"
	@echo "make install  build and install the hyprdora package on this system"
	@echo "make iso    build the install ISO"

# Each part on its own too, as each CI job needs one.
deps: deps-lint deps-unit deps-rpm deps-test

deps-lint:
	$(DNF) install $(DEPS_LINT)
	tools/install-stylua.sh $(STYLUA_DIR)

deps-unit:
	$(DNF) install $(DEPS_UNIT)

deps-rpm:
	$(DNF) install $(DEPS_RPM)
	$(DNF) builddep packaging/hyprdora.spec

deps-test:
	$(DNF) install $(DEPS_TEST)

# It adds the package's repositories to the system, so it is not a part of deps.
deps-nested:
	$(DNF) install $(DEPS_NESTED) $(DEPS_TEST)
	$(SUDO) install -m 644 packaging/hyprdora-copr.repo /etc/yum.repos.d/
	rpmspec -q --requires packaging/hyprdora.spec | sort -u | $(SUDO) xargs -d '\n' dnf -y --setopt=install_weak_deps=False install

deps-secrets:
	$(DNF) install $(DEPS_SECRETS)

deps-iso:
	$(DNF) install $(DEPS_ISO)

# Git does not take hooks from a repository by itself, so each clone turns them on once.
hooks:
	git config core.hooksPath .githooks

# The linters print only what is wrong, not the files they were given.
lint: lint-qml lint-quoting lint-sizes lint-shell lint-python lint-lua lint-i18n lint-make lint-links lint-workarounds lint-roadmap lint-guard lint-tests
	@echo "lint: ok"

# The files changed since the last commit, new ones included, for a quick check while working; make lint
# before a commit checks them all. It names them first, and those no linter reads, such as a program without a
# suffix that is missing from SHELL_FILES; pages of documentation are left out, and so is what is no file, as
# Claude Code's sandbox puts devices where a file it protects is missing.
CHANGED = $(shell { git diff --name-only HEAD 2>/dev/null; git ls-files -o --exclude-standard; } | \
	while IFS= read -r f; do if [ -f "$$f" ]; then echo "$$f"; fi; done)
LINTED = $(QML_FILES) $(SHELL_FILES) $(PYTHON_FILES) $(LUA_FILES) $(wildcard shell/i18n/*.json)
name_files = $(if $(2),$(info $(1): $(sort $(2))))
lint-changed:
	$(call name_files,linting,$(filter $(CHANGED),$(LINTED)))
	$(call name_files,no linter,$(filter-out $(LINTED) %.md,$(CHANGED)))
	@$(MAKE) --no-print-directory lint QML_FILES="$(filter $(CHANGED),$(QML_FILES))" \
		SHELL_FILES="$(filter $(CHANGED),$(SHELL_FILES))" PYTHON_FILES="$(filter $(CHANGED),$(PYTHON_FILES))" \
		LUA_FILES="$(filter $(CHANGED),$(LUA_FILES))"

lint-qml:
ifneq ($(QML_FILES),)
	$(call need,$(QT_BIN)/qmllint)
	@$(QT_BIN)/qmllint $(QML_FILES)
	@for file in $(QML_FILES); do \
		$(QT_BIN)/qmlformat "$$file" | diff -u "$$file" - || exit 1; \
	done
endif

# A value written straight into a sh -c script or a Lua string, rather than passed as an argument or
# through Strings.luaString.
lint-quoting:
ifneq ($(QML_FILES),)
	@python3 -I tools/check-quoting.py $(QML_FILES)
endif

# With -x a script that reads in another passes by itself too, as lint-changed gives it.
lint-shell:
ifneq ($(SHELL_FILES),)
	$(call need,shellcheck)
	@shellcheck -x $(SHELL_FILES)
endif

lint-python:
ifneq ($(PYTHON_FILES),)
	$(call need,ruff)
	@ruff check --quiet $(PYTHON_FILES)
endif

# A size written as a bare number rather than through the text size.
lint-sizes:
ifneq ($(filter shell/%,$(QML_FILES)),)
	@python3 -I tools/check-sizes.py $(filter shell/%,$(QML_FILES))
endif

# Every language has the same keys as English, in alphabetical order.
lint-i18n:
	@python3 -I tools/check-i18n.py shell/i18n/*.json

# Every target in make help is documented, and every make target the documentation names exists.
# Claude Code's sandbox puts an empty file that cannot be read where a file it protects is missing; the size leaves
# it out.
lint-make:
	@python3 -I tools/check-make-docs.py Makefile docs/development.md AGENTS.md -- \
		$$(find docs .claude .agents -name '*.md' -size +0) README.md

# Every link between the pages, and every page they name, leads somewhere.
lint-links:
	@python3 -I tools/check-links.py $$(find docs .claude .agents -name '*.md' -size +0) *.md

# Every workaround of another program's fault named in the code has an entry in docs/workarounds.md, and
# every entry a workaround.
# The roadmap holds only what is still to do: a finished item is removed, not ticked.
lint-roadmap:
	@if grep -n -- '- \[[xX]\]' docs/roadmap.md; then \
		echo "docs/roadmap.md: remove a finished item in the commit that finishes it, rather than ticking it"; exit 1; fi

lint-workarounds:
	@git ls-files -co --exclude-standard -z shell hypr configs packaging kickstart tools | \
		python3 -I tools/check-workarounds.py docs/workarounds.md

# What keeps coding agents and tests off the computer they run on is still there.
lint-guard:
	@python3 -I tools/test-sandbox-guard.py
	@python3 -I tools/test-confine.py

# Every test is named with the files it covers, all of them there; and lint-shell takes a script without the one
# it reads in.
lint-tests:
	@python3 -I tools/test-for-change.py
	@$(MAKE) --no-print-directory lint-shell SHELL_FILES=tools/headless-session.sh

lint-lua:
ifneq ($(LUA_FILES),)
	$(call need,stylua)
	@stylua --check $(LUA_FILES)
endif

# The tests by what they need; tools/run-tests.py takes a single file too. With the first, that a failure is
# reported as one, that the hook before a commit stops one, which files make lint-changed names, where make rpm
# puts its temporary files, how a script is run in a test machine, and the log its tests keep.
test:
	$(call need,$(QT_BIN)/qmltestrunner)
	@python3 -I tools/test-run-tests.py
	@python3 -I tools/test-pre-commit.py
	@python3 -I tools/test-lint-changed.py
	@python3 -I tools/test-make-rpm.py
	@python3 -I tools/test-vm-script.py
	@python3 -I tools/test-vm-log.py
	@QT_BIN=$(QT_BIN) python3 -I tools/run-tests.py unit

test-integration:
	@python3 -I tools/run-tests.py integration

test-system:
	@python3 -I tools/run-tests.py system

# A key or a password that was ever committed stays in the history, so all of it is looked through. What is found
# is named by its file and commit and not printed, as the log of CI is public.
# Gitleaks succeeds on a repository it cannot read and only says so, so anything it says is a failure.
secrets:
	$(call need,gitleaks,deps-secrets)
	@[ "$$(git rev-parse --is-shallow-repository)" = false ] || { echo "secrets: not all commits are here" >&2; exit 1; }
	@found=$$(gitleaks git --redact --verbose --no-banner --no-color --log-level warn . 2>&1) && [ -z "$$found" ] || \
		{ printf '%s\n' "$$found" >&2; exit 1; }
	@echo "secrets: ok"

# A nested Hyprland leaves the session's systemd alone: by itself Hyprland imports its environment at start
# and stops graphical-session.target at exit, which would end the real session's shell and portals.
NESTED_ENV = HYPRLAND_NO_SD_VARS=1 HYPRLAND_NO_SD_TARGET=1 HYPRLAND_NO_SD_NOTIFY=1

dev:
	@mkdir -p $(DEV_DIR)/hypr $(DEV_DIR)/hyprdora
	@cp -n $(HOME)/.config/hyprdora/settings.json $(DEV_DIR)/hyprdora/ 2>/dev/null || true
	@cp -n $(HOME)/.config/hypr/settings.lua $(DEV_DIR)/hypr/ 2>/dev/null || true
	XDG_CONFIG_HOME=$(DEV_DIR) HYPRDORA_SHELL=$(CURDIR)/shell $(NESTED_ENV) Hyprland --config $(CURDIR)/hypr/init.lua

# The emoji picker's data, which the package writes when it builds, in build/ for make dev and the nested
# tests. UNICODE points to an unpacked copy of the two packages, if they are not installed.
UNICODE ?= /usr/share/unicode
emoji:
	python3 -I tools/emoji-data.py --unicode $(UNICODE) --languages "$$(basename -s .json shell/i18n/*.json | paste -sd,)" build/data/emoji.json

# The source archive of the files in the repository, its path from the repository as the last line, as
# Packit expects. A file deleted but still in git is left out, and so is what is no file, as Claude Code's sandbox
# puts devices where a file it protects is missing.
archive:
	@mkdir -p $(RPM_DIR)/SOURCES
	@git ls-files -co --exclude-standard | while IFS= read -r f; do if [ -f "$$f" ] || [ -L "$$f" ]; then echo "$$f"; fi; done | \
		tar -czf $(RPM_DIR)/SOURCES/hyprdora-$(VERSION).tar.gz --transform 's,^,hyprdora-$(VERSION)/,' -T -
	@echo build/rpm/SOURCES/hyprdora-$(VERSION).tar.gz

# Only this build's packages stay, as make iso takes every package here.
# The spec's build requirements are checked first, as rpmbuild names what is missing but not how to get it.
# rpmbuild does not heed TMPDIR by itself, and its own /var/tmp is read-only in a coding agent's sandbox.
rpm: archive
	$(call need,rpmbuild)
	@rpmspec -q --buildrequires packaging/hyprdora.spec | xargs -r -d '\n' rpm -q --quiet --whatprovides || \
		{ echo "The package's build requirements are missing: run make deps" >&2; exit 1; }
	rm -f $(RPM_DIR)/RPMS/noarch/hyprdora*.rpm
	rpmbuild -bb --define "_topdir $(RPM_DIR)" --define "fedora $(FEDORA)" --define "snapshot $(SNAPSHOT)" \
		$(if $(TMPDIR),--define "_tmppath $(TMPDIR)") packaging/hyprdora.spec
	@echo "Packages are in $(RPM_DIR)/RPMS/noarch"

# Neither Hyprland nor the shell takes in a package update by itself: Hyprland misses replaced files, and a
# live shell reload misses new files. Both are restarted; the shell loses its notification history.
# Hyprland would reload itself for each config file the package replaces, and every reload makes the
# screen flash, so autoreload is off during the install and one reload follows; it also turns autoreload
# back on. The shell does not watch its installed files and is restarted once; so is the portal backend, which
# draws the wallpaper. HyprDora's other packages
# are updated too where installed, and left out where not: hyprdora-release and -logos replace Fedora's.
install: rpm
	-hyprctl eval 'hl.config({ misc = { disable_autoreload = true } })' >/dev/null
	sudo dnf install -y "$(RPM_DIR)/RPMS/noarch/hyprdora-$(VERSION)^$(SNAPSHOT)-1.fc$(FEDORA).noarch.rpm" \
		$$(for p in hyprdora-repos hyprdora-logos hyprdora-release; do \
			rpm -q --quiet $$p && ls $(RPM_DIR)/RPMS/noarch/$$p-[0-9]*.rpm; done) || { hyprctl reload >/dev/null; exit 1; }
	-hyprctl reload >/dev/null
	-systemctl --user daemon-reload
	-systemctl --user try-restart hyprdora-shell.service hyprdora-portal.service

# Checked before the packages build, which takes a while; not when make deps-iso is to install them first.
ifneq ($(filter iso,$(MAKECMDGOALS)),)
ifeq ($(filter deps-iso,$(MAKECMDGOALS)),)
$(call need,mkksiso,deps-iso)
$(call need,createrepo_c,deps-iso)
$(call need,gpgv,deps-iso)
endif
endif
# Only when it is missing; before the packages, so that a failed download stops the build at once.
$(ISO_SOURCE):
	packaging/iso/fetch-source.sh $@

iso: $(ISO_SOURCE) rpm
	rm -rf $(ISO_DIR)/content
	packaging/iso/build-repo.sh $(KICKSTART) $(RPM_DIR)/RPMS/noarch $(ISO_DIR)/content/hyprdora
	packaging/iso/make-product.sh $(ISO_DIR)/content/images/product.img
	rm -f $(ISO_OUT)
	# The installer is Fedora's: product.img gives it HyprDora's name and look, inst.profile picks HyprDora's
	# profile in it, and the boot menu names HyprDora. The menu starts the install by default: Fedora's default
	# entry first checks the whole medium, minutes of a black screen on a USB stick; the check stays in the menu.
	sudo mkksiso --ks $(KICKSTART) --add $(ISO_DIR)/content/hyprdora --add $(ISO_DIR)/content/images \
		-c inst.profile=hyprdora -R "Fedora $(FEDORA)" "HyprDora $(FEDORA)" -R "a Fedora system" "a HyprDora system" \
		-R 'set default="1"' 'set default="0"' \
		-V HyprDora-$(FEDORA) $(ISO_SOURCE) $(ISO_OUT)
	sudo chown $(shell id -u):$(shell id -g) $(ISO_OUT)
	@echo "ISO is $(ISO_OUT)"
