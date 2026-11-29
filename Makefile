SHELL := bash

.DEFAULT_GOAL := help

# MSG für make tag-* unausgewertet übernehmen, vor dem ersten $(shell …): Make
# exportiert Variablen von der Kommandozeile und wertet sie dabei aus, aus $HOME
# würde OME und $(shell …) liefe. Im Rezept nur als "$${MSG:-}".
override MSG := $(value MSG)
export MSG
# ARGS für make test-python ebenso; im Rezept nur als $${ARGS:-}, als Worte ohne Shell-Text.
override ARGS := $(value ARGS)
export ARGS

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
# Alle Aufrufe über den Starter mit --project (Konzept DevTools T-43): Werkzeuge
# kommen nach .tools/ dieses Checkouts. Ohne die Git-Variablen eines Hooks, sonst
# klonte pip beim Weitergeben an den gepinnten Tag in den Index dieses Repos.
DEV_TOOLS := env -u GIT_INDEX_FILE -u GIT_DIR -u GIT_WORK_TREE devtools --project
# Bricht ab, wenn der Starter fehlt, und nennt seinen Installationsbefehl mit
# Quelle und Tag aus .dev-tools.conf.sh. Im Rezept: @$(REQUIRE_STARTER); $(DEV_TOOLS) …
REQUIRE_STARTER = $(STATUS); command -v devtools >/dev/null || { \
	status ✗ "devtools fehlt: pipx install '$(DEVTOOLS_SOURCE)@$(DEVTOOLS_TAG)'" ERR >&2; exit 1; }
# Paketname für install und uninstall, nur aus pyproject.toml (nur erlaubte Zeichen).
PACKAGE := $(shell sed -nE 's/^name *= *"([a-z0-9-]+)"$$/\1/p' pyproject.toml 2>/dev/null)

# BashLib ist Voraussetzung (q-12, Konzept DevTools T-20): ein gesetztes
# BASH_LIBS geht vor, sonst bashlib-path aus .tools/ dieses Checkouts, sonst aus
# der .venv. Die .venv bleibt Quelle, weil ProjectTools BashLib als Abhängigkeit
# in pyproject.toml führt: make setup installiert es dorthin, .tools/ bleibt dafür
# leer (q-34). Ein global installiertes zählt nicht, so gilt in jedem Worktree der
# Tag des Projekts. Mit = statt := (makefile-conventions, Standard-Header): make
# ermittelt den Wert je Target neu, so sieht ein Target nach require-bash-libs
# (make setup) BashLib im selben Lauf.
BASHLIB_PATH = { test -x .tools/bin/bashlib-path && .tools/bin/bashlib-path; } || \
	{ test -x .venv/bin/bashlib-path && .venv/bin/bashlib-path; }
# Geerbte Werte unausgewertet ($(value …)): Ein make setup aus einem Target erbt sie,
# und ein $(…) im Checkout-Pfad liefe sonst als Make-Code.
ifndef BASH_LIBS
BASH_LIBS = $(shell $(BASHLIB_PATH) 2>/dev/null)
else
override BASH_LIBS := $(value BASH_LIBS)
endif
export BASH_LIBS
# Bash-Libs von CLITheme (cli.lib.sh, make.lib.sh) für help, info, hints und
# Statuszeilen: ein gesetztes CLI_LIBS geht vor, sonst clilib-path aus .tools/
# (make setup, Tag in .dev-tools.conf.sh); mit = wie BASH_LIBS.
ifndef CLI_LIBS
CLI_LIBS = $(shell $(WORKSPACE_SQ)/.tools/bin/clilib-path 2>/dev/null)
else
override CLI_LIBS := $(value CLI_LIBS)
endif
export CLI_LIBS
# Theme einmal je make-Lauf statt je Rezeptzeile; ein geerbter Export gilt.
ifndef CLITHEME_EXPORT
CLITHEME_EXPORT := $(shell $(WORKSPACE_SQ)/.tools/bin/clitheme export --bash 2>/dev/null)
else
override CLITHEME_EXPORT := $(value CLITHEME_EXPORT)
endif
export CLITHEME_EXPORT

