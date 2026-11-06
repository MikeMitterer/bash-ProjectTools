#!/usr/bin/env bash
#------------------------------------------------------------------------------
# makefile.test.sh — Tests fuer das Makefile nach makefile-conventions
#
# Integrationstests: Eine Kopie des Arbeitsstands (alle Dateien, die git nicht
# ignoriert, ohne .libs/ und .venv) liegt in einem Temp-Ordner ohne BashLib
# daneben, wie ein frischer Klon. make laeuft dort mit leerer Umgebung (env -i).
# Ein echtes `make setup` (venv + pip) laeuft hier nicht; die Stempeldatei
# wird fuer require-setup von Hand gelegt.
#
# Verwendung:
#   ./tests/bash/makefile.test.sh --run
#   ./tests/bash/makefile.test.sh --help
#
# Optionen:
#   -r | --run    Alle Tests ausfuehren
#   -h | --help   Diese Hilfe anzeigen
#------------------------------------------------------------------------------

set -uo pipefail

BASH_LIBS="${BASH_LIBS:-$(cd "$(dirname "$0")/../../../BashLib/src" && pwd)}"
if [[ "${__COLORS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/colors.lib.sh"; fi
if [[ "${__TOOLS_LIB__:=""}"  == "" ]]; then . "${BASH_LIBS}/tools.lib.sh";  fi

APPNAME="$(basename "$0")"
readonly APPNAME

PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
readonly PROJECT_ROOT

tests_run=0
tests_failed=0
fixture=""
output=""
MAKE_ENV=()
rc=0

usage() {
    echo
    echo "Usage: ${APPNAME} [ options ]"
    echo
    usageLine "-r | --run " "Alle Tests ausfuehren"
    usageLine "-h | --help" "Diese Hilfe anzeigen"
    echo
    echo -e "${LIGHT_BLUE}Hints:${NC}"
    echo -e "    Tests starten:  ${GREEN}${APPNAME} --run${NC}"
    echo
}

# Meldet ein Testergebnis und zaehlt mit.
#
# Params:
#   $1 - 0 bei Erfolg, sonst Fehler
#   $2 - Beschreibung
report() {
    tests_run=$((tests_run + 1))
    if [[ "$1" -eq 0 ]]; then
        echo -e "  ${GREEN}✓${NC} $2"
    else
        tests_failed=$((tests_failed + 1))
        echo -e "  ${RED}✗${NC} $2"
    fi
}

# Vergleicht zwei Werte und meldet das Ergebnis.
#
# Params:
#   $1 - Erwartet
#   $2 - Tatsaechlich
#   $3 - Beschreibung
assertEquals() {
    if [[ "$1" == "$2" ]]; then
        report 0 "$3"
    else
        report 1 "$3 ${YELLOW}(erwartet '$1', war '$2')${NC}"
    fi
}

# Prueft, ob die letzte Ausgabe einen Text enthaelt.
#
# Params:
#   $1 - Gesuchter Text
#   $2 - Beschreibung
assertOutputContains() {
    if [[ "${output}" == *"$1"* ]]; then report 0 "$2"; else report 1 "$2 ${YELLOW}(fehlt: '$1')${NC}"; fi
}

# Prueft, ob ein Exit-Code ungleich 0 ist.
#
# Params:
#   $1 - Beschreibung
assertFailed() {
    if [[ "${rc}" -ne 0 ]]; then report 0 "$1"; else report 1 "$1 ${YELLOW}(Exit-Code 0)${NC}"; fi
}

# Startet make in der Kopie mit leerer Umgebung; Ausgabe ohne Farbcodes in
# ${output}, Exit-Code in ${rc}. Ohne MakeLib setzt das Makefile Ersatzfarben.
# MAKE_PATH ersetzt den PATH, MAKE_ENV (Array) setzt weitere Variablen.
runMake() {
    runMakeIn "${fixture}/project" "$@"
}

# Wie runMake, aber in einem anderen Ordner.
#
# Params:
#   $1 - Ordner, in dem make startet
#   $@ - Targets und Variablen fuer make
runMakeIn() {
    local -r dir="$1"
    shift
    rc=0
    output="$(cd "${dir}" && env -i PATH="${MAKE_PATH:-${PATH}}" HOME="${HOME}" \
        "${MAKE_ENV[@]+"${MAKE_ENV[@]}"}" make --no-print-directory "$@" 2>&1)" || rc=$?
    output="$(printf '%s' "${output}" | sed $'s/\x1b\\[[0-9;]*m//g')"
}

# Kopiert den Arbeitsstand ohne von git ignorierte Dateien in einen Temp-Ordner.
setupFixture() {
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/makefile-test.XXXXXX")"
    fixture="$(cd "${fixture}" && pwd -P)"   # wie WORKSPACE im Makefile (realpath)
    mkdir -p "${fixture}/project"
    (cd "${PROJECT_ROOT}" && git ls-files -z --cached --others --exclude-standard |
        while IFS= read -r -d '' path; do [[ -e "${path}" || -L "${path}" ]] && printf '%s\0' "${path}"; done |
        tar --null -T - -cf - | tar -xf - -C "${fixture}/project")
}

teardownFixture() {
    if [[ -n "${fixture}" && -d "${fixture}" ]]; then
        command rm -rf -- "${fixture}"
    fi
}

testHilfeOhneBibliotheken() {
    runMake help
    assertEquals "0" "${rc}" "help: laeuft ohne .libs/ und BASH_LIBS"
    assertOutputContains "Versionierung" "help: Gruppe Versionierung"
    for target in check version tags tag-major tag-minor tag-patch; do
        if grep -qE "^[[:space:]]+${target}[[:space:]]" <<< "${output}"; then
            report 0 "help: ${target} gelistet"
        else
            report 1 "help: ${target} gelistet ${YELLOW}(keine Zeile fuer ${target})${NC}"
        fi
    done
    assertOutputContains "[Maintainer]" "help: Maintainer-Targets markiert"
}

# Die Repo-Adresse kommt aus git remote origin, nie aus dem Makefile: ohne
# Remote ein Hinweis, mit Remote dessen Owner (auch nach einem Umzug).
testHintsLesenRepoAusRemote() {
    runMake hints
    assertEquals "0" "${rc}" "hints: Exit 0 ohne Remote"
    assertOutputContains "kein Remote origin" "hints: ohne Remote ein Hinweis"
    if [[ "${output}" == *"MikeMitterer"* ]]; then
        report 1 "hints: keine fest eingetragene Adresse ${YELLOW}(MikeMitterer gefunden)${NC}"
    else
        report 0 "hints: keine fest eingetragene Adresse"
    fi

    git -C "${fixture}/project" init -q
    git -C "${fixture}/project" remote add origin git@github.com:MangoLila/bash-ProjectTools.git
    runMake hints
    assertOutputContains "https://github.com/MangoLila/bash-ProjectTools" "hints: GitHub-Link aus dem Remote"
    assertOutputContains "pipx install 'git+https://github.com/MangoLila/bash-ProjectTools.git@" \
        "hints: Installation per pipx mit URL aus dem Remote"
    command rm -rf -- "${fixture}/project/.git"
}

# Zeichen einer Zeichenkette, unabhaengig von der Locale (UTF-8-Folgebytes
# zaehlen nicht mit).
charCount() {
    printf '%s' "$1" | LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' '
}

# Jede zweispaltige hints-Zeile beginnt die zweite Spalte an derselben
# Bildschirmspalte, auch mit Umlauten in der Beschriftung.
testHintsBuendig() {
    runMake hints
    local line prefix columns=""
    while IFS= read -r line; do
        [[ "${line}" =~ ^(\ +[^\ ]+(\ [^\ ]+)*\ {2,})[^\ ] ]] || continue
        prefix="${BASH_REMATCH[1]}"
        columns+="$(charCount "${prefix}") "
    done <<< "${output}"
    local unique
    unique="$(tr ' ' '\n' <<< "${columns}" | sed '/^$/d' | sort -u | wc -l | tr -d ' ')"
    assertEquals "1" "${unique}" "hints: zweite Spalte buendig (Spalten: ${columns% })"
}

testMaintainerTargetsBrechenAb() {
    local target
    for target in status tag-patch; do
        runMake "${target}"
        assertFailed "${target}: bricht ohne BashLib ab"
        assertOutputContains "Nur für Maintainer" "${target}: nennt den Grund"
    done
}

testRequireSetup() {
    runMake require-setup
    assertFailed "require-setup: ohne Einrichtung Abbruch"
    assertOutputContains "make setup" "require-setup: nennt make setup"
    runMake test-python
    assertFailed "test-python: haengt an require-setup"
    assertOutputContains "make setup" "test-python: nennt make setup"
    runMake check
    assertFailed "check: haengt an require-setup"
    assertOutputContains "make setup" "check: nennt make setup"
    assertOutputContains "Nicht eingerichtet" "check: bricht vor den Tests ab"

    mkdir -p "${fixture}/project/.venv"
    touch "${fixture}/project/.venv/.installed"
    runMake require-setup
    assertEquals "0" "${rc}" "require-setup: Stempel aktuell"

    touch -t 203001010000 "${fixture}/project/requirements-dev.txt"
    runMake require-setup
    assertFailed "require-setup: Stempel aelter als requirements-dev.txt"
    assertOutputContains "veraltet" "require-setup: nennt veraltet"
}

# Ohne BashLib brechen die Bash-Tests einmal mit klarer Meldung ab statt in
# jeder Suite mit einem fehlenden tools.lib.sh.
testBashTestsOhneBashLib() {
    runMake test-bash
    assertFailed "test-bash: ohne BashLib Abbruch"
    assertOutputContains "BashLib fehlt" "test-bash: nennt BashLib"
    local url
    url="$(sed -n 's|.*mmit-bashlib @ git+\([^@"]*\)@.*|\1|p' "${fixture}/project/pyproject.toml")"
    assertOutputContains "git clone ${url} " "test-bash: nennt den Weg (Adresse des Pins)"
    # Die Adresse kommt aus pyproject.toml, nicht fest aus dem Skript.
    sed -i.bak "s|git+${url}@|git+https://github.com/MangoLila/bash-lib.git@|" \
        "${fixture}/project/pyproject.toml"
    runMake test-bash
    assertOutputContains "github.com/MangoLila/bash-lib.git" "test-bash: Adresse aus pyproject.toml"
    command mv -f "${fixture}/project/pyproject.toml.bak" "${fixture}/project/pyproject.toml"
    if [[ "${output}" == *"fehlgeschlagen"* ]]; then
        report 1 "test-bash: keine Suite gestartet ${YELLOW}(Suiten liefen)${NC}"
    else
        report 0 "test-bash: keine Suite gestartet"
    fi
}

