SHELL := bash

.DEFAULT_GOAL := help

# MSG für make tag-* unausgewertet übernehmen, vor dem ersten $(shell …): Make
# exportiert Variablen von der Kommandozeile und wertet sie dabei aus, aus $HOME
# würde OME und $(shell …) liefe. Im Rezept nur als "$${MSG:-}".
override MSG := $(value MSG)
export MSG

WORKSPACE    := $(CURDIR)
WORKSPACE_SQ := '$(subst ','\'',$(WORKSPACE))'
PROJECT_NAME := $(shell basename -- $(WORKSPACE_SQ))
# Werte von außen (Pfad, Umgebung) nur über die Umgebung in Rezepte geben, nie als $(VAR).
export WORKSPACE WORKSPACE_SQ PROJECT_NAME

# Dieses Repo ist selbst ProjectTools: Die Targets nehmen immer die Skripte aus
# diesem Checkout, nicht die installierten Befehle oder ein PROJECT_TOOLS aus
# der Umgebung. Darum gibt es hier kein require-tools. Im pre-commit-Hook ist
# das der vorgemerkte Stand.
export PROJECT_TOOLS := $(WORKSPACE)/src

# DevTools-Tag für den Starter (Konzept DevTools T-20): Das einmal je Rechner
# installierte devtools gibt an DEVTOOLS_TAG weiter, wenn es abweicht.
include .dev-tools.conf.sh
# Bricht ab, wenn der Starter fehlt, und nennt seinen Installationsbefehl mit
# Quelle und Tag aus .dev-tools.conf.sh. Im Rezept: @$(REQUIRE_STARTER)
REQUIRE_STARTER = $(STATUS); command -v devtools >/dev/null || { \
	status ✗ "devtools fehlt: pipx install '$(DEVTOOLS_SOURCE)@$(DEVTOOLS_TAG)'" ERR >&2; exit 1; }

# BashLib ist Voraussetzung. Ein gesetztes BASH_LIBS geht vor, sonst
# bashlib-path aus dem PATH (BashLib per pipx installiert), sonst aus der .venv
# (make setup installiert BashLib über pyproject.toml).
ifndef BASH_LIBS
BASH_LIBS := $(shell bashlib-path 2>/dev/null || { test -x .venv/bin/bashlib-path && .venv/bin/bashlib-path; })
endif
export BASH_LIBS

# Installationsbefehl für BashLib per pipx, mit dem Tag aus pyproject.toml (nur
# erlaubte Zeichen übernommen); für hints, setup und require-setup.
BASHLIB_TAG := $(shell sed -nE 's/^ *"mmit-bashlib @ [^@]*@([A-Za-z0-9.+_-]+)",?$$/\1/p' pyproject.toml 2>/dev/null)
export BASHLIB_INSTALL := pipx install 'git+https://github.com/MikeMitterer/bash-lib.git@$(BASHLIB_TAG)'

# Ausgabe im CLI-Theme nur über BashLib: make.lib.sh für help, info, hints,
# version und tags, cli.lib.sh für Statuszeilen. Farben und Abstände holt BashLib
# selbst aus dem Theme von CLITheme; das Makefile kennt kein Theme. BashLib und
# clitheme sind Voraussetzung; eine schlichte Ausgabe gibt es nur für die
# Meldungen vor make setup (STATUS).

# Statuszeile „✓ Text“ über printThemeStatus, ohne BashLib schlicht. Nur für
# Rezepte, die vor make setup laufen und BashLib dann noch nicht haben (setup,
# $(VENV)/.installed, REQUIRE_MAKE_LIB, clean); sie melden so auch das Fehlen
# von BashLib selbst. Nach require-setup direkt printThemeStatus aus cli.lib.sh.
# Im Rezept: @$(STATUS); status ✓ "Text" OK   (Rolle OK, WARN oder ERR; Werte über die Umgebung)
STATUS = status() { \
	if [[ -r "$${BASH_LIBS}/cli.lib.sh" ]] && source "$${BASH_LIBS}/cli.lib.sh" 2>/dev/null; \
	then printThemeStatus "$$@"; else printf '  %s %s\n' "$$1" "$$2"; fi; }