# Ausgabe im CLI-Theme über die Bash-Libs von CLITheme: make.lib.sh für help,
# cli.lib.sh für info, hints und Statuszeilen; das Makefile kennt kein Theme.
# Statuszeile „✓ Text“ über printThemeStatus, ohne CLITheme in .tools/ schlicht;
# so bleiben die Meldungen vor make setup lesbar (wie im Makefile von CLITheme).
# Im Rezept: @$(STATUS); status ✓ "Text" OK   (Rolle OK, WARN oder ERR; Werte über die Umgebung)
STATUS = status() { \
	if [[ -r "$${CLI_LIBS}/cli.lib.sh" ]] && source "$${CLI_LIBS}/cli.lib.sh" 2>/dev/null; \
	then printThemeStatus "$$@"; else printf '  %s %s\n' "$$1" "$$2"; fi; }

# Meldung, wenn BashLib fehlt: Vor make setup gibt es keins, ein globales zählt nicht.
BASHLIB_MISSING = status ✗ "BashLib fehlt, erst einrichten: make setup" ERR

# Hauptcheckout dieses Repositorys für einen kopierbaren Befehl, in einfachen
# Anführungszeichen ohne Backslash (' wird '"'"'): BashLib bis v0.10 gibt Meldungen
# mit printf %b aus, das \' verschluckte. Ohne Git scheitert mainCheckoutSq.
# Im Rezept: @$(MAIN_CHECKOUT_SQ); main=$$(mainCheckoutSq)
MAIN_CHECKOUT_SQ = mainCheckoutSq() { local common; \
	common=$$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1; \
	printf "'%s'" "$$(dirname "$$common" | sed "s/'/'\"'\"'/g")"; }

# Interpreter für die Entwicklungs-venv: python3 aus dem PATH, ein gesetztes
# PYTHON_BOOTSTRAP geht vor. Es kommt nur von außen und nur über die Umgebung in
# Rezepte (siehe Kopf); ohne Standardwert in make, damit py-run.py ohne
# PYTHON_BOOTSTRAP seine eigene Wahl trifft. Die Mindestversion nur aus
# requires-python in pyproject.toml (nur Ziffern übernommen).
PYTHON_MINIMUM := $(shell sed -nE 's/^requires-python *= *">= *([0-9]+\.[0-9]+)".*/\1/p' pyproject.toml 2>/dev/null)
export PYTHON_MINIMUM
# Setzt $$py auf den Interpreter, in derselben Rezeptzeile zu nutzen. Fehlt er oder
# ist er älter als requires-python, bricht es ab und sagt, dass ein neueres Python
# nötig ist. Im Rezept: @$(STATUS); $(REQUIRE_PYTHON); "$$py" …
REQUIRE_PYTHON = py="$${PYTHON_BOOTSTRAP:-python3}"; \
	found=$$("$$py" -c 'import sys; v = sys.version_info[:2]; print("%d.%d" % v); \
	sys.exit(v < tuple(map(int, sys.argv[1].split("."))))' "$${PYTHON_MINIMUM}" 2>/dev/null) || { \
	status ✗ "Python $${PYTHON_MINIMUM} oder neuer nötig, $$py ist $${found:-nicht installiert}$${found:+ ($$(command -v "$$py"))}: neueres Python installieren oder seinen Ordner im PATH vor /usr/bin stellen" ERR >&2; exit 1; }
# override: Ein make VENV=… lenkte das rm -rf beim Neubau sonst auf einen anderen Ordner.
override VENV := .venv
# Was setup herstellt und require-setup prüft; build hängt daran (Konzept DevTools T-43).
SETUP_STAMPS := $(VENV)/.installed
# Abhängigkeiten aus pyproject.toml ohne Version als eigener Stempel: devtools
# tstamp schreibt ihn nur, wenn sie sich ändern, so macht ein Versionssprung
# (make tag-*) die .venv nicht veraltet (T-98, DevTools T-60). Beim Einlesen,
# damit make --question (require-setup) den neuen Stand sieht.
DEPENDENCIES := $(VENV)/.dependencies
$(shell $(DEV_TOOLS) tstamp $(DEPENDENCIES) pyproject.toml 2>/dev/null)
# Abhängigkeiten der Entwicklungs-venv; requirements-dev.txt bindet die des
# Docker-Hub-Werkzeugs ein. Ist eine neuer als die Stempeldatei, gilt die
# Einrichtung als veraltet. Die Befehle (script-files samt Inhalt der Starter)
# zählt devtools tstamp mit: Die venv hat je Befehl eine Kopie des Starters.
VENV_REQUIREMENTS := requirements-dev.txt src/python/dockerhub-readme.requirements.txt $(DEPENDENCIES)
# deno aus der venv (Abhängigkeit in pyproject.toml) vorn im PATH. Ein eigener
# Ordner mit nur dem deno-Link, damit Python und pytest der venv nichts verdecken.
VENV_TOOLS := $(VENV)/tools
export PATH := $(WORKSPACE)/.tools/bin:$(CURDIR)/$(VENV_TOOLS):$(value PATH)