# Tag-Namen und Remote-URLs kommen von aussen und duerfen $, ( und )
# enthalten. hints darf sie nie als Befehl ausfuehren; Werte mit anderen als
# den erlaubten Zeichen gelten als nicht vorhanden.
testHintsFuehrenKeineBefehleAusGit() {
    local project="${fixture}/project"
    git -C "${project}" init -q
    git -C "${project}" -c user.name=T -c user.email=t@example.invalid \
        commit -q --allow-empty -m test
    # shellcheck disable=SC2016  # Die Expansion soll gerade nicht hier passieren
    git -C "${project}" tag 'v1$(touch${IFS}PWNED_TAG)'
    # shellcheck disable=SC2016
    git -C "${project}" remote add origin 'git@github.com:A/b$(touch${IFS}PWNED_REMOTE).git'
    runMake hints
    assertEquals "0" "${rc}" "hints: Exit 0 mit boesartigem Tag und Remote"
    assertEquals "no" "$([[ -e "${project}/PWNED_TAG" ]] && echo yes || echo no)" \
        "hints: Tag-Name wird nicht ausgefuehrt"
    assertEquals "no" "$([[ -e "${project}/PWNED_REMOTE" ]] && echo yes || echo no)" \
        "hints: Remote-URL wird nicht ausgefuehrt"
    assertOutputContains "kein Remote origin" "hints: ungueltiger Remote gilt als fehlend"
    command rm -rf -- "${project}/.git" "${project}/PWNED_TAG" "${project}/PWNED_REMOTE"
}

