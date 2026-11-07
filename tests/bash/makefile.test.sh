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
# Geprueft wird nur, was das Makefile selbst zusagt. Wie BashLib (make.lib.sh,
# version.lib.sh) ausgibt, prueft BashLib; was tag-version, changelog und
# repo-info tun, pruefen deren Suiten (T-51).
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
# Ordner mit nur einem Link auf die Bash 5 (Homebrew), mit der diese Suite
# laeuft (setupFixture). Er steht vorn in jedem reduzierten PATH: SHELL := bash
# im Makefile nimmt die Bash aus dem PATH, /bin/bash 3.2 zaehlt nicht. Nur der
# Link, damit pipx oder clitheme aus demselben Ordner nicht mitkommen.
bash_dir=""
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

# Prueft, ob die letzte Ausgabe eine Zeile „BESCHRIFTUNG  WERT“ hat, wie
# printMakeValue sie ausgibt (Einrueckung und Abstand beliebig).
#
# Params:
#   $1 - Beschriftung
#   $2 - Wert
#   $3 - Beschreibung
assertValueLine() {
    local line rest found="no"
    while IFS= read -r line; do
        line="${line#"${line%%[![:space:]]*}"}"
        [[ "${line}" == "$1 "* ]] || continue
        rest="${line#"$1"}"
        rest="${rest#"${rest%%[![:space:]]*}"}"
        [[ "${rest}" == "$2" ]] && found="yes"
    done <<< "${output}"
    if [[ "${found}" == yes ]]; then report 0 "$3"; else report 1 "$3 ${YELLOW}(keine Zeile '$1  $2')${NC}"; fi
}

# Prueft, ob ein Exit-Code ungleich 0 ist.
#
# Params:
#   $1 - Beschreibung
assertFailed() {
    if [[ "${rc}" -ne 0 ]]; then report 0 "$1"; else report 1 "$1 ${YELLOW}(Exit-Code 0)${NC}"; fi
}

# Startet make in der Kopie mit leerer Umgebung; Ausgabe ohne Farbcodes in
# ${output}, Exit-Code in ${rc}. MAKE_PATH ersetzt den PATH, MAKE_ENV (Array)
# setzt weitere Variablen.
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
    mkdir -p "${fixture}/project" "${fixture}/bash5"
    ln -s "${BASH}" "${fixture}/bash5/bash"
    bash_dir="${fixture}/bash5"
    (cd "${PROJECT_ROOT}" && git ls-files -z --cached --others --exclude-standard |
        while IFS= read -r -d '' path; do [[ -e "${path}" || -L "${path}" ]] && printf '%s\0' "${path}"; done |
        tar --null -T - -cf - | tar -xf - -C "${fixture}/project")
}

teardownFixture() {
    if [[ -n "${fixture}" && -d "${fixture}" ]]; then
        command rm -rf -- "${fixture}"
    fi
}

# Ohne BashLib und ohne clitheme (frischer Klon vor make setup) laufen help,
# info, hints und setup durch, schlicht und ohne Escape-Folgen; help, info und
# hints nennen make setup, help listet alle Targets mit Maintainer-Markierung.
testAnzeigeOhneBashLib() {
    local project="${fixture}/project" target listed raw
    git -C "${project}" init -q
    mkdir -p "${project}/.venv"
    touch "${project}/.venv/.installed"
    for target in help info hints setup; do
        rc=0
        raw="$(cd "${project}" && env -i PATH="${bash_dir}:/usr/bin:/bin" HOME="${HOME}" \
            make --no-print-directory "${target}" 2>&1)" || rc=$?
        assertEquals "0" "${rc}" "${target}: Exit 0 ohne BashLib ${raw:+$([[ ${rc} -ne 0 ]] && printf '(%s)' "${raw}")}"
        if [[ "${raw}" == *$'\033'* ]]; then
            report 1 "${target}: ohne BashLib keine Escape-Folgen"
        else
            report 0 "${target}: ohne BashLib keine Escape-Folgen"
        fi
        output="${raw}"
        [[ "${target}" == setup ]] || assertOutputContains "make setup" "${target}: nennt make setup"
        [[ "${target}" == help ]] || continue
        for listed in check version tags tag-major tag-minor tag-patch; do
            if grep -qE "^[[:space:]]+${listed}[[:space:]]" <<< "${output}"; then
                report 0 "help: ${listed} gelistet"
            else
                report 1 "help: ${listed} gelistet ${YELLOW}(keine Zeile fuer ${listed})${NC}"
            fi
        done
        assertOutputContains "[Maintainer]" "help: Maintainer-Targets markiert"
    done
    command rm -rf -- "${project}/.git" "${project}/.venv"
}