# ─── Hilfe ───────────────────────────────────────────────────────────────────

# Liste der Makefiles unausgewertet über die Umgebung (siehe Kopf).
export HELP_FILES = $(value MAKEFILE_LIST)

# help, info und hints laden make.lib.sh von CLITheme (samt cli.lib.sh) über
# BASH_ENV in jede Rezeptzeile; so ergibt eine Rezeptzeile eine Ausgabezeile. Bash
# wertet BASH_ENV aus, darum der Verweis auf CLI_LIBS statt des Pfads; ein $(…) im
# Pfad bleibt Text. Leer, solange CLITheme in .tools/ fehlt: Das gilt auch für die
# Vorbedingungen require-bash-libs und require-cli-libs. Ohne private, das make 3.81
# nicht kennt.
help info hints: export BASH_ENV := $${CLI_LIBS:+$${CLI_LIBS}/make.lib.sh}
help info hints: require-cli-libs

# $(shell) mit einem Werkzeug, das BashLib und CLITheme braucht: GNU Make vor 4.4
# gibt das exportierte PATH nicht an $(shell) weiter, und BASH_ENV von help, info
# und hints gilt dort nicht.
TOOL_ENV = unset BASH_ENV; PATH=$(WORKSPACE_SQ)/.tools/bin:"$$PATH"

# Eine Beschreibung sagt, was nach dem Target anders ist; den Ablauf beschreibt
# docs/development.md. Der Kopf nennt Projekt und Version (readProjectVersion aus
# BashLib), darunter die Targets.
.PHONY: help
help: ## Alle verfügbaren Befehle anzeigen
	@showMakeTargets "$${PROJECT_NAME} $$(source "$${BASH_LIBS}/version.lib.sh" && readProjectVersion)" $${HELP_FILES}

.PHONY: info
info: ## Pfade, BashLib, Python und DevTools dieser Arbeitskopie anzeigen
	@echo
	@printThemeValue PROJECT_NAME     "$${PROJECT_NAME}"
	@printThemeValue WORKSPACE        "$${WORKSPACE}"
	@printThemeValue PROJECT_TOOLS    "$${PROJECT_TOOLS}"
	@printThemeValue BASH_LIBS        "$${BASH_LIBS}"
	@printThemeValue PYTHON_BOOTSTRAP "$${PYTHON_BOOTSTRAP:-python3}"
	@printThemeValue DEVTOOLS_TAG     '$(DEVTOOLS_TAG)'
	@printThemeValue devtools         "$$(devtools --version 2>/dev/null || echo 'fehlt (make install installiert es)')"
	@echo

# Repo-Adresse (https) und letzter Release-Tag (v[0-9]*) aus repo-info
# (docs/tools/repo-info.md): Nichts davon steht fest im Makefile, und die
# Ausgaben enthalten nur erlaubte Zeichen, auch der Ersatz ohne Remote bzw. Tag.
# Relativer Pfad: make läuft im Arbeitsverzeichnis, dessen Pfad nie in Shell-Text kommt.
# Mit = statt := läuft repo-info nur, wenn hints den Wert braucht, und erst nach
# dem make setup aus require-cli-libs; ohne BashLib bleiben beide leer, ohne rohe Fehler.
REPO_URL    = $(shell $(TOOL_ENV); src/bash/repo-info.sh --url 2>/dev/null)
RELEASE_TAG = $(shell $(TOOL_ENV); src/bash/repo-info.sh --release-tag 2>/dev/null)

