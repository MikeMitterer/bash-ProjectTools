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

# MakeLib ist optional und kommt nur aus der Umgebung (DEV_MAKE); sonst gelten
# die Ersatzfarben.
-include $(DEV_MAKE)/colours.mk

YELLOW ?= $(shell printf "\033[38;5;3m")
GREEN  ?= $(shell printf "\033[38;5;2m")
BLUE   ?= $(shell printf "\033[38;5;6m")
ORANGE ?= $(shell printf "\033[38;5;214m")
RED    ?= $(shell printf "\033[38;5;1m")
RESET  ?= $(shell printf "\033[0m")
THEME_COLOR_GROUP   ?= $(YELLOW)
THEME_COLOR_TARGET  ?= $(BLUE)
THEME_COLOR_DESC    ?= $(GREEN)
THEME_COLOR_SERVER  ?= $(ORANGE)
THEME_COLOR_DANGER  ?= $(RED)
THEME_INDENT_GROUP  ?= $(shell printf '%2s' '')
THEME_INDENT_TARGET ?= $(shell printf '%7s' '')
THEME_WIDTH_TARGET  ?= 22
THEME_COLUMN_GAP    ?= 1

# Kennzeichnet in der Hilfe Targets, die BashLib brauchen. In der
# Target-Beschreibung steht dafür am Ende „— Maintainer“.
MAINTAINER_MARK = $(THEME_COLOR_DANGER)[Maintainer]$(THEME_COLOR_DESC)

# Prüft vor Maintainer-Targets, ob BashLib vorhanden ist.
define require_bash_libs
	@test -r "$${BASH_LIBS}/version.lib.sh" || { \
		echo -e "  $(RED)✗$(RESET) Nur für Maintainer: benötigt BashLib ($(YELLOW)BASH_LIBS$(RESET))." >&2; \
		echo -e "    $(YELLOW)make setup$(RESET) installiert sie in die .venv, oder BASH_LIBS auf deren src setzen." >&2; \
		exit 1; }
endef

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

# Eine Beschreibung sagt, was nach dem Target anders ist; den Ablauf beschreibt
# docs/development.md. Die Platzhalter {major}, {minor} und {patch} der tag-*
# füllt semVerNext aus BashLib mit „<jetzt> → <danach>“, ohne BashLib ein
# lesbarer Ersatz; kurz gehalten, damit tag-minor auch bei 99.99.99 → 99.100.0
# in 100 Zeichen passt.
.PHONY: help
help: ## Alle verfügbaren Befehle anzeigen
	@echo
	@echo "Please use \`make <$(THEME_COLOR_GROUP)target$(RESET)>' where <target> is one of"
	@echo
	@echo "Project: $(THEME_COLOR_GROUP)$${PROJECT_NAME}$(RESET)"
	@set -o pipefail; source "$${BASH_LIBS}/version.lib.sh" 2>/dev/null; \
	 bump() { local ver next; ver=$$(readProjectVersion 2>/dev/null) && next=$$(semVerNext "$$1" 2>/dev/null) \
	   && printf '%s → %s' "$$ver" "$$next" || printf 'der nächsten Version'; }; \
	 grep -hE '^(##@|[a-zA-Z0-9_-]+:.*?##[RD]? )' $${HELP_FILES} | \
	  awk -v major="$$(bump major)" -v minor="$$(bump minor)" -v patch="$$(bump patch)" 'BEGIN {FS = ":.*##[RD]? "}; \
	    { desc = $$2; sub(/ — Maintainer$$/, " $(MAINTAINER_MARK)", desc); \
	      gsub(/\{major\}/, major, desc); gsub(/\{minor\}/, minor, desc); gsub(/\{patch\}/, patch, desc) }; \
	    /^##@/ { printf "\n$(THEME_INDENT_GROUP)$(THEME_COLOR_GROUP)%s$(RESET)\n", substr($$0, 4); next }; \
	    /##D /  { printf "$(THEME_INDENT_TARGET)$(THEME_COLOR_DANGER)%-$(THEME_WIDTH_TARGET)s%$(THEME_COLUMN_GAP)s$(THEME_COLOR_DESC)%s$(RESET)\n", $$1, "", desc; next }; \
	    /##R /  { printf "$(THEME_INDENT_TARGET)$(THEME_COLOR_SERVER)%-$(THEME_WIDTH_TARGET)s%$(THEME_COLUMN_GAP)s$(THEME_COLOR_DESC)%s$(RESET)\n", $$1, "", desc; next }; \
	    /## /   { printf "$(THEME_INDENT_TARGET)$(THEME_COLOR_TARGET)%-$(THEME_WIDTH_TARGET)s%$(THEME_COLUMN_GAP)s$(THEME_COLOR_DESC)%s$(RESET)\n", $$1, "", desc }'
	@echo