# Mit BashLib geben help, info und hints ueber make.lib.sh aus: Exit 0,
# Kopfzeile mit Projektname, tag-* mit Version, keine Zeile ueber 100 Zeichen.
testAnzeigeMitBashLib() {
    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake help
    assertEquals "0" "${rc}" "help: Exit 0 mit BashLib"
    assertOutputContains "Project: project" "help: Kopfzeile mit Projektname"
    assertEquals "1" "$(grep -E '^[[:space:]]+tag-minor[[:space:]]' <<< "${output}" | grep -c ' → ')" \
        "help: tag-minor zeigt die Version davor und danach"
    assertHelpWidth "mit BashLib"
    runMake info
    assertEquals "0" "${rc}" "info: Exit 0 mit BashLib"
    assertValueLine "BASH_LIBS" "${BASH_LIBS}" "info: BASH_LIBS aus der Umgebung"
    runMake hints
    MAKE_ENV=()
    assertEquals "0" "${rc}" "hints: Exit 0 mit BashLib"
    assertValueLine "Diese Arbeitskopie" "make install" "hints: Arbeitskopie mit make install"
}

# Eine BashLib ohne die Funktionen von v0.8 (etwa ein BASH_LIBS auf eine
# aeltere) gilt wie keine: help und hints laufen schlicht mit Exit 0.
testAnzeigeMitAelterBashLib() {
    local lib="${fixture}/oldlib"
    mkdir -p "${lib}"
    printf 'showMakeHelp() { echo "ALT"; }\n' > "${lib}/make.lib.sh"
    MAKE_ENV=(BASH_LIBS="${lib}")
    runMake help
    assertEquals "0" "${rc}" "help: Exit 0 mit BashLib ohne showMakeTargets"
    assertOutputContains "make setup" "help: schlicht, nennt make setup"
    runMake hints
    MAKE_ENV=()
    assertEquals "0" "${rc}" "hints: Exit 0 mit BashLib ohne printMakeValue"
    command rm -rf -- "${lib}"
}