# REPO_URL und RELEASE_TAG enthalten nur erlaubte Zeichen (repo-info).
.PHONY: hints
hints: ## Links, Installation und Tipps für die tägliche Arbeit
	@printThemeHeading "Links"
	@printThemeValue   "Repository"        '$(REPO_URL)'
	@printThemeValue   "Letzter Release"   '$(RELEASE_TAG)'
	@printThemeHeading "Installieren"
	@printThemeValue   "Release per pipx"  "$(if $(findstring ://,$(REPO_URL)),pipx install 'git+$(REPO_URL).git@$(RELEASE_TAG)',$(REPO_URL))"
	@$(MAIN_CHECKOUT_SQ); printThemeValue "Diese Arbeitskopie" "make -C $$(mainCheckoutSq || printf '%s' "$${WORKSPACE_SQ}") install"
	@printThemeValue   "Ohne Installation" "PROJECT_TOOLS=$${WORKSPACE_SQ}/src"
	@printThemeHeading "Im Alltag"
	@printThemeValue   "Einrichten"        "make setup"
	@printThemeValue   "Vor dem Commit"    "make check"
	@printThemeValue   "Einzelne Tests"    "make test-python ARGS='-k changelog'"
	@printThemeValue   "Nach make tag-*"   "git push --follow-tags"
	@printThemeValue   "Alle Werkzeuge"    "projecttools --help"
	@echo

# ─── Setup ───────────────────────────────────────────────────────────────────

##@ Setup

# Nach Konzept DevTools T-43: ProjectTools für den User, editierbar aus dieser
# Arbeitskopie; die Befehle zeigen auf src/, --force ersetzt eine Installation per
# Release-Tag. Über devtools exec kommt BashLib mit rechnerlokaler Zuordnung aus
# dem lokalen Repo, sonst von GitHub. Braucht weder setup noch BashLib. pipx läuft
# mit --quiet, seine Meldungen stehen nur bei einem Fehler da (makefile-conventions).
# Neue Befehle legt pipx nur beim Installieren an; danach erneut aufrufen.
.PHONY: install
install: require-main-checkout install-starter ## Diese Arbeitskopie überall nutzbar machen; Änderungen wirken sofort
	@$(DEV_TOOLS) exec -- pipx install --force --quiet --editable "$${WORKSPACE}"
	@$(STATUS); status ✓ "$(PACKAGE) aus $${WORKSPACE}" OK

# Ohne Hilfeeintrag: install nur im Hauptcheckout; ein Worktree verschwindet beim
# Aufräumen und hinterließe eine kaputte Installation. Ohne Git nichts zu prüfen.
.PHONY: require-main-checkout
require-main-checkout:
	@$(STATUS); $(MAIN_CHECKOUT_SQ); main=$$(mainCheckoutSq) || exit 0; \
		[[ "$$(git rev-parse --path-format=absolute --git-dir)" == \
		"$$(git rev-parse --path-format=absolute --git-common-dir)" ]] || { \
		status ✗ "make install nur im Hauptcheckout: make -C $$main install" ERR >&2; exit 1; }

# Ohne Hilfeeintrag: Fehlt der Starter, installiert install ihn einmal je Rechner
# mit Quelle und Tag aus .dev-tools.conf.sh (Konzept DevTools T-43); die übrigen
# Targets nennen nur den Befehl (REQUIRE_STARTER).
.PHONY: install-starter
install-starter:
	@$(STATUS); command -v pipx >/dev/null || { status ✗ "pipx fehlt: https://pipx.pypa.io/" ERR >&2; exit 1; }
	@command -v devtools >/dev/null || pipx install '$(DEVTOOLS_SOURCE)@$(DEVTOOLS_TAG)'

# Gegenstück zu install; ohne Installation sagt es das, ohne Fehler. pipx mit --quiet
# wie bei install; scheitert es, bleibt seine Meldung, und make endet mit Fehler.
.PHONY: uninstall
uninstall: ## ProjectTools vom Rechner entfernen (Gegenstück zu install)
	@$(STATUS); command -v pipx >/dev/null || { status ✗ "pipx fehlt: https://pipx.pypa.io/" ERR >&2; exit 1; }
	@$(STATUS); if pipx list --short 2>/dev/null | grep -q '^$(PACKAGE) '; then \
		pipx uninstall --quiet '$(PACKAGE)' && status ✓ "$(PACKAGE) entfernt" OK; \
		else status ✓ "$(PACKAGE) ist nicht installiert" OK; fi

# Setzt den Checkout zurück: Einrichtung (.venv, .tools), Paket-Builds und Caches;
# das nächste Target, das die Einrichtung braucht, ruft make setup selbst auf.
.PHONY: clean
clean: ## Checkout zurücksetzen: .venv, .tools, dist, build, Caches löschen
	@find src tests -type d \( -name __pycache__ -o -name '*.egg-info' \) -prune -exec rm -rf {} +
	@rm -rf .pytest_cache .ruff_cache build dist $(VENV) .tools
	@$(STATUS); status ✓ "zurückgesetzt; das nächste Target richtet mit make setup neu ein" OK