# pyproject.toml gehoert zu den Abhaengigkeiten der Einrichtung: BashLib und
# deno kommen ueber `-e .` aus seinen dependencies.
testEinrichtungHaengtAnPyproject() {
    assertEquals "yes" "$(grep -qxE -- '-e \.' "${fixture}/project/requirements-dev.txt" && echo yes)" \
        "requirements-dev.txt installiert das Projekt selbst (-e .)"
    mkdir -p "${fixture}/project/.venv"
    touch -t 202001010000 "${fixture}/project/.venv/.installed"
    touch -t 202001010000 "${fixture}/project/requirements-dev.txt" \
        "${fixture}/project/src/python/dockerhub-readme.requirements.txt"
    touch "${fixture}/project/pyproject.toml"
    runMake require-setup
    assertFailed "require-setup: pyproject.toml neuer als der Stempel"
    command rm -rf -- "${fixture}/project/.venv"
}

# BASH_LIBS: ein gesetztes BASH_LIBS, sonst bashlib-path aus der venv. Weder
# .libs/ noch ein BashLib-Nachbar zaehlen (makefile-conventions).
testBashLibsAusVenv() {
    local lib="${fixture}/venvlib"
    mkdir -p "${lib}" "${fixture}/project/.venv/bin" \
        "${fixture}/project/.libs/BashLib/src" "${fixture}/BashLib/src"
    : > "${lib}/tools.lib.sh"
    : > "${fixture}/project/.libs/BashLib/src/tools.lib.sh"
    : > "${fixture}/BashLib/src/tools.lib.sh"
    printf '#!/bin/sh\necho "%s"\n' "${lib}" > "${fixture}/project/.venv/bin/bashlib-path"
    chmod +x "${fixture}/project/.venv/bin/bashlib-path"
    runMake info
    assertOutputContains "BASH_LIBS        = ${lib}" \
        "BASH_LIBS: aus bashlib-path der venv, nicht aus .libs/ oder dem Nachbarn"
    MAKE_ENV=(BASH_LIBS=/aus/der/umgebung)
    runMake info
    MAKE_ENV=()
    assertOutputContains "BASH_LIBS        = /aus/der/umgebung" "BASH_LIBS: Umgebung geht vor"
    command rm -rf -- "${fixture}/project/.venv"
    runMake info
    assertOutputContains "BASH_LIBS        = nicht gefunden (make setup)" \
        "BASH_LIBS: ohne venv kein Fallback"
    command rm -rf -- "${fixture}/project/.libs" "${fixture}/BashLib" "${lib}"
}

# setup nennt die BashLib aus der venv, legt keine .libs-Links an und
# scheitert nicht an fehlender MakeLib.
testSetupMitBashLibAusVenv() {
    local project="${fixture}/project" lib="${fixture}/venvlib"
    git -C "${project}" init -q
    mkdir -p "${lib}" "${project}/.venv/bin"
    : > "${lib}/tools.lib.sh"
    printf '#!/bin/sh\necho "%s"\n' "${lib}" > "${project}/.venv/bin/bashlib-path"
    chmod +x "${project}/.venv/bin/bashlib-path"
    touch "${project}/.venv/.installed"
    runMake setup
    assertEquals "0" "${rc}" "setup: Exit 0 mit BashLib aus der venv"
    assertOutputContains "BashLib: ${lib}" "setup: nennt die BashLib"
    assertEquals "no" "$([[ -e "${project}/.libs" ]] && echo yes || echo no)" \
        "setup: legt kein .libs/ an"
    runMake help
    if grep -E '^[[:space:]]+setup[[:space:]]' <<< "${output}" | grep -q "libs"; then
        report 1 "help: setup verspricht keine .libs-Links"
    else
        report 0 "help: setup verspricht keine .libs-Links"
    fi
    command rm -rf -- "${project}/.venv" "${project}/.git" "${lib}"
}

# Meldet, ob keine Zeile der letzten Ausgabe ueber 100 sichtbare Zeichen hat.
#
# Params:
#   $1 - Beschreibung des Laufs
assertHelpWidth() {
    local line chars longest=0
    while IFS= read -r line; do
        chars="$(charCount "${line}")"
        (( chars > longest )) && longest=${chars}
    done <<< "${output}"
    if (( longest <= 100 )); then
        report 0 "help $1: keine Zeile ueber 100 Zeichen (laengste ${longest})"
    else
        report 1 "help $1: keine Zeile ueber 100 Zeichen ${YELLOW}(laengste ${longest})${NC}"
    fi
}