# Zeichen einer Zeichenkette, unabhaengig von der Locale (UTF-8-Folgebytes
# zaehlen nicht mit).
charCount() {
    printf '%s' "$1" | LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' '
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

# hints gibt Tipps und Links, keinen nummerierten Ablauf.
testHintsOhneAblauf() {
    runMake hints
    if grep -qE '^[[:space:]]+[0-9]+\.' <<< "${output}"; then
        report 1 "hints: kein nummerierter Ablauf"
    else
        report 0 "hints: kein nummerierter Ablauf"
    fi
    assertOutputContains "Vor dem Commit" "hints: Tipp vor dem Commit"
}

# Die Repo-Adresse kommt ueber repo-info aus git remote origin, nie fest aus
# dem Makefile: ohne Remote ein Hinweis, mit Remote dessen Owner.
testHintsLesenRepoAusRemote() {
    runMake hints
    assertOutputContains "kein Remote origin" "hints: ohne Remote ein Hinweis"
    git -C "${fixture}/project" init -q
    git -C "${fixture}/project" remote add origin git@github.com:MangoLila/bash-ProjectTools.git
    runMake hints
    assertOutputContains "https://github.com/MangoLila/bash-ProjectTools" "hints: GitHub-Link aus dem Remote"
    assertOutputContains "pipx install 'git+https://github.com/MangoLila/bash-ProjectTools.git@" \
        "hints: Installation per pipx mit URL aus dem Remote"
    command rm -rf -- "${fixture}/project/.git"
}

testMaintainerTargetsBrechenAb() {
    local target
    for target in status version tags tag-patch; do
        runMake "${target}"
        assertFailed "${target}: bricht ohne BashLib ab"
        assertOutputContains "Nur für Maintainer" "${target}: nennt den Grund"
    done
}

# version und tags laufen mit BashLib; was sie zeigen, prueft BashLib.
testVersionUndTagsMitBashLib() {
    git -C "${fixture}/project" init -q -b master
    git -C "${fixture}/project" -c user.name=T -c user.email=t@example.invalid \
        commit -q --allow-empty -m test
    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake version
    assertEquals "0" "${rc}" "version: Exit 0 mit BashLib"
    runMake tags
    MAKE_ENV=()
    assertEquals "0" "${rc}" "tags: Exit 0 mit BashLib"
    command rm -rf -- "${fixture}/project/.git"
}

testRequireSetup() {
    runMake require-setup
    assertFailed "require-setup: ohne Einrichtung Abbruch"
    assertOutputContains "make setup" "require-setup: nennt make setup"
    runMake test-python
    assertFailed "test-python: haengt an require-setup"
    runMake check
    assertFailed "check: haengt an require-setup"
    assertOutputContains "Nicht eingerichtet" "check: bricht vor den Tests ab"

    mkdir -p "${fixture}/project/.venv"
    touch "${fixture}/project/.venv/.installed"
    runMake require-setup
    assertEquals "0" "${rc}" "require-setup: Stempel aktuell"

    touch -t 203001010000 "${fixture}/project/requirements-dev.txt"
    runMake require-setup
    assertFailed "require-setup: Stempel aelter als requirements-dev.txt"
    assertOutputContains "veraltet" "require-setup: nennt veraltet"
    command rm -rf -- "${fixture}/project/.venv"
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

# Ohne BashLib bricht make test-bash einmal mit klarer Meldung ab, mit der
# Adresse aus pyproject.toml, statt in jeder Suite.
testBashTestsOhneBashLib() {
    runMake test-bash
    assertFailed "test-bash: ohne BashLib Abbruch"
    assertOutputContains "BashLib fehlt" "test-bash: nennt BashLib"
    local url
    url="$(sed -n 's|.*mmit-bashlib @ git+\([^@"]*\)@.*|\1|p' "${fixture}/project/pyproject.toml")"
    assertOutputContains "git clone ${url} " "test-bash: nennt den Weg (Adresse des Pins)"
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
    assertValueLine "BASH_LIBS" "${lib}" \
        "BASH_LIBS: aus bashlib-path der venv, nicht aus .libs/ oder dem Nachbarn"
    MAKE_ENV=(BASH_LIBS=/aus/der/umgebung)
    runMake info
    MAKE_ENV=()
    assertValueLine "BASH_LIBS" "/aus/der/umgebung" "BASH_LIBS: Umgebung geht vor"
    command rm -rf -- "${fixture}/project/.venv"
    runMake info
    assertValueLine "BASH_LIBS" "nicht gefunden (make setup)" "BASH_LIBS: ohne venv kein Fallback"
    command rm -rf -- "${fixture}/project/.libs" "${fixture}/BashLib" "${lib}"
}

