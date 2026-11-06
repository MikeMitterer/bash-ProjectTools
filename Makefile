SHELL := bash

.DEFAULT_GOAL := help

WORKSPACE    := $(CURDIR)
WORKSPACE_SQ := '$(subst ','\'',$(WORKSPACE))'
PROJECT_NAME := $(shell basename -- $(WORKSPACE_SQ))
# Werte von außen (Pfad, Umgebung) nur über die Umgebung in Rezepte geben, nie als $(VAR).
export WORKSPACE WORKSPACE_SQ PROJECT_NAME

# Dieses Repo ist selbst ProjectTools: Die Targets nehmen immer die Skripte aus
# diesem Checkout, nicht die installierten Befehle oder ein PROJECT_TOOLS aus
# der Umgebung. Darum gibt es hier weder .dev-tools.conf.sh noch require-tools.
# Im pre-commit-Hook ist das der vorgemerkte Stand.
export PROJECT_TOOLS := $(WORKSPACE)/src

# BashLib für version, tag-* und die Bash-Tests: ein gesetztes BASH_LIBS geht
# vor, sonst bashlib-path aus der .venv (make setup installiert BashLib über
# pyproject.toml).
ifndef BASH_LIBS
BASH_LIBS := $(shell test -x .venv/bin/bashlib-path && .venv/bin/bashlib-path)
endif
export BASH_LIBS

# Ausgabe im CLI-Theme nur über BashLib: make.lib.sh für help, hints und info,
# cli.lib.sh für Statuszeilen. Farben und Abstände holt BashLib selbst aus dem
# Theme von CLITheme, wenn clitheme installiert ist; das Makefile kennt kein Theme. Ohne
# BashLib ist die Ausgabe schlicht und ohne Farben.

# Statuszeile „✓ Text“ über printThemeStatus, ohne BashLib schlicht. Im Rezept:
# @$(STATUS); status ✓ "Text" OK   (Rolle OK, WARN oder ERR; Werte über die Umgebung)
STATUS = status() { \
	if [[ -r "$${BASH_LIBS}/cli.lib.sh" ]] && source "$${BASH_LIBS}/cli.lib.sh" 2>/dev/null; \
	then printThemeStatus "$$@"; else printf '  %s %s\n' "$$1" "$$2"; fi; }

# Prüft vor Maintainer-Targets, ob BashLib vorhanden ist.
define require_bash_libs
	@test -r "$${BASH_LIBS}/version.lib.sh" || { $(STATUS); { \
		status ✗ "Nur für Maintainer: benötigt BashLib (BASH_LIBS)." ERR; \
		echo "    make setup installiert sie in die .venv, oder BASH_LIBS auf deren src setzen."; } >&2; \
		exit 1; }
endef

# Ersatz für help und hints ohne make.lib.sh: Gruppen und „Target  Beschreibung“
# bzw. „Beschriftung  Wert“ als schlichter Text, über expand in einer Spalte.
# In der Hilfe wird „ — Maintainer“ zu [Maintainer], {major}, {minor} und {patch}
# zu „der nächsten Version“.
EMPTY :=
TAB   := $(EMPTY)	$(EMPTY)
PLAIN_HELP = sed -n -e '/^\#\#@/{s/^\#\#@ */  /;x;p;x;p;}' \
	-e 's/^\([a-zA-Z0-9_-]*\):.*\#\# \(.*\)/       \1$(TAB)\2/p' $${HELP_FILES} | \
	sed -e 's/ — Maintainer$$/ [Maintainer]/' -e 's/{[a-z]*}/der nächsten Version/g' | expand -t 31; echo
PLAIN_HINTS = sed -e '/^\#\# /{s/^\#\# /  /;x;p;x;}' -e '/^  /!s/^/       /' | expand -t 31; echo

# Interpreter für die Entwicklungs-venv: python<Mindestversion>, die Version nur
# aus requires-python in pyproject.toml (nur Ziffern übernommen). Kommt auch von
# außen, darum nur über die Umgebung in Rezepten (siehe Kopf).
PYTHON_MINIMUM   := $(shell sed -nE 's/^requires-python *= *">= *([0-9]+\.[0-9]+)".*/\1/p' pyproject.toml 2>/dev/null)
PYTHON_BOOTSTRAP ?= python$(PYTHON_MINIMUM)
export PYTHON_BOOTSTRAP
VENV := .venv
# Abhängigkeitsdateien der Entwicklungs-venv; requirements-dev.txt bindet die
# des Docker-Hub-Werkzeugs ein. Ist eine neuer als die Stempeldatei, gilt die
# Einrichtung als veraltet.
VENV_REQUIREMENTS := requirements-dev.txt src/python/dockerhub-readme.requirements.txt pyproject.toml
# deno aus der venv (Abhängigkeit in pyproject.toml) vorn im PATH. Ein eigener
# Ordner mit nur dem deno-Link, damit Python und pytest der venv nichts verdecken.
VENV_TOOLS := $(VENV)/tools
export PATH := $(CURDIR)/$(VENV_TOOLS):$(PATH)