# Idempotent: Die .venv wird nur neu abgeglichen, wenn eine Abhängigkeitsdatei
# neuer ist als die Stempeldatei. Werkzeuge aus .dev-tools.conf.sh kommen nach
# .tools/ (heute keine: q-34, BashLib nur in der .venv). Legt keine Links an und
# ändert nichts außerhalb des Checkouts.
.PHONY: setup
setup: $(SETUP_STAMPS) ## Zum Entwickeln einrichten: Prüfwerkzeuge, BashLib, Git-Hook
	@git config core.hooksPath .githooks
	@$(REQUIRE_STARTER); $(DEV_TOOLS) install
	@$(STATUS); \
	if [[ -r "$${BASH_LIBS}/version.lib.sh" ]]; then \
		status ✓ "BashLib: $${BASH_LIBS}" OK; \
	else \
		$(BASHLIB_MISSING); \
	fi

# Ist die venv ein Link oder startet ihr Python nicht (fehlt, Link ins Leere, etwa
# nachdem Homebrew die Python-Version gewechselt hat, oder nicht ausführbar), hängt
# die Einrichtung an $(VENV)/.broken. Die Datei gibt es nie; die leere Regel dazu
# macht die Einrichtung damit veraltet, auch für make --question (require-setup).
VENV_BROKEN := $(shell test ! -L $(VENV) && $(VENV)/bin/python -c '' >/dev/null 2>&1 || echo $(VENV)/.broken)

# Stempeldatei: nur setup legt sie an.
$(VENV)/.installed: $(VENV_REQUIREMENTS) $(VENV_BROKEN)
	@$(REQUIRE_STARTER)
	@# Ist die venv ein Link oder läuft ihr Python nicht, neu anlegen: pip schriebe sonst
	@# ins Ziel des Links. rm -rf entfernt bei einem Link nur den Link, nie sein Ziel;
	@# venv --clear folgte ihm und leerte das Ziel (T-107, DevTools T-72). Mit der venv
	@# geht auch der Stempel der Abhängigkeiten; tstamp legt ihn gleich wieder an, sonst
	@# liefe make setup beim nächsten Aufruf noch einmal. Scheitert rm -rf, kein venv.
	@$(STATUS); [[ ! -L $(VENV) ]] && $(VENV)/bin/python -c '' 2>/dev/null || { $(REQUIRE_PYTHON); \
		rm -rf $(VENV) && "$$py" -m venv $(VENV) && $(DEV_TOOLS) tstamp $(DEPENDENCIES) pyproject.toml; }
	@# Über devtools exec: Mit rechnerlokaler Zuordnung kommt BashLib mit dem Tag aus
	@# pyproject.toml aus dem lokalen Repo, auch ungepusht; sonst von GitHub.
	@$(STATUS); $(DEV_TOOLS) exec -- $(VENV)/bin/python -m pip install -q --disable-pip-version-check -r requirements-dev.txt || { \
		status ✗ "Pakete nicht installiert: Netz, Paketindex und den BashLib-Tag aus pyproject.toml prüfen" ERR >&2; \
		exit 1; }
	@mkdir -p $(VENV_TOOLS) && if [[ -x $(VENV)/bin/deno ]]; then ln -sfn ../bin/deno $(VENV_TOOLS)/deno; fi
	@touch "$@"

# Leere Regel ohne Datei (VENV_BROKEN): Die Einrichtung ist veraltet, statt dass
# make mit „keine Regel“ abbricht. Neu angelegt wird die venv im Rezept darüber.
$(VENV)/.broken: ;

# Fehlt der Stempel der Abhängigkeiten (etwa ohne Starter beim Einlesen), legt
# diese Regel ihn an; ohne Starter bricht sie mit dessen Installationsbefehl ab.
$(DEPENDENCIES):
	@$(REQUIRE_STARTER); $(DEV_TOOLS) tstamp "$@" pyproject.toml