# setup nennt die BashLib aus der venv und legt keine .libs-Links an.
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
    command rm -rf -- "${project}/.venv" "${project}/.git" "${lib}"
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
    assertValueLine "PYTHON_BOOTSTRAP" "python3.99" "info: PYTHON_BOOTSTRAP aus requires-python"
    MAKE_ENV=(PYTHON_BOOTSTRAP=python-aus-der-umgebung)
    runMake info
    MAKE_ENV=()
    assertValueLine "PYTHON_BOOTSTRAP" "python-aus-der-umgebung" "info: gesetztes PYTHON_BOOTSTRAP geht vor"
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
    assertValueLine "PYTHON_BOOTSTRAP" "${value}" "info: zeigt PYTHON_BOOTSTRAP unveraendert"
    runMake setup
    MAKE_ENV=()
    assertFailed "setup: unbekannter Interpreter bricht ab"
    assertOutputContains "${value} fehlt" "setup: nennt den Interpreter unveraendert"
    assertEquals "no" "$([[ -e "${fixture}/project/PWNED2" ]] && echo yes || echo no)" \
        "PYTHON_BOOTSTRAP: touch PWNED2 nicht ausgefuehrt"
    command rm -rf -- "${fixture}/project/PWNED2" "${fixture}/project/.venv"
}