# ─── Hilfe ───────────────────────────────────────────────────────────────────

# Liste der Makefiles unausgewertet über die Umgebung (siehe Kopf).
export HELP_FILES = $(value MAKEFILE_LIST)

# Kopfzeilen ohne Theme: ohne BashLib und mit einer BashLib vor showMakeHeader
# (vor v0.7.0), deren showMakeHelp --project noch nicht kennt.
PLAIN_HEADER = echo; echo "Please use \`make <target>' where <target> is one of"; echo; \
	echo "Project: $${PROJECT_NAME}"

# Eine Beschreibung sagt, was nach dem Target anders ist; den Ablauf beschreibt
# docs/development.md. showMakeHelp (make.lib.sh) gibt mit --project die
# Kopfzeilen im Theme aus und füllt {major}, {minor} und
# {patch} der tag-* mit „<jetzt> → <danach>“ aus semVerNext, ohne Version mit
# einem lesbaren Ersatz; kurz gehalten, damit tag-minor auch bei
# 99.99.99 → 99.100.0 in 100 Zeichen passt.
.PHONY: help
help: ## Alle verfügbaren Befehle anzeigen
	@if [[ -r "$${BASH_LIBS}/make.lib.sh" ]]; then \
		source "$${BASH_LIBS}/make.lib.sh"; \
		bump() { local ver next; ver=$$(readProjectVersion 2>/dev/null) && next=$$(semVerNext "$$1" 2>/dev/null) \
			&& printf '%s=%s → %s' "$$1" "$$ver" "$$next" || printf '%s=der nächsten Version' "$$1"; }; \
		if declare -F showMakeHeader >/dev/null; then set -- --project "$${PROJECT_NAME}"; \
		else $(PLAIN_HEADER); set --; fi; \
		showMakeHelp "$$@" \
			--set "$$(bump major)" --set "$$(bump minor)" --set "$$(bump patch)" $${HELP_FILES}; \
	else \
		$(PLAIN_HEADER); \
		$(PLAIN_HELP); \
	fi

.PHONY: info
info: ## Pfade, BashLib und Python-Umgebung dieser Arbeitskopie anzeigen
	@echo
	@printf '    %-16s = %s\n' \
		'PROJECT_NAME' "$${PROJECT_NAME}" \
		'WORKSPACE' "$${WORKSPACE}" \
		'PROJECT_TOOLS' "$${PROJECT_TOOLS}" \
		'BASH_LIBS' "$${BASH_LIBS:-nicht gefunden (make setup)}" \
		'PYTHON_BOOTSTRAP' "$${PYTHON_BOOTSTRAP}"
	@echo

# Repo-Adresse (https) und letzter Release-Tag (v[0-9]*) aus repo-info
# (docs/tools/repo-info.md): Nichts davon steht fest im Makefile, und die
# Ausgaben enthalten nur erlaubte Zeichen, auch der Ersatz ohne Remote bzw. Tag.
# Relativer Pfad: make läuft im Arbeitsverzeichnis, dessen Pfad nie in Shell-Text kommt.
REPO_URL    := $(shell src/bash/repo-info.sh --url)
RELEASE_TAG := $(shell src/bash/repo-info.sh --release-tag)

# Zeilen „## Titel“ und „Beschriftung<TAB>Wert“ für showMakeHints (make.lib.sh);
# REPO_URL und RELEASE_TAG enthalten nur erlaubte Zeichen (repo-info).
.PHONY: hints
hints: ## Links, Installation und Tipps für die tägliche Arbeit
	@{ printf '## %s\n' 'Links'; \
	   printf '%s\t%s\n' 'Repository' '$(REPO_URL)' 'Letzter Release' '$(RELEASE_TAG)'; \
	   printf '## %s\n' 'Installieren'; \
	   printf '%s\t%s\n' \
		'Release per pipx' "$(if $(findstring ://,$(REPO_URL)),pipx install 'git+$(REPO_URL).git@$(RELEASE_TAG)',$(REPO_URL))" \
		'Diese Arbeitskopie' 'make install' \
		'Ohne Installation' "PROJECT_TOOLS=$${WORKSPACE_SQ}/src"; \
	   printf '## %s\n' 'Im Alltag'; \
	   printf '%s\t%s\n' \
		'Vor dem Commit' 'make check' \
		'Einzelne Tests' "make test-python ARGS='-k changelog'" \
		'Nach make tag-*' 'git push --follow-tags' \
		'Alle Werkzeuge' 'projecttools --help'; \
	 } | if [[ -r "$${BASH_LIBS}/make.lib.sh" ]]; then \
		source "$${BASH_LIBS}/make.lib.sh" && showMakeHints; \
	 else \
		$(PLAIN_HINTS); \
	 fi