# Die Hilfe nennt die Wirkung: tag-* mit der echten Version aus
# pyproject.toml, ohne BashLib ein lesbarer Ersatz. Keine Zeile ueber 100
# sichtbare Zeichen, weder ohne BashLib noch mit zweistelligen Versionsteilen.
testHilfeZeigtWirkung() {
    local pyproject="${fixture}/project/pyproject.toml" ver next
    ver="$(sed -n 's/^version = "\(.*\)"/\1/p' "${pyproject}")"
    next="${ver%%.*}.$(( $(cut -d. -f2 <<< "${ver}") + 1 )).0"
    runMake help
    assertEquals "0" "${rc}" "help: Exit 0 ohne BashLib"
    assertEquals "1" "$(grep -E '^[[:space:]]+tag-minor[[:space:]]' <<< "${output}" | grep -c 'Release der nächsten Version')" \
        "help: tag-minor ohne BashLib mit lesbarem Ersatz"
    assertHelpWidth "ohne BashLib"
    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake help
    assertEquals "1" "$(grep -E '^[[:space:]]+tag-minor[[:space:]]' <<< "${output}" | grep -cF "Release ${ver} → ${next}")" \
        "help: tag-minor zeigt ${ver} → ${next}"
    assertHelpWidth "mit BashLib"
    command cp -- "${pyproject}" "${pyproject}.orig"
    sed "s/^version = \".*\"/version = \"99.99.99\"/" "${pyproject}.orig" > "${pyproject}"
    runMake help
    MAKE_ENV=()
    command mv -- "${pyproject}.orig" "${pyproject}"
    assertEquals "1" "$(grep -E '^[[:space:]]+tag-minor[[:space:]]' <<< "${output}" | grep -cF "Release 99.99.99 → 99.100.0")" \
        "help: tag-minor zeigt 99.99.99 → 99.100.0"
    assertHelpWidth "mit Version 99.99.99"
}