# Ein Pfad mit Apostroph, Leerzeichen und $(…) aendert nur den Pfad in der
# Ausgabe; die Shell fuehrt nichts davon aus.
testPfadMitSonderzeichen() {
    local name="it's \$(touch PWNED)" plain="${fixture}/plainws" odd target dir normal strange odd_sq
    odd="${fixture}/${name}"
    # Wie WORKSPACE_SQ im Makefile.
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
    MAKE_PATH="${bash_dir}:/usr/bin:/bin" runMake test-deno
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

# Das Rezept von tag-* verknuepft drei Schritte in dieser Reihenfolge:
# tag-version, changelog --commit, tag-version --fast-forward. Danach steht der
# Tag auf dem Bump-Commit, der letzte Commit enthaelt nur CHANGELOG.md, develop
# steht auf master, und nichts ist gepusht. make changelog schreibt die Datei
# ohne Commit. Was die Werkzeuge einzeln tun, pruefen ihre Suiten.
testTagPatchVerknuepftDieSchritte() {
    local project="${fixture}/project" remote="${fixture}/remote.git" before start tag head
    git init -q --bare "${remote}"
    git -C "${project}" init -q -b master
    git -C "${project}" config user.name T
    git -C "${project}" config user.email t@example.invalid
    git -C "${project}" add -A
    git -C "${project}" commit -q -m "chore: Ausgangsstand"
    git -C "${project}" remote add origin "${remote}"
    git -C "${project}" push -q -u origin master
    git -C "${project}" branch develop
    start="$(git -C "${project}" rev-parse HEAD)"
    before="$(git --git-dir "${remote}" for-each-ref --format='%(refname) %(objectname)')"

    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake tag-patch
    MAKE_ENV=()
    assertEquals "0" "${rc}" "tag-patch: Exit 0 mit BashLib"
    tag="$(git -C "${project}" tag --points-at HEAD~1 | grep '^v')"
    assertEquals "1" "$(grep -c . <<< "${tag}")" "tag-patch: Release-Tag auf dem Bump-Commit"
    assertEquals "CHANGELOG.md" \
        "$(git -C "${project}" diff-tree --no-commit-id --name-only -r HEAD)" \
        "tag-patch: Changelog-Commit danach, nur CHANGELOG.md"
    assertEquals "$(git -C "${project}" rev-parse master)" "$(git -C "${project}" rev-parse develop)" \
        "tag-patch: develop zuletzt auf master vorgespult"
    assertEquals "${before}" "$(git --git-dir "${remote}" for-each-ref --format='%(refname) %(objectname)')" \
        "tag-patch: nichts im Remote"

    head="$(git -C "${project}" rev-parse HEAD)"
    command rm -f -- "${project}/CHANGELOG.md"
    runMake changelog
    assertEquals "yes" "$([[ -s "${project}/CHANGELOG.md" ]] && echo yes || echo no)" \
        "changelog: CHANGELOG.md geschrieben"
    assertEquals "${head}" "$(git -C "${project}" rev-parse HEAD)" "changelog: kein Commit"
    git -C "${project}" reset -q --hard "${start}"
    command rm -rf -- "${project}/.git" "${remote}"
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

    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake install
    assertEquals "0" "${rc}" "install: Exit 0, wenn pipx gelingt"
    assertEquals "install|-e|--force|${project}" "$(paste -sd'|' "${log}" 2>/dev/null)" \
        "install: pipx install -e --force <Arbeitskopie>"
    cmds="$(awk -F' *= *' '/^\[/ { s = $0; next } s == "[project.scripts]" && NF > 1 { print $1 }' \
        "${project}/pyproject.toml" | paste -sd, - | sed 's/,/, /g')"
    assertOutputContains "${cmds} aus ${project}" "install: nennt alle Befehle aus pyproject.toml samt Pfad"

    MAKE_ENV=(PIPX_RC=3)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake install
    MAKE_ENV=()
    assertFailed "install: Exit ungleich 0, wenn pipx scheitert"
    assertOutputContains "pipx-ausgabe" "install: zeigt die Ausgabe von pipx"

    MAKE_PATH="${bash_dir}:/usr/bin:/bin" runMake install
    assertFailed "install: ohne pipx Abbruch"
    assertOutputContains "https://pipx.pypa.io" "install: nennt den Weg zu pipx"
    command rm -rf -- "${bin}" "${log}"
}

testCleanEntferntBuildReste() {
    mkdir -p "${fixture}/project/build/lib" "${fixture}/project/src/python/demo.egg-info"
    runMake clean
    assertEquals "0" "${rc}" "clean: Exit 0"
    assertEquals "no" "$([[ -e "${fixture}/project/build" ]] && echo yes || echo no)" "clean: build/ entfernt"
    assertEquals "no" "$([[ -e "${fixture}/project/src/python/demo.egg-info" ]] && echo yes || echo no)" \
        "clean: *.egg-info entfernt"
}

# Das Makefile hat keine eigene Ausgabe- oder Versionslogik: kein MakeLib, kein
# Theme, kein awk/printf-Rezept fuer help, info und hints, keine von BashLib
# v0.8 entfernten Funktionen, keine eigene Versionsrechnung.
testKeineEigeneLogik() {
    local makefile="${fixture}/project/Makefile" pattern found=""
    for pattern in 'DEV_MAKE' 'colours.mk' 'hint_row' 'THEME_[A-Z_]+' 'MAINTAINER_MARK' \
        'clitheme export' 'cli-theme' 'showMakeHelp' 'showMakeHints' 'showMakeInfo' \
        'git describe' 'git tag --sort' 'HELP_VALUES' 'PLAIN_'; do
        grep -qE -- "${pattern}" "${makefile}" && found+="${pattern} "
    done
    if sed -n '/^\(help\|info\|hints\):/,/^$/p' "${makefile}" | grep -qE 'awk|printf|sed'; then
        found+="awk/printf/sed in help/info/hints "
    fi
    assertEquals "" "${found% }" "Makefile: keine eigene Ausgabe- oder Versionslogik"
}

runAll() {
    setupFixture

    echo
    echo -e "${LIGHT_BLUE}Makefile${NC}"
    echo

    testAnzeigeOhneBashLib
    testAnzeigeMitBashLib
    testAnzeigeMitAelterBashLib
    testHintsOhneAblauf
    testHintsLesenRepoAusRemote
    testMaintainerTargetsBrechenAb
    testVersionUndTagsMitBashLib
    testRequireSetup
    testEinrichtungHaengtAnPyproject
    testBashTestsOhneBashLib
    testBashLibsAusVenv
    testSetupMitBashLibAusVenv
    testPythonBootstrapAusRequiresPython
    testPythonBootstrapNurAusUmgebung
    testPfadMitSonderzeichen
    testDenoAusVenv
    testSetupOhneIndexKlar
    testTagPatchVerknuepftDieSchritte
    testInstallMitPipx
    testCleanEntferntBuildReste
    testKeineEigeneLogik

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