.PHONY: info
info: ## Pfade, BashLib und Python-Umgebung dieser Arbeitskopie anzeigen
	@echo
	@printf '    $(YELLOW)%-16s$(RESET) = $(BLUE)%s$(RESET)\n' \
		'PROJECT_NAME' "$${PROJECT_NAME}" \
		'WORKSPACE' "$${WORKSPACE}" \
		'PROJECT_TOOLS' "$${PROJECT_TOOLS}" \
		'BASH_LIBS' "$${BASH_LIBS:-nicht gefunden (make setup)}" \
		'DEV_MAKE' "$${DEV_MAKE:-nicht gesetzt (Ersatzfarben)}" \
		'PYTHON_BOOTSTRAP' "$${PYTHON_BOOTSTRAP}"
	@echo

# Repo-Adresse (https) und letzter Release-Tag (v[0-9]*) aus repo-info
# (docs/tools/repo-info.md): Nichts davon steht fest im Makefile, und die
# Ausgaben enthalten nur erlaubte Zeichen, auch der Ersatz ohne Remote bzw. Tag.
# Relativer Pfad: make läuft im Arbeitsverzeichnis, dessen Pfad nie in Shell-Text kommt.
REPO_URL    := $(shell src/bash/repo-info.sh --url)
RELEASE_TAG := $(shell src/bash/repo-info.sh --release-tag)

# Eine Zeile für hints: Beschriftung, auf THEME_WIDTH_TARGET Zeichen aufgefüllt,
# dann der Wert. printf füllt nach Bytes auf; die Breite zählt deshalb Zeichen
# (UTF-8-Folgebytes zählen nicht, unabhängig von der Locale). Aufruf:
# $(call hint_row,Beschriftung,Wert), ohne Komma in den Werten.
hint_row = label="$(1)"; \
	chars=$$(printf '%s' "$$label" | LC_ALL=C tr -d '\200-\277' | wc -c); \
	printf "$(THEME_INDENT_TARGET)$(THEME_COLOR_TARGET)%s$(RESET)%*s$(THEME_COLOR_DESC)%s$(RESET)\n" \
		"$$label" $$(( $(THEME_WIDTH_TARGET) - chars + $(THEME_COLUMN_GAP) )) "" "$(2)"