# Meldung, wenn BashLib fehlt: Befund, darunter der Installationsbefehl.
BASHLIB_MISSING = status ✗ "BashLib fehlt: per pipx installieren oder BASH_LIBS setzen, dann make setup" ERR; \
	printf '       %s\n' "$${BASHLIB_INSTALL}"

# Bricht ab, wenn make.lib.sh fehlt; vor make setup kann BashLib noch fehlen.
# Im Rezept: @$(STATUS); $(REQUIRE_MAKE_LIB)
REQUIRE_MAKE_LIB = [[ -r "$${BASH_LIBS}/make.lib.sh" ]] || { $(BASHLIB_MISSING); exit 1; } >&2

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

# help, info, hints, version und tags laden make.lib.sh über BASH_ENV in jede
# Rezeptzeile; so ergibt eine Rezeptzeile eine Ausgabezeile. Bash wertet
# BASH_ENV aus, darum der Verweis auf BASH_LIBS statt des Pfads; ein $(…) im
# Pfad bleibt Text.
help info hints version tags: export BASH_ENV := $${BASH_LIBS}/make.lib.sh

# Eine Beschreibung sagt, was nach dem Target anders ist; den Ablauf beschreibt
# docs/development.md. showMakeTargets füllt {major}, {minor} und {patch} der
# tag-* mit „<jetzt> → <danach>“; kurz gehalten, damit tag-minor auch bei
# 99.99.99 → 99.100.0 in 100 Zeichen passt.
.PHONY: help
help: ## Alle verfügbaren Befehle anzeigen
	@showMakeHeader "$${PROJECT_NAME}"
	@showMakeTargets $${HELP_FILES}

.PHONY: info
info: ## Pfade, BashLib und Python-Umgebung dieser Arbeitskopie anzeigen
	@echo
	@printMakeValue PROJECT_NAME     "$${PROJECT_NAME}"
	@printMakeValue WORKSPACE        "$${WORKSPACE}"
	@printMakeValue PROJECT_TOOLS    "$${PROJECT_TOOLS}"
	@printMakeValue BASH_LIBS        "$${BASH_LIBS}"
	@printMakeValue PYTHON_BOOTSTRAP "$${PYTHON_BOOTSTRAP}"
	@echo

# Repo-Adresse (https) und letzter Release-Tag (v[0-9]*) aus repo-info
# (docs/tools/repo-info.md): Nichts davon steht fest im Makefile, und die
# Ausgaben enthalten nur erlaubte Zeichen, auch der Ersatz ohne Remote bzw. Tag.
# Relativer Pfad: make läuft im Arbeitsverzeichnis, dessen Pfad nie in Shell-Text kommt.
# repo-info braucht BashLib; vor make setup bleiben beide leer, ohne rohe Fehler
# bei jedem make-Aufruf (hints braucht BashLib ohnehin).
REPO_URL    := $(shell src/bash/repo-info.sh --url 2>/dev/null)
RELEASE_TAG := $(shell src/bash/repo-info.sh --release-tag 2>/dev/null)

# REPO_URL und RELEASE_TAG enthalten nur erlaubte Zeichen (repo-info).
.PHONY: hints
hints: ## Links, Installation und Tipps für die tägliche Arbeit
	@printMakeHeading "Links"
	@printMakeValue   "Repository"        '$(REPO_URL)'
	@printMakeValue   "Letzter Release"   '$(RELEASE_TAG)'
	@printMakeHeading "Installieren"
	@printMakeValue   "Release per pipx"  "$(if $(findstring ://,$(REPO_URL)),pipx install 'git+$(REPO_URL).git@$(RELEASE_TAG)',$(REPO_URL))"
	@printMakeValue   "BashLib per pipx"  "$${BASHLIB_INSTALL}"
	@printMakeValue   "Diese Arbeitskopie" "make install"
	@printMakeValue   "Ohne Installation" "PROJECT_TOOLS=$${WORKSPACE_SQ}/src"
	@printMakeHeading "Im Alltag"
	@printMakeValue   "Einrichten"        "make setup"
	@printMakeValue   "Vor dem Commit"    "make check"
	@printMakeValue   "Einzelne Tests"    "make test-python ARGS='-k changelog'"
	@printMakeValue   "Nach make tag-*"   "git push --follow-tags"
	@printMakeValue   "Alle Werkzeuge"    "projecttools --help"
	@echo