# tag-* bricht ab, wenn die BashLib beim Taggen noch pusht (vor v0.3.0,
# erkennbar am fehlenden _gitLocalTagHint), und ruft semVerBump nicht auf.
testTagBrichtAbWennBashLibPusht() {
    local lib="${fixture}/pushlib"
    mkdir -p "${lib}"
    # Eine ganze BashLib, nur version.lib.sh wie vor v0.3.0 (pusht, ohne _gitLocalTagHint).
    command cp -- "${BASH_LIBS}"/*.lib.sh "${lib}/"
    printf 'semVerBump() { touch "%s/PUSHED"; }\n' "${fixture}" > "${lib}/version.lib.sh"
    git -C "${fixture}/project" init -q -b master
    MAKE_ENV=(BASH_LIBS="${lib}")
    runMake tag-patch
    MAKE_ENV=()
    assertFailed "tag-patch: bricht mit pushender BashLib ab"
    assertOutputContains "pusht beim Taggen" "tag-patch: nennt den Grund"
    if grep -qxE '[[:space:]]+BASH_LIBS=.*' <<< "${output}"; then
        report 0 "tag-patch: Abhilfe als eigene Befehlszeile"
    else
        report 1 "tag-patch: Abhilfe als eigene Befehlszeile ${YELLOW}(keine Zeile BASH_LIBS=…)${NC}"
    fi
    assertEquals "no" "$([[ -e "${fixture}/PUSHED" ]] && echo yes || echo no)" \
        "tag-patch: semVerBump nicht aufgerufen"
    command rm -rf -- "${lib}" "${fixture}/PUSHED" "${fixture}/project/.git"
}

# PYTHON_BOOTSTRAP kommt von aussen und landet nur ueber die Umgebung im
# Rezept: Ein Wert mit Quote und Befehl wird angezeigt, nicht ausgefuehrt.
# Ohne PYTHON_BOOTSTRAP nimmt das Makefile python<Mindestversion> aus
# requires-python in pyproject.toml; ein gesetzter Wert geht vor.
testPythonBootstrapAusRequiresPython() {
    local pyproject="${fixture}/project/pyproject.toml"
    command cp -- "${pyproject}" "${pyproject}.orig"
    sed 's/^requires-python = ".*"/requires-python = ">=3.99"/' "${pyproject}.orig" > "${pyproject}"
    runMake info
    assertOutputContains "PYTHON_BOOTSTRAP = python3.99" "info: PYTHON_BOOTSTRAP aus requires-python"
    MAKE_ENV=(PYTHON_BOOTSTRAP=python-aus-der-umgebung)
    runMake info
    MAKE_ENV=()
    assertOutputContains "PYTHON_BOOTSTRAP = python-aus-der-umgebung" "info: gesetztes PYTHON_BOOTSTRAP geht vor"
    command mv -- "${pyproject}.orig" "${pyproject}"
    if grep -qE 'python3\.[0-9]+' "${fixture}/project/Makefile"; then
        report 1 "Makefile: keine feste Python-Version"
    else
        report 0 "Makefile: keine feste Python-Version"
    fi
}

testPythonBootstrapNurAusUmgebung() {
    local value="x'; touch PWNED2; echo '"
    MAKE_ENV=(PYTHON_BOOTSTRAP="${value}")
    runMake info
    assertEquals "0" "${rc}" "info: Exit 0 mit PYTHON_BOOTSTRAP voller Sonderzeichen"
    assertOutputContains "PYTHON_BOOTSTRAP = ${value}" "info: zeigt PYTHON_BOOTSTRAP unveraendert"
    runMake setup
    MAKE_ENV=()
    assertFailed "setup: unbekannter Interpreter bricht ab"
    assertOutputContains "${value} fehlt" "setup: nennt den Interpreter unveraendert"
    assertEquals "no" "$([[ -e "${fixture}/project/PWNED2" ]] && echo yes || echo no)" \
        "PYTHON_BOOTSTRAP: touch PWNED2 nicht ausgefuehrt"
    command rm -rf -- "${fixture}/project/PWNED2" "${fixture}/project/.venv"
}

# hints gibt Tipps und Links, keinen nummerierten Ablauf; fuer die Arbeitskopie
# nennt es make install.
testHintsOhneAblauf() {
    runMake hints
    if grep -qE '^[[:space:]]+[0-9]+\.' <<< "${output}"; then
        report 1 "hints: kein nummerierter Ablauf"
    else
        report 0 "hints: kein nummerierter Ablauf"
    fi
    assertOutputContains "Vor dem Commit" "hints: Tipp vor dem Commit"
}

# Ein Pfad mit Apostroph, Leerzeichen und $(…) aendert nur den Pfad in der
# Ausgabe; die Shell fuehrt nichts davon aus.
testPfadMitSonderzeichen() {
    local name="it's \$(touch PWNED)" plain="${fixture}/plainws" odd target dir normal strange odd_sq
    odd="${fixture}/${name}"
    # Wie WORKSPACE_SQ im Makefile; sed statt ${//}, das Bash 3.2 hier anders quotet.
    odd_sq="'$(printf '%s' "${odd}" | sed "s/'/'\\\\''/g")'"
    for dir in "${plain}" "${odd}"; do
        command cp -R "${fixture}/project" "${dir}"
        git -C "${dir}" init -q
        mkdir -p "${dir}/.venv"
        touch "${dir}/.venv/.installed"
    done
    for target in help info hints setup; do
        runMakeIn "${plain}" "${target}"
        normal="${output//"'${plain}'"/<WSQ>}"
        normal="${normal//"${plain}"/<WS>}"
        normal="${normal//plainws/<NAME>}"
        runMakeIn "${odd}" "${target}"
        assertEquals "0" "${rc}" "${target}: Exit 0 unter ${name}"
        strange="${output//"${odd_sq}"/<WSQ>}"
        strange="${strange//"${odd}"/<WS>}"
        strange="${strange//"${name}"/<NAME>}"
        assertEquals "${normal}" "${strange}" "${target}: gleiche Ausgabe wie im normalen Ordner"
    done
    assertEquals "no" "$([[ -e "${odd}/PWNED" || -e "${fixture}/PWNED" ]] && echo yes || echo no)" \
        "Pfad: \$(touch PWNED) nicht ausgefuehrt"
    command rm -rf -- "${odd}" "${plain}" "${fixture}/PWNED"
}

# deno aus der venv (.venv/tools), auch wenn der PATH keins kennt.
testDenoAusVenv() {
    mkdir -p "${fixture}/project/.venv/tools"
    printf '#!/bin/sh\necho "VENV-DENO $*"\n' > "${fixture}/project/.venv/tools/deno"
    chmod +x "${fixture}/project/.venv/tools/deno"
    MAKE_PATH="/usr/bin:/bin" runMake test-deno
    assertOutputContains "VENV-DENO test" "test-deno: nimmt deno aus .venv/tools"
    command rm -rf -- "${fixture}/project/.venv"
}

# Ohne Paketindex bricht setup klar ab und legt keinen Stempel an.
testSetupOhneIndexKlar() {
    MAKE_ENV=(PIP_NO_INDEX=1 PIP_FIND_LINKS=)
    runMake setup
    MAKE_ENV=()
    assertFailed "setup: ohne Paketindex Abbruch"
    assertOutputContains "Pakete nicht installiert" "setup: klare Meldung"
    assertEquals "no" "$([[ -e "${fixture}/project/.venv/.installed" ]] && echo yes || echo no)" \
        "setup: kein Stempel nach Abbruch"
    command rm -rf -- "${fixture}/project/.venv"
}

# tag-* bumpt und taggt (version-bump), committet CHANGELOG.md (changelog
# --commit) und spult develop zuletzt vor (version-bump --fast-forward), alles
# nur lokal, auch mit push.followTags; veroeffentlicht wird von Hand mit
# git push --follow-tags.
testTagPatchPushtNicht() {
    local project="${fixture}/project" remote="${fixture}/remote.git" before after start
    git init -q --bare "${remote}"
    git -C "${project}" init -q -b master
    git -C "${project}" config user.name T
    git -C "${project}" config user.email t@example.invalid
    git -C "${project}" config push.followTags true
    git -C "${project}" add -A
    git -C "${project}" commit -q -m "chore: Ausgangsstand"
    git -C "${project}" remote add origin "${remote}"
    git -C "${project}" push -q -u origin master
    git -C "${project}" branch develop
    start="$(git -C "${project}" rev-parse HEAD)"
    before="$(git --git-dir "${remote}" for-each-ref --format='%(refname) %(objectname)')"

    runMake help
    if grep -E '^[[:space:]]+tag-(major|minor|patch)[[:space:]]' <<< "${output}" | grep -qi "pushen"; then
        report 1 "help: tag-* versprechen keinen Push ${YELLOW}(pushen in der Beschreibung)${NC}"
    else
        report 0 "help: tag-* versprechen keinen Push"
    fi

    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake tag-patch
    MAKE_ENV=()
    assertEquals "0" "${rc}" "tag-patch: Exit 0 mit BashLib"
    local tag
    tag="$(git -C "${project}" tag --points-at HEAD~1 | grep '^v')"
    assertEquals "1" "$(grep -c . <<< "${tag}")" "tag-patch: Release-Tag lokal auf dem Bump-Commit"
    assertEquals "CHANGELOG.md" \
        "$(git -C "${project}" diff-tree --no-commit-id --name-only -r HEAD)" \
        "tag-patch: Changelog-Commit danach, nur CHANGELOG.md"
    if [[ -n "${tag}" ]] && git -C "${project}" show HEAD:CHANGELOG.md | grep -qF "## ${tag}"; then
        report 0 "tag-patch: Changelog nennt das neue Release"
    else
        report 1 "tag-patch: Changelog nennt das neue Release ${YELLOW}(${tag:-kein Tag} fehlt)${NC}"
    fi
    assertEquals "" "$(git -C "${project}" status --porcelain --untracked-files=no)" \
        "tag-patch: Arbeitsbaum danach sauber"
    assertEquals "$(git -C "${project}" rev-parse master)" "$(git -C "${project}" rev-parse develop)" \
        "tag-patch: develop nach dem Changelog-Commit auf master vorgespult"
    after="$(git --git-dir "${remote}" for-each-ref --format='%(refname) %(objectname)')"
    assertEquals "${before}" "${after}" "tag-patch: nichts im Remote (weder Commit noch Tag)"

    # make changelog schreibt die Datei neu, ohne zu committen.
    local head
    head="$(git -C "${project}" rev-parse HEAD)"
    command rm -f -- "${project}/CHANGELOG.md"
    runMake changelog
    assertEquals "0" "${rc}" "changelog: Exit 0"
    assertEquals "yes" "$([[ -s "${project}/CHANGELOG.md" ]] && echo yes || echo no)" \
        "changelog: CHANGELOG.md geschrieben"
    assertEquals "${head}" "$(git -C "${project}" rev-parse HEAD)" "changelog: kein Commit"
    git -C "${project}" reset -q --hard "${start}"
    git -C "${project}" branch -q -D develop
    command rm -rf -- "${project}/.git" "${remote}"
}

# version, tags und die Bump-Vorschau der Hilfe kommen aus BashLib
# (showProjectVersion, showReleaseTags, semVerNext; AgentLessons T-514,
# Befund 8): tags listet nur Release-Tags, das Makefile rechnet nichts nach.
testVersionUndTagsUeberBashLib() {
    local project="${fixture}/project" lib="${fixture}/nextlib" line
    git -C "${project}" init -q -b master
    git -C "${project}" -c user.name=T -c user.email=t@example.invalid \
        commit -q --allow-empty -m test
    git -C "${project}" -c user.name=T -c user.email=t@example.invalid \
        tag -a v0.5.0 -m "Release-Nachricht"
    git -C "${project}" tag deploy-2026-11-06

    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake tags
    assertEquals "0" "${rc}" "tags: Exit 0 mit BashLib"
    line="$(grep -E '^[[:space:]]+v0\.5\.0[[:space:]]' <<< "${output}")"
    assertEquals "1" "$(grep -c 'Release-Nachricht' <<< "${line}")" "tags: Release-Tag mit Nachricht"
    assertEquals "no" "$([[ "${output}" == *deploy-2026-11-06* ]] && echo yes || echo no)" \
        "tags: keine Nicht-Release-Tags"
    runMake version
    MAKE_ENV=()
    assertEquals "0" "${rc}" "version: Exit 0 mit BashLib"
    assertOutputContains "Release-Tag" "version: Release-Tag aus showProjectVersion"
    runMake tags
    assertFailed "tags: bricht ohne BashLib ab"
    assertOutputContains "Nur für Maintainer" "tags: nennt den Grund"

    # Die Bump-Vorschau rechnet semVerNext, nicht das Makefile.
    mkdir -p "${lib}"
    command cp -- "${BASH_LIBS}"/*.lib.sh "${lib}/"
    printf '\nsemVerNext() { echo 7.7.7; }\n' >> "${lib}/version.lib.sh"
    MAKE_ENV=(BASH_LIBS="${lib}")
    runMake help
    MAKE_ENV=()
    assertEquals "1" "$(grep -E '^[[:space:]]+tag-minor[[:space:]]' <<< "${output}" | grep -cF '→ 7.7.7')" \
        "help: tag-minor nimmt die Version aus semVerNext"

    local pattern
    for pattern in 'git describe' 'git tag --sort' 'HELP_VALUES'; do
        if grep -qF -- "${pattern}" "${project}/Makefile"; then
            report 1 "Makefile: keine eigene Logik (${pattern})"
        else
            report 0 "Makefile: keine eigene Logik (${pattern})"
        fi
    done
    command rm -rf -- "${project}/.git" "${lib}"
}

# install installiert diese Arbeitskopie editierbar mit pipx und nennt die
# Befehle aus [project.scripts]. Ein pipx-Stub protokolliert den Aufruf; eine
# echte Installation laeuft hier nicht.
testInstallMitPipx() {
    local bin="${fixture}/stubbin" log="${fixture}/pipx.log" project="${fixture}/project" cmds
    mkdir -p "${bin}"
    # shellcheck disable=SC2016  # $@ und PIPX_RC expandiert erst der Stub
    printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s"\necho "pipx-ausgabe"\nexit "${PIPX_RC:-0}"\n' "${log}" \
        > "${bin}/pipx"
    chmod +x "${bin}/pipx"

    MAKE_PATH="${bin}:/usr/bin:/bin" runMake install
    assertEquals "0" "${rc}" "install: Exit 0, wenn pipx gelingt"
    assertEquals "install|-e|--force|${project}" "$(paste -sd'|' "${log}" 2>/dev/null)" \
        "install: pipx install -e --force <Arbeitskopie>"
    cmds="$(awk -F' *= *' '/^\[/ { s = $0; next } s == "[project.scripts]" && NF > 1 { print $1 }' \
        "${project}/pyproject.toml" | paste -sd, - | sed 's/,/, /g')"
    assertOutputContains "${cmds} aus ${project}" "install: nennt alle Befehle aus pyproject.toml samt Pfad"

    # Die Befehlsliste kommt aus pyproject.toml, nicht aus dem Makefile.
    command cp -- "${project}/pyproject.toml" "${project}/pyproject.toml.orig"
    sed 's/^repo-info = /neuer-befehl = /' "${project}/pyproject.toml.orig" > "${project}/pyproject.toml"
    MAKE_PATH="${bin}:/usr/bin:/bin" runMake install
    command mv -- "${project}/pyproject.toml.orig" "${project}/pyproject.toml"
    assertOutputContains "neuer-befehl" "install: Befehlsliste aus pyproject.toml"

    MAKE_ENV=(PIPX_RC=3)
    MAKE_PATH="${bin}:/usr/bin:/bin" runMake install
    MAKE_ENV=()
    assertFailed "install: Exit ungleich 0, wenn pipx scheitert"
    assertOutputContains "pipx-ausgabe" "install: zeigt die Ausgabe von pipx"
    assertOutputContains "pipx install fehlgeschlagen" "install: nennt den Fehler"

    MAKE_PATH="/usr/bin:/bin" runMake install
    assertFailed "install: ohne pipx Abbruch"
    assertOutputContains "pipx fehlt" "install: nennt fehlendes pipx"
    assertOutputContains "https://pipx.pypa.io" "install: nennt den Weg zu pipx"

    runMake help
    if sed -n '/^ *Setup$/,/^$/p' <<< "${output}" | grep -qE '^[[:space:]]+install[[:space:]]'; then
        report 0 "help: install unter Setup"
    else
        report 1 "help: install unter Setup"
    fi
    runMake hints
    assertOutputContains "make install" "hints: nennt make install fuer die Arbeitskopie"
    command rm -rf -- "${bin}" "${log}"
}

testCleanEntferntBuildReste() {
    mkdir -p "${fixture}/project/build/lib" "${fixture}/project/src/python/demo.egg-info"
    runMake clean
    assertEquals "0" "${rc}" "clean: Exit 0"
    assertEquals "no" "$([[ -e "${fixture}/project/build" ]] && echo yes || echo no)" "clean: build/ entfernt"
    assertEquals "no" "$([[ -e "${fixture}/project/src/python/demo.egg-info" ]] && echo yes || echo no)" \
        "clean: *.egg-info entfernt"
    runMake clean
    assertEquals "0" "${rc}" "clean: wiederholbar"
}

# Ohne MakeLib, ohne eigenen clitheme-Aufruf und ohne Kopien: Ausgabe im Theme nur
# ueber BashLib (make.lib.sh, cli.lib.sh), keine Ersatzfarben, kein awk-Rezept,
# kein hint_row.
testOhneMakeLibUndKopien() {
    local makefile="${fixture}/project/Makefile" pattern
    for pattern in 'DEV_MAKE' 'colours.mk' 'hint_row' 'THEME_[A-Z_]+ *\?=' 'MAINTAINER_MARK' \
        'clitheme export' 'cli-theme' '\$\((RED|GREEN|YELLOW|BLUE|ORANGE)\)'; do
        if grep -qE -- "${pattern}" "${makefile}"; then
            report 1 "Makefile: kein ${pattern}"
        else
            report 0 "Makefile: kein ${pattern}"
        fi
    done
    if sed -n '/^help:/,/^$/p' "${makefile}" | grep -q 'awk'; then
        report 1 "Makefile: help ohne awk-Rezept"
    else
        report 0 "Makefile: help ohne awk-Rezept"
    fi
    assertEquals "no" "$([[ -e "${fixture}/project/.dev-tools.conf.sh" ]] && echo yes || echo no)" \
        "keine Pin-Config fuer clitheme (kommt ueber BashLib)"
}

# help und hints geben ueber make.lib.sh aus BashLib aus: Eine BashLib, deren
# showMakeHelp und showMakeHints Marken ausgeben, beweist den Weg.
testHilfeUndHintsUeberMakeLib() {
    local lib="${fixture}/makelib"
    mkdir -p "${lib}"
    command cp -- "${BASH_LIBS}"/*.lib.sh "${lib}/"
    printf '\nshowMakeHelp() { echo "STUB-HELP $*"; }\nshowMakeHints() { echo "STUB-HINTS"; cat; }\n' \
        >> "${lib}/make.lib.sh"
    MAKE_ENV=(BASH_LIBS="${lib}")
    runMake help
    assertEquals "0" "${rc}" "help mit make.lib.sh: Exit 0"
    assertOutputContains "STUB-HELP" "help: showMakeHelp aus make.lib.sh"
    assertOutputContains "--set minor=" "help: Bump-Vorschau als --set"
    assertOutputContains "--project project" "help: Kopfzeile ueber showMakeHelp --project"
    if [[ "${output}" == *"Please use"* ]]; then
        report 1 "help mit BashLib: keine eigene Kopfzeile im Makefile"
    else
        report 0 "help mit BashLib: keine eigene Kopfzeile im Makefile"
    fi
    runMake hints
    MAKE_ENV=()
    assertEquals "0" "${rc}" "hints mit make.lib.sh: Exit 0"
    assertOutputContains "STUB-HINTS" "hints: showMakeHints aus make.lib.sh"
    assertOutputContains "$(printf 'Diese Arbeitskopie\tmake install')" "hints: Zeilen als Beschriftung<TAB>Wert"
    command rm -rf -- "${lib}"

    # BashLib mit make.lib.sh, aber ohne showMakeHeader und --project (v0.6.0):
    # help faellt auf die schlichte Kopfzeile zurueck statt zu scheitern.
    mkdir -p "${lib}"
    command cp -- "${BASH_LIBS}"/*.lib.sh "${lib}/"
    # shellcheck disable=SC2016  # Der Rumpf gilt erst in der Stub-BashLib
    printf '\nunset -f showMakeHeader\nshowMakeHelp() { [[ $1 == --project ]] && { echo "showMakeHelp: --project ist nicht lesbar" >&2; return 1; }; echo "OLD-HELP $*"; }\n' \
        >> "${lib}/make.lib.sh"
    MAKE_ENV=(BASH_LIBS="${lib}")
    runMake help
    MAKE_ENV=()
    assertEquals "0" "${rc}" "help mit make.lib.sh ohne --project: Exit 0"
    assertOutputContains "OLD-HELP --set major=" "help ohne --project: showMakeHelp ohne --project"
    assertEquals "1" "$(grep -c 'Please use `make <target>' <<< "${output}")" "help ohne --project: schlichte Kopfzeile"
    command rm -rf -- "${lib}"

    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake help
    assertEquals "1" "$(grep -c 'Please use `make <target>' <<< "${output}")" "help mit BashLib: Kopfzeile genau einmal"
    assertOutputContains "Project: project" "help mit BashLib: Projektname in der Kopfzeile"
    runMake hints
    MAKE_ENV=()
    assertEquals "0" "${rc}" "hints mit BashLib: Exit 0"
    assertOutputContains "make install" "hints mit BashLib: Arbeitskopie"
}

# Ohne clitheme (PATH ohne ~/.local/bin) und ohne BashLib laufen help, hints und
# setup durch, ohne Escape-Folgen; help zeigt eine schlichte Liste.
testOhneClithemeUndBashLib() {
    local project="${fixture}/project" target raw
    git -C "${project}" init -q
    mkdir -p "${project}/.venv"
    touch "${project}/.venv/.installed"
    for target in help hints setup; do
        rc=0
        raw="$(cd "${project}" && env -i PATH="/usr/bin:/bin" HOME="${HOME}" \
            make --no-print-directory "${target}" 2>&1)" || rc=$?
        assertEquals "0" "${rc}" "${target}: Exit 0 ohne clitheme und BashLib"
        if [[ "${raw}" == *$'\033'* ]]; then
            report 1 "${target}: ohne clitheme keine Escape-Folgen"
        else
            report 0 "${target}: ohne clitheme keine Escape-Folgen"
        fi
        [[ "${target}" == help ]] && output="${raw}"
    done
    assertEquals "1" "$(grep -c 'Please use `make <target>' <<< "${output}")" "help ohne BashLib: schlichte Kopfzeile"
    if grep -qE '^[[:space:]]+tag-patch[[:space:]]+Release der nächsten Version' <<< "${output}"; then
        report 0 "help ohne BashLib: schlichte Liste mit Ersatz"
    else
        report 1 "help ohne BashLib: schlichte Liste mit Ersatz"
    fi
    command rm -rf -- "${project}/.git" "${project}/.venv"
}

runAll() {
    setupFixture

    echo
    echo -e "${LIGHT_BLUE}Makefile${NC}"
    echo

    testHilfeOhneBibliotheken
    testHilfeZeigtWirkung
    testHintsBuendig
    testHintsOhneAblauf
    testHintsLesenRepoAusRemote
    testHintsFuehrenKeineBefehleAusGit
    testMaintainerTargetsBrechenAb
    testRequireSetup
    testBashTestsOhneBashLib
    testEinrichtungHaengtAnPyproject
    testBashLibsAusVenv
    testSetupMitBashLibAusVenv
    testDenoAusVenv
    testSetupOhneIndexKlar
    testTagPatchPushtNicht
    testTagBrichtAbWennBashLibPusht
    testPythonBootstrapNurAusUmgebung
    testPythonBootstrapAusRequiresPython
    testPfadMitSonderzeichen
    testCleanEntferntBuildReste
    testVersionUndTagsUeberBashLib
    testInstallMitPipx
    testOhneMakeLibUndKopien
    testHilfeUndHintsUeberMakeLib
    testOhneClithemeUndBashLib

    echo
    if [[ ${tests_failed} -eq 0 ]]; then
        echo -e "  ${GREEN}${tests_run} Tests, alle gruen${NC}"
        echo
        return 0
    fi
    echo -e "  ${RED}${tests_failed} von ${tests_run} Tests fehlgeschlagen${NC}"
    echo
    return 1
}

trap teardownFixture EXIT

if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi

case "$1" in
    -r|--run)  runAll ;;
    -h|--help) usage; exit 0 ;;
    *)
        echo -e "${RED}Unbekannte Option: $1${NC}" >&2
        usage
        exit 1
        ;;
esac