.PHONY: hints
hints: ## Links, Installation und Tipps für die tägliche Arbeit
	@echo
	@echo "$(THEME_INDENT_GROUP)$(THEME_COLOR_GROUP)Links$(RESET)"
	@$(call hint_row,Repository,$(REPO_URL))
	@$(call hint_row,Letzter Release,$(RELEASE_TAG))
	@echo
	@echo "$(THEME_INDENT_GROUP)$(THEME_COLOR_GROUP)Installieren$(RESET)"
	@$(call hint_row,Release per pipx,$(if $(findstring ://,$(REPO_URL)),pipx install 'git+$(REPO_URL).git@$(RELEASE_TAG)',$(REPO_URL)))
	@$(call hint_row,Diese Arbeitskopie,make install)
	@$(call hint_row,Ohne Installation,PROJECT_TOOLS=$${WORKSPACE_SQ}/src)
	@echo
	@echo "$(THEME_INDENT_GROUP)$(THEME_COLOR_GROUP)Im Alltag$(RESET)"
	@$(call hint_row,Vor dem Commit,make check)
	@$(call hint_row,Einzelne Tests,make test-python ARGS='-k changelog')
	@$(call hint_row,Nach make tag-*,git push --follow-tags)
	@$(call hint_row,Alle Werkzeuge,projecttools --help)
	@echo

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
	if [[ -r "$$lib/tools.lib.sh" ]]; then \
		echo -e "  $(GREEN)✓$(RESET) BashLib: $$lib"; \
	else \
		echo -e "  $(YELLOW)⚠$(RESET) BashLib nicht gefunden — nur Maintainer-Targets und Bash-Tests brauchen sie"; \
	fi

# Befehle des Pakets nur aus [project.scripts] in pyproject.toml, für die
# Meldung von install; nur Namen aus erlaubten Zeichen.
export PACKAGE_CMDS := $(shell awk -F' *= *' '/^\[/ { s = $$0; next } s == "[project.scripts]" && NF > 1 { print $$1 }' pyproject.toml 2>/dev/null | grep -xE '[A-Za-z0-9._-]+')

# Installiert diese Arbeitskopie editierbar mit pipx: Die Befehle zeigen danach
# auf src/ dieses Checkouts und ersetzen eine Installation per Release-Tag.
# Neue Befehle legt pipx nur beim Installieren an; danach erneut aufrufen.
.PHONY: install
install: ## Befehle aus dieser Arbeitskopie auf dem Rechner (pipx, editierbar)
	@command -v pipx >/dev/null || { \
		echo -e "  $(RED)✗$(RESET) pipx fehlt: $(YELLOW)https://pipx.pypa.io$(RESET)" >&2; exit 1; }
	@if output=$$(pipx install -e --force "$${WORKSPACE}" 2>&1); then \
		echo -e "  $(GREEN)✓$(RESET) $${PACKAGE_CMDS// /, } aus $${WORKSPACE}"; \
	else \
		printf '%s\n' "$$output" >&2; \
		echo -e "  $(RED)✗$(RESET) pipx install fehlgeschlagen" >&2; exit 1; \
	fi

# Stempeldatei: nur setup legt sie an. Nicht .venv/bin/python als Ziel nehmen;
# es ist ein Link aufs System-Python und hätte dessen Zeitstempel.
$(VENV)/.installed: $(VENV_REQUIREMENTS)
	@command -v "$${PYTHON_BOOTSTRAP}" >/dev/null || { echo -e "  $(RED)✗$(RESET) $${PYTHON_BOOTSTRAP} fehlt (PYTHON_BOOTSTRAP=… überschreibt)" >&2; exit 1; }
	@test -x $(VENV)/bin/python || "$${PYTHON_BOOTSTRAP}" -m venv $(VENV)
	@$(VENV)/bin/python -m pip install -q --disable-pip-version-check -r requirements-dev.txt || { \
		echo -e "  $(RED)✗$(RESET) Pakete nicht installiert: Netz und Paketindex prüfen; BashLib kommt über den Tag in pyproject.toml aus dem lokalen BashLib-Repo" >&2; \
		exit 1; }
	@mkdir -p $(VENV_TOOLS) && if [[ -x $(VENV)/bin/deno ]]; then ln -sfn ../bin/deno $(VENV_TOOLS)/deno; fi
	@touch "$@"

# Prüf-Targets richten nichts ein; setup ist der einzige Weg (worktree_setup).
.PHONY: require-setup
require-setup:
	@$(MAKE) --no-print-directory -q $(VENV)/.installed 2>/dev/null || { \
		echo -e "  $(RED)✗$(RESET) Nicht eingerichtet oder veraltet: $(YELLOW)make setup$(RESET)" >&2; \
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
	@echo -e "  $(GREEN)✓$(RESET) Lint sauber"

# Löscht nur Erzeugtes (Caches, Reste von Paket-Builds); .venv bleibt.
.PHONY: clean
clean: ## Caches und Build-Reste löschen; .venv bleibt
	@find src tests -type d \( -name __pycache__ -o -name '*.egg-info' \) -prune -exec rm -rf {} +
	@rm -rf .pytest_cache .ruff_cache build
	@echo -e "  $(GREEN)✓$(RESET) aufgeräumt"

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