# ─── Precheck ────────────────────────────────────────────────────────────────

# Ohne `##`: nicht in der Hilfe, läuft aber als Abhängigkeit von status,
# version, tags und tag-*.
.PHONY: precheck
precheck:
	$(require_bash_libs)

# ─── Setup ───────────────────────────────────────────────────────────────────

##@ Setup

# Idempotent: Die .venv wird nur neu abgeglichen, wenn eine Abhängigkeitsdatei
# neuer ist als die Stempeldatei. Legt keine Links auf Bibliotheks-Repos an.
.PHONY: setup
setup: $(VENV)/.installed ## Einrichten: .venv mit Prüfwerkzeugen und BashLib, pre-commit-Hook
	@git config core.hooksPath .githooks
	@lib="$${BASH_LIBS:-$$($(VENV)/bin/bashlib-path 2>/dev/null)}"; \
	$(STATUS); \
	if [[ -r "$$lib/tools.lib.sh" ]]; then \
		status ✓ "BashLib: $$lib" OK; \
	else \
		status ⚠ "BashLib nicht gefunden — help und hints schlicht; version, tags, tag-* und die Bash-Tests brauchen sie" WARN; \
	fi

# Befehle des Pakets nur aus [project.scripts] in pyproject.toml, für die
# Meldung von install; nur Namen aus erlaubten Zeichen.
export PACKAGE_CMDS := $(shell awk -F' *= *' '/^\[/ { s = $$0; next } s == "[project.scripts]" && NF > 1 { print $$1 }' pyproject.toml 2>/dev/null | grep -xE '[A-Za-z0-9._-]+')

# Installiert diese Arbeitskopie editierbar mit pipx: Die Befehle zeigen danach
# auf src/ dieses Checkouts und ersetzen eine Installation per Release-Tag.
# Neue Befehle legt pipx nur beim Installieren an; danach erneut aufrufen.
.PHONY: install
install: ## Befehle aus dieser Arbeitskopie auf dem Rechner (pipx, editierbar)
	@$(STATUS); command -v pipx >/dev/null || { status ✗ "pipx fehlt: https://pipx.pypa.io" ERR >&2; exit 1; }
	@$(STATUS); if output=$$(pipx install -e --force "$${WORKSPACE}" 2>&1); then \
		status ✓ "$${PACKAGE_CMDS// /, } aus $${WORKSPACE}" OK; \
	else \
		printf '%s\n' "$$output" >&2; \
		status ✗ "pipx install fehlgeschlagen" ERR >&2; exit 1; \
	fi

# Stempeldatei: nur setup legt sie an. Nicht .venv/bin/python als Ziel nehmen;
# es ist ein Link aufs System-Python und hätte dessen Zeitstempel.
$(VENV)/.installed: $(VENV_REQUIREMENTS)
	@$(STATUS); command -v "$${PYTHON_BOOTSTRAP}" >/dev/null || { status ✗ "$${PYTHON_BOOTSTRAP} fehlt (PYTHON_BOOTSTRAP=… überschreibt)" ERR >&2; exit 1; }
	@test -x $(VENV)/bin/python || "$${PYTHON_BOOTSTRAP}" -m venv $(VENV)
	@$(STATUS); $(VENV)/bin/python -m pip install -q --disable-pip-version-check -r requirements-dev.txt || { \
		status ✗ "Pakete nicht installiert: Netz und Paketindex prüfen; BashLib kommt über den Tag in pyproject.toml aus dem lokalen BashLib-Repo" ERR >&2; \
		exit 1; }
	@mkdir -p $(VENV_TOOLS) && if [[ -x $(VENV)/bin/deno ]]; then ln -sfn ../bin/deno $(VENV_TOOLS)/deno; fi
	@touch "$@"

# Prüf-Targets richten nichts ein; setup ist der einzige Weg (worktree_setup).
.PHONY: require-setup
require-setup:
	@$(STATUS); $(MAKE) --no-print-directory -q $(VENV)/.installed 2>/dev/null || { \
		status ✗ "Nicht eingerichtet oder veraltet: make setup" ERR >&2; \
		exit 1; }

# ─── Status ──────────────────────────────────────────────────────────────────

##@ Status

.PHONY: status
status: precheck ## Git-Stand des Repos und offene Blocker-Issues — Maintainer
	@bash "$${PROJECT_TOOLS}/bash/repo-status.sh" --show

# ─── Tests ───────────────────────────────────────────────────────────────────

##@ Tests