# Ohne Hilfeeintrag: Fehlt die Einrichtung oder ist sie veraltet (make --question,
# etwa nach einem neuen Befehl in pyproject.toml), läuft make setup; sonst nichts
# (makefile-conventions, Einrichtungsvertrag). Eingerichtet wird nur über setup;
# braucht kein BashLib, das erst mit setup kommt. Der pre-commit-Hook ruft es im
# Checkout, nicht in seiner Kopie des Index: Dort wäre jede Datei neu, und die .venv
# ist nur verlinkt.
.PHONY: require-setup
require-setup:
	@$(MAKE) --no-print-directory --question $(SETUP_STAMPS) 2>/dev/null || \
		$(MAKE) --no-print-directory setup

# Ohne Hilfeeintrag: Fehlt BashLib (frischer Klon), läuft make setup (q-49); fehlt
# es danach weiter, bricht es mit Grund ab (makefile-conventions, Frischer Klon). Mit
# BashLib nichts, auch bei veralteter Einrichtung: help, info und hints brauchen nur
# BashLib und CLITheme. Als Vorbedingung, damit das Target danach BASH_LIBS neu
# ermittelt. Die Prüfung nach setup fragt bashlib-path direkt: BASH_LIBS dieses
# Targets steht schon fest.
.PHONY: require-bash-libs
require-bash-libs:
	@$(STATUS); test -r "$${BASH_LIBS}/version.lib.sh" || { $(MAKE) --no-print-directory setup && \
		test -r "$$($(BASHLIB_PATH))/version.lib.sh"; } || { \
		status ✗ "BashLib fehlt auch nach make setup: BASH_LIBS setzen oder .venv prüfen" ERR >&2; exit 1; }

# Ohne Hilfeeintrag: dasselbe für die Bash-Libs von CLITheme (clilib-path), über die
# help, info und hints ausgeben; make setup holt CLITheme nach .tools/. Nach
# require-bash-libs, nicht daneben: Unter make -j richteten sonst beide zugleich
# denselben Checkout ein. Ohne printThemeStatus: Gerade das fehlt dann.
.PHONY: require-cli-libs
require-cli-libs: require-bash-libs
	@test -r "$${CLI_LIBS}/make.lib.sh" || { env -u BASH_ENV $(MAKE) --no-print-directory setup && \
		test -r "$$("$${WORKSPACE}/.tools/bin/clilib-path")/make.lib.sh"; } || { \
		echo "  ✗ CLITheme fehlt auch nach make setup (.tools/bin/clilib-path)" >&2; exit 1; }

# ─── Status ──────────────────────────────────────────────────────────────────

##@ Status

.PHONY: status
status: ## Git-Stand des Repos und offene Blocker-Issues
	@bash "$${PROJECT_TOOLS}/bash/repo-status.sh" --show

# ─── Tests ───────────────────────────────────────────────────────────────────

##@ Tests

# Voller Prüflauf, auch für agent-lessons (integration_check: make check).
# require-setup zuerst: Es richtet bei Bedarf ein, bevor etwas anläuft.
.PHONY: check
check: require-setup test lint ## Alles prüfen wie vor einer Übergabe: Doku, Tests, Lint

.PHONY: test
test: require-setup docs-check-only test-bash test-deno test-python ## Doku und alle Tests prüfen (Bash, Deno, Python)

DOCS_CHECK_RUN = "$${PROJECT_TOOLS}/bash/docs-check.sh" --run

.PHONY: docs-check docs-check-only
docs-check: require-setup ## Nutzerdoku gegen den Code prüfen (Links, Befehle, Variablen)
	@$(DOCS_CHECK_RUN)

# Ohne Hilfeeintrag: die Prüfung ohne require-setup, für die Kopie im pre-commit-Hook.
docs-check-only:
	@$(DOCS_CHECK_RUN)

.PHONY: test-bash
test-bash: require-setup ## Nur die Bash-Tests
	@./scripts/test-bash.sh --run

.PHONY: test-deno
test-deno: require-setup ## Nur die Deno-Tests (docs-check, screenshots)
	@deno test --allow-read --allow-write --allow-run=git,deno,bash,script,clitheme --allow-env=TERM,BASH_LIBS,PATH --allow-net=127.0.0.1 tests/deno/

.PHONY: test-python
test-python: require-setup ## Nur die Python-Tests  [ARGS="-k name"]
	@set -f; $(VENV)/bin/python -m pytest -q tests/python $${ARGS:-}