# ─── Setup ───────────────────────────────────────────────────────────────────

##@ Setup

# Installiert diese Arbeitskopie editierbar mit pipx (installEditablePackage aus
# BashLib make.lib.sh): Die Befehle zeigen danach auf src/ dieses Checkouts und
# ersetzen eine Installation per Release-Tag. Neue Befehle legt pipx nur beim
# Installieren an; danach erneut aufrufen.
.PHONY: install
install: ## Befehle dieser Arbeitskopie überall nutzbar; Änderungen wirken sofort
	@$(STATUS); $(REQUIRE_MAKE_LIB)
	@source "$${BASH_LIBS}/make.lib.sh" && installEditablePackage "$${WORKSPACE}"

# Idempotent: Die .venv wird nur neu abgeglichen, wenn eine Abhängigkeitsdatei
# neuer ist als die Stempeldatei. Legt keine Links auf Bibliotheks-Repos an.
.PHONY: setup
setup: $(VENV)/.installed ## Zum Entwickeln einrichten: Prüfwerkzeuge, BashLib, Git-Hook
	@git config core.hooksPath .githooks
	@lib="$${BASH_LIBS:-$$($(VENV)/bin/bashlib-path 2>/dev/null)}"; \
	$(STATUS); \
	if [[ -r "$$lib/tools.lib.sh" ]]; then \
		status ✓ "BashLib: $$lib" OK; \
	else \
		$(BASHLIB_MISSING); \
	fi

# Stempeldatei: nur setup legt sie an. Nicht .venv/bin/python als Ziel nehmen;
# es ist ein Link aufs System-Python und hätte dessen Zeitstempel.
$(VENV)/.installed: $(VENV_REQUIREMENTS)
	@$(REQUIRE_STARTER)
	@$(STATUS); command -v "$${PYTHON_BOOTSTRAP}" >/dev/null || { status ✗ "$${PYTHON_BOOTSTRAP} fehlt (PYTHON_BOOTSTRAP=… überschreibt)" ERR >&2; exit 1; }
	@test -x $(VENV)/bin/python || "$${PYTHON_BOOTSTRAP}" -m venv $(VENV)
	@# Über devtools exec: Mit rechnerlokaler Zuordnung kommt BashLib mit dem Tag aus
	@# pyproject.toml aus dem lokalen Repo, auch ungepusht; sonst von GitHub.
	@$(STATUS); devtools exec -- $(VENV)/bin/python -m pip install -q --disable-pip-version-check -r requirements-dev.txt || { \
		status ✗ "Pakete nicht installiert: Netz, Paketindex und den BashLib-Tag aus pyproject.toml prüfen" ERR >&2; \
		exit 1; }
	@mkdir -p $(VENV_TOOLS) && if [[ -x $(VENV)/bin/deno ]]; then ln -sfn ../bin/deno $(VENV_TOOLS)/deno; fi
	@touch "$@"

# Prüf-Targets richten nichts ein; setup ist der einzige Weg (worktree_setup).
# Ob der Stempel aktuell ist, prüft requireMakeSetup aus BashLib make.lib.sh;
# vor make setup kann BashLib noch fehlen.
.PHONY: require-setup
require-setup:
	@$(STATUS); $(REQUIRE_MAKE_LIB)
	@source "$${BASH_LIBS}/make.lib.sh" && requireMakeSetup --make "$(MAKE)" $(VENV)/.installed

# ─── Status ──────────────────────────────────────────────────────────────────

##@ Status

.PHONY: status
status: ## Git-Stand des Repos und offene Blocker-Issues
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

.PHONY: test-deno
test-deno: ## Nur die Deno-Tests (docs-check)
	@deno test --allow-read --allow-write --allow-run=git,deno,bash,script,clitheme --allow-env=TERM,BASH_LIBS,PATH tests/deno/ src/deno/clitheme/

.PHONY: test-python
test-python: require-setup ## Nur die Python-Tests  [ARGS="-k name"]
	@$(VENV)/bin/python -m pytest -q tests/python $(ARGS)