# Voller Prüflauf, auch für agent-lessons (integration_check: make check).
# require-setup zuerst, damit ohne Einrichtung nichts anläuft.
.PHONY: check
check: require-setup test lint ## Alles prüfen wie vor einer Übergabe: Doku, Tests, Lint

.PHONY: test
test: docs-check require-setup test-bash test-deno test-python ## Doku und alle Tests prüfen (Bash, Deno, Python)

.PHONY: docs-check
docs-check: ## Nutzerdoku gegen den Code prüfen (Links, Befehle, Variablen)
	@"$${PROJECT_TOOLS}/bash/docs-check.sh" --run

.PHONY: test-bash
test-bash: ## Nur die Bash-Tests
	@./scripts/test-bash.sh --run

# Die Skripte müssen auch unter /bin/bash 3.2 (macOS) laufen.
.PHONY: test-bash32
test-bash32: ## Nur die Bash-Tests, unter /bin/bash 3.2 (macOS)
	@./scripts/test-bash.sh --bash32

.PHONY: test-deno
test-deno: ## Nur die Deno-Tests (docs-check)
	@deno test --allow-read --allow-write --allow-run=git,deno tests/deno/

.PHONY: test-python
test-python: require-setup ## Nur die Python-Tests  [ARGS="-k name"]
	@$(VENV)/bin/python -m pytest -q tests/python $(ARGS)

# Shellcheck nur für Bash-Skripte: changelog.sh und dockerhub-readme.sh sind
# Links auf den Python-Einstieg py-run.py.
.PHONY: lint
lint: require-setup ## Stil- und Fehlerprüfung: Shellcheck, deno lint, Ruff
	@grep -lE '^#!/usr/bin/env bash' src/bash/*.sh tests/bash/*.sh scripts/*.sh .githooks/* | xargs shellcheck
	@deno lint -q
	@$(VENV)/bin/ruff check -q src/python tests/python
	@$(STATUS); status ✓ "Lint sauber" OK

# Löscht nur Erzeugtes (Caches, Reste von Paket-Builds); .venv bleibt.
.PHONY: clean
clean: ## Caches und Build-Reste löschen; .venv bleibt
	@find src tests -type d \( -name __pycache__ -o -name '*.egg-info' \) -prune -exec rm -rf {} +
	@rm -rf .pytest_cache .ruff_cache build
	@$(STATUS); status ✓ "aufgeräumt" OK

# ─── Versionierung ───────────────────────────────────────────────────────────

# Nach versioning-conventions (templates/versioning.mk): Die Version steht in
# pyproject.toml; lesen, anzeigen und erhöhen nur über BashLib
# (showProjectVersion, showReleaseTags, semVerNext, semVerBump). Den Ablauf
# eines Releases beschreibt docs/development.md.

##@ Versionierung

.PHONY: version
version: precheck ## Version in pyproject.toml und letzter Release-Tag — Maintainer
	@echo
	@source "$${BASH_LIBS}/tools.lib.sh" && showProjectVersion
	@echo

.PHONY: tags
tags: precheck ## Die letzten 10 Release-Tags mit Nachricht — Maintainer
	@echo
	@source "$${BASH_LIBS}/tools.lib.sh" && showReleaseTags 10
	@echo

.PHONY: changelog
changelog: ## CHANGELOG.md aus Tags und Commits neu schreiben, ohne Commit
	@"$${PROJECT_TOOLS}/bash/changelog.sh" --generate

.PHONY: tag-major tag-minor tag-patch
tag-major: ## Release {major}, inkompatibel  [MSG="..."] — Maintainer
tag-minor: ## Release {minor}, neue Funktion  [MSG="..."] — Maintainer
tag-patch: ## Release {patch}, Korrektur  [MSG="..."] — Maintainer

# Sprache von CHANGELOG.md, unabhängig von der Locale der Shell (changelog folgt
# sonst LANG). Überschreiben: make tag-patch CHANGELOG_LANGUAGE=de
CHANGELOG_LANGUAGE ?= en
export CHANGELOG_LANGUAGE

# Ein Rezept für alle Stufen, nur auf master und alles lokal: version-bump hebt
# Version und Tag (docs/tools/version-bump.md), dann der Changelog-Commit, zuletzt
# develop vorspulen; jeder Commit nach dem Vorspulen blockierte develop wieder.
# Veröffentlicht wird mit git push --follow-tags.
tag-major tag-minor tag-patch: precheck
	@"$${PROJECT_TOOLS}/bash/version-bump.sh" "$(patsubst tag-%,%,$@)" --message "$${MSG:-}"
	@LANGUAGE="$${CHANGELOG_LANGUAGE}" "$${PROJECT_TOOLS}/bash/changelog.sh" --commit
	@"$${PROJECT_TOOLS}/bash/version-bump.sh" --fast-forward