# Shellcheck nur für Bash-Skripte: dockerhub-readme.sh ist ein Link auf den
# Python-Einstieg py-run.py.
.PHONY: lint
lint: require-setup ## Stil- und Fehlerprüfung: Shellcheck, deno lint, Ruff
	@grep -lE '^#!/usr/bin/env bash' src/bash/*.sh tests/bash/*.sh scripts/*.sh .githooks/* .dev-tools.conf.sh | xargs shellcheck
	@deno lint -q
	@$(VENV)/bin/ruff check -q src/python tests/python
	@$(STATUS); status ✓ "Lint sauber" OK

# ─── Paket ───────────────────────────────────────────────────────────────────

##@ Paket

# Paket für externe User: Wheel und sdist unter dist/; devtools prüft danach die
# Metadaten auf lokale Pfade (Fehler) und ungepushte Git-Tags (Hinweis), Konzept
# DevTools T-20. Den Ablauf beschreibt docs/development.md.
.PHONY: build
build: $(SETUP_STAMPS) ## Paket für externe User unter dist/ bauen und prüfen
	@rm -rf dist
	@$(STATUS); out=$$($(VENV)/bin/python -m build --outdir dist . 2>&1) || { printf '%s\n' "$$out" >&2; \
		status ✗ "Paket nicht gebaut: Netz und Paketindex prüfen" ERR >&2; exit 1; }
	@$(REQUIRE_STARTER); $(DEV_TOOLS) check-dist dist/*

# Wie ein externer User oder CI: das Wheel aus dist/ in einer frischen venv, ohne
# rechnerlokale Zuordnung (DevTools T-50); die Ergebniszeile nennt die Version.
.PHONY: build-check
build-check: ## Gebautes Paket wie ein externer User installieren, ohne lokale Repos
	@$(REQUIRE_STARTER); $(DEV_TOOLS) build-check --python "$${PYTHON_BOOTSTRAP:-python3}" -- projecttools --version

# ─── Versionierung ───────────────────────────────────────────────────────────

# Nach versioning-conventions (templates/versioning.mk): Die Version steht in
# pyproject.toml; lesen und erhöhen nur über BashLib (readProjectVersion im Kopf
# von make help, tag-version mit semVerBump). Den Ablauf
# eines Releases beschreibt docs/development.md.

##@ Versionierung

# Ohne Hilfeeintrag: Vorbedingung von tag-* (Versionierungs-Fragment); fehlt
# BashLib, richtet require-bash-libs es zuerst ein. Die Version steht im Kopf von
# make help, den letzten Release-Tag nennt make hints.
.PHONY: precheck
precheck: require-bash-libs
	@$(STATUS); [[ -r "$${BASH_LIBS}/version.lib.sh" ]] || { \
		status ✗ "BASH_LIBS enthält keine lesbare version.lib.sh: $${BASH_LIBS}" ERR >&2; exit 1; }

# changelog braucht das Paket samt cli_theme aus der .venv: bin/changelog dieses
# Checkouts, wie die anderen Projekte den Befehl changelog (makefile-conventions).
.PHONY: changelog
changelog: require-setup ## CHANGELOG.md aus Tags und Commits neu schreiben, ohne Commit
	@"$${WORKSPACE}/bin/changelog" --generate

.PHONY: tag-major tag-minor tag-patch
tag-major: ## Major-Release, inkompatibel  [MSG="..."]
tag-minor: ## Minor-Release, neue Funktion  [MSG="..."]
tag-patch: ## Patch-Release, Korrektur  [MSG="..."]

# Sprache von CHANGELOG.md, unabhängig von der Locale der Shell (changelog folgt
# sonst LANG). Überschreiben: make tag-patch CHANGELOG_LANGUAGE=de
CHANGELOG_LANGUAGE ?= en
export CHANGELOG_LANGUAGE

# Ein Rezept für alle Stufen, nur auf master und alles lokal: tag-version hebt
# Version und Tag (docs/tools/tag-version.md), dann der Changelog-Commit, zuletzt
# develop vorspulen; jeder Commit nach dem Vorspulen blockierte develop wieder.
# Veröffentlicht wird mit git push --follow-tags.
tag-major tag-minor tag-patch: precheck require-setup
	@"$${PROJECT_TOOLS}/bash/tag-version.sh" "$(patsubst tag-%,%,$@)" --message "$${MSG:-}"
	@LANGUAGE="$${CHANGELOG_LANGUAGE}" "$${WORKSPACE}/bin/changelog" --commit
	@"$${PROJECT_TOOLS}/bash/tag-version.sh" --fast-forward