# Shellcheck nur für Bash-Skripte: changelog.sh und dockerhub-readme.sh sind
# Links auf den Python-Einstieg py-run.py.
.PHONY: lint
lint: require-setup ## Stil- und Fehlerprüfung: Shellcheck, deno lint, Ruff
	@grep -lE '^#!/usr/bin/env bash' src/bash/*.sh tests/bash/*.sh scripts/*.sh .githooks/* .dev-tools.conf.sh | xargs shellcheck
	@deno lint -q
	@$(VENV)/bin/ruff check -q src/python tests/python
	@source "$${BASH_LIBS}/cli.lib.sh" && printThemeStatus ✓ "Lint sauber" OK

# Löscht nur Erzeugtes (Caches, Reste von Paket-Builds); .venv bleibt.
.PHONY: clean
clean: ## Caches und Build-Reste löschen; .venv bleibt
	@find src tests -type d \( -name __pycache__ -o -name '*.egg-info' \) -prune -exec rm -rf {} +
	@rm -rf .pytest_cache .ruff_cache build dist
	@$(STATUS); status ✓ "aufgeräumt" OK

# ─── Paket ───────────────────────────────────────────────────────────────────

##@ Paket

# Paket für externe User: Wheel und sdist unter dist/; devtools prüft danach die
# Metadaten auf lokale Pfade (Fehler) und ungepushte Git-Tags (Hinweis), Konzept
# DevTools T-20. Den Ablauf beschreibt docs/development.md.
.PHONY: build
build: require-setup ## Paket für externe User unter dist/ bauen und prüfen
	@rm -rf dist
	@$(STATUS); out=$$($(VENV)/bin/python -m build --outdir dist . 2>&1) || { printf '%s\n' "$$out" >&2; \
		status ✗ "Paket nicht gebaut: Netz und Paketindex prüfen" ERR >&2; exit 1; }
	@$(REQUIRE_STARTER); devtools check-dist dist/*

# Wie ein externer User oder CI: frische venv, ohne rechnerlokale Zuordnung.
.PHONY: build-check
build-check: ## Gebautes Paket wie ein externer User installieren, ohne lokale Repos
	@./scripts/build-check.sh --run

# ─── Versionierung ───────────────────────────────────────────────────────────

# Nach versioning-conventions (templates/versioning.mk): Die Version steht in
# pyproject.toml; lesen, anzeigen und erhöhen nur über BashLib
# (showProjectVersion, showReleaseTags, semVerNext, semVerBump). Den Ablauf
# eines Releases beschreibt docs/development.md.

##@ Versionierung

.PHONY: version
version: ## Version in pyproject.toml und letzter Release-Tag
	@echo
	@showProjectVersion
	@echo

.PHONY: tags
tags: ## Die letzten 10 Release-Tags mit Nachricht
	@echo
	@showReleaseTags 10
	@echo

.PHONY: changelog
changelog: ## CHANGELOG.md aus Tags und Commits neu schreiben, ohne Commit
	@"$${PROJECT_TOOLS}/bash/changelog.sh" --generate

.PHONY: tag-major tag-minor tag-patch
tag-major: ## Release {major}, inkompatibel  [MSG="..."]
tag-minor: ## Release {minor}, neue Funktion  [MSG="..."]
tag-patch: ## Release {patch}, Korrektur  [MSG="..."]

# Sprache von CHANGELOG.md, unabhängig von der Locale der Shell (changelog folgt
# sonst LANG). Überschreiben: make tag-patch CHANGELOG_LANGUAGE=de
CHANGELOG_LANGUAGE ?= en
export CHANGELOG_LANGUAGE

# Ein Rezept für alle Stufen, nur auf master und alles lokal: tag-version hebt
# Version und Tag (docs/tools/tag-version.md), dann der Changelog-Commit, zuletzt
# develop vorspulen; jeder Commit nach dem Vorspulen blockierte develop wieder.
# Veröffentlicht wird mit git push --follow-tags.
tag-major tag-minor tag-patch:
	@"$${PROJECT_TOOLS}/bash/tag-version.sh" "$(patsubst tag-%,%,$@)" --message "$${MSG:-}"
	@LANGUAGE="$${CHANGELOG_LANGUAGE}" "$${PROJECT_TOOLS}/bash/changelog.sh" --commit
	@"$${PROJECT_TOOLS}/bash/tag-version.sh" --fast-forward
