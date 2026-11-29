#!/usr/bin/env bash
#------------------------------------------------------------------------------
# makefile.test.sh — Tests fuer das Makefile nach makefile-conventions
#
# Integrationstests: Eine Kopie des Arbeitsstands (alle Dateien, die git nicht
# ignoriert, ohne .libs/ und .venv) liegt in einem Temp-Ordner, wie ein frischer
# Klon. make laeuft dort mit leerer Umgebung (env -i) und BASH_LIBS: BashLib ist
# Voraussetzung, ein Fall ohne sie wird nicht geprueft.
# Ein echtes `make setup` (venv + pip) laeuft hier nicht; die Stempeldatei
# wird fuer require-setup von Hand gelegt.
#
# Geprueft wird nur, was das Makefile selbst zusagt: Einrichtungsvertrag,
# Reihenfolge der tag-*-Schritte, Werte von aussen werden nie ausgefuehrt,
# install, clean. help, info und hints sind Aufrufe von make.lib.sh; ihre
# Ausgabe prueft BashLib, nicht diese Suite (T-51, T-54).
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

BASH_LIBS="${BASH_LIBS:-$(bashlib-path 2>/dev/null || true)}"
if [[ "${__COLORS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/colors.lib.sh"; fi
if [[ "${__TOOLS_LIB__:=""}"  == "" ]]; then . "${BASH_LIBS}/tools.lib.sh";  fi
# Bash-Libs von CLITheme fuer die Kopie: tools.lib.sh hat CLI_LIBS schon ermittelt.
CLI_LIBS="${CLI_LIBS:-$(clilib-path 2>/dev/null || true)}"

APPNAME="$(basename "$0")"
readonly APPNAME

PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
readonly PROJECT_ROOT
# Ein Python, das requires-python erfuellt, fuer Faelle mit echter venv: das hinter
# der .venv dieses Checkouts, egal welches python3 vorn im PATH steht.
PYTHON_OK="$("${PROJECT_ROOT}/.venv/bin/python" -c 'import sys; print(sys._base_executable)' 2>/dev/null || true)"
readonly PYTHON_OK


tests_run=0
tests_failed=0
fixture=""
# Ordner mit nur einem Link auf die Bash 5 (Homebrew), mit der diese Suite
# laeuft (setupFixture). Er steht vorn in jedem reduzierten PATH: SHELL := bash
# im Makefile nimmt die Bash aus dem PATH, /bin/bash von macOS zaehlt nicht. Nur der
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
    if [[ "${output}" == *"$1"* ]]; then
        report 0 "$2"
        return
    fi
    report 1 "$2 ${YELLOW}(fehlt: '$1')${NC}"
    # Ohne die Ausgabe laesst sich ein seltener Fehlschlag nicht nachvollziehen (T-80).
    printf '        | Exit %s, Ausgabe:\n' "${rc}"
    printf '%s\n' "${output}" | sed 's/^/        | /'
}

# Prueft, ob ein Exit-Code ungleich 0 ist.
#
# Params:
#   $1 - Beschreibung
assertFailed() {
    if [[ "${rc}" -ne 0 ]]; then report 0 "$1"; else report 1 "$1 ${YELLOW}(Exit-Code 0)${NC}"; fi
}

# Startet make in der Kopie mit leerer Umgebung und BASH_LIBS dieser Suite;
# Ausgabe ohne Farbcodes in ${output}, Exit-Code in ${rc}. MAKE_PATH ersetzt den
# PATH, MAKE_ENV (Array) setzt weitere Variablen und geht vor, auch BASH_LIBS=
# (dann BashLib aus .tools/ oder der .venv). stdin kommt aus /dev/null, nicht
# vom Aufrufer: Ist stdin ein Socket (Node-Aufrufer) und fehlt SHLVL (env -i),
# liest Bash im Rezept ~/.bashrc statt BASH_ENV, und make.lib.sh fehlt (T-85).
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
    output="$(cd "${dir}" && env -i PATH="${MAKE_PATH:-${PATH}}" HOME="${HOME}" BASH_LIBS="${BASH_LIBS}" CLI_LIBS="${CLI_LIBS}" \
        "${MAKE_ENV[@]+"${MAKE_ENV[@]}"}" make --no-print-directory "$@" </dev/null 2>&1)" || rc=$?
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

# require-setup richtet ein, statt abzubrechen (T-92): Fehlt die Einrichtung oder
# ist sie veraltet, laeuft make setup, auch fuer check, die test-*-Targets und
# docs-check; mit aktuellem Stempel nicht. Ohne BashLib genauso, es kommt erst mit
# setup; help, info, hints, version und tags richten dann ueber require-bash-libs
# ebenso ein (q-49, makefile-conventions „Frischer Klon“).
# Belegt ueber den devtools-Stub: make setup ruft ihn, mit DEVTOOLS_RC scheitert
# es mit „Pakete nicht installiert“.
testRequireSetup() {
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" project="${fixture}/project" target
    makeToolStubs "${bin}" "${log}"
    MAKE_ENV=(BASH_LIBS= DEVTOOLS_RC=5 "PYTHON_BOOTSTRAP=${PYTHON_OK}")
    for target in require-setup check test-python test-bash test-deno docs-check; do
        MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake "${target}"
        assertOutputContains "Pakete nicht installiert" "${target}: ohne Einrichtung laeuft make setup"
    done

    fakeVenvPython "${project}"
    touch "${project}/.venv/.installed"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    assertEquals "0" "${rc}" "require-setup: Stempel aktuell, Exit 0"
    assertEquals "no" "$([[ -s "${log}" ]] && echo yes || echo no)" \
        "require-setup: Stempel aktuell, kein make setup"

    touch -t 203001010000 "${project}/requirements-dev.txt"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    MAKE_ENV=()
    assertOutputContains "Pakete nicht installiert" \
        "require-setup: Stempel aelter als requirements-dev.txt, make setup laeuft"
    touch -t 202001010000 "${project}/requirements-dev.txt"
    command rm -rf -- "${project}/.venv"

    # Ohne BashLib laeuft genau ein make setup; scheitert es, bricht das Target
    # mit dessen Meldung ab, ohne rohe Fehler. Mit BashLib laeuft keins.
    for target in help info hints; do
        : > "${log}"
        MAKE_ENV=(BASH_LIBS= DEVTOOLS_RC=5 "PYTHON_BOOTSTRAP=${PYTHON_OK}")
        MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake "${target}"
        MAKE_ENV=()
        assertFailed "${target}: ohne BashLib und mit scheiterndem setup Abbruch"
        assertOutputContains "Pakete nicht installiert" "${target}: ohne BashLib laeuft make setup"
        assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "${target}: genau ein make setup"
        assertEquals "no" "$([[ "${output}" == *"No such file"* || "${output}" == *"not found"* ]] && echo yes || echo no)" \
            "${target}: ohne BashLib keine rohen Fehler"
        command rm -rf -- "${project}/.venv"
        : > "${log}"
        MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake "${target}"
        assertEquals "0" "$(grep -c -- '--project exec' "${log}")" "${target}: mit BashLib kein make setup"
    done
    # Bringt make setup BashLib und CLITheme, findet help beide im selben Lauf: BASH_LIBS
    # und CLI_LIBS stehen im Kopf mit =, nicht mit := (makefile-conventions, Standard-Header).
    # Der Kopf nennt Projekt und Version aus pyproject.toml (readProjectVersion).
    git -C "${project}" init -q
    command rm -rf -- "${project}/.venv" "${project}/.tools"
    : > "${log}"
    MAKE_ENV=(BASH_LIBS= CLI_LIBS= "STUB_BASHLIB=${BASH_LIBS}" "STUB_CLILIB=${CLI_LIBS}" \
        "PYTHON_BOOTSTRAP=${PYTHON_OK}")
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake help
    MAKE_ENV=()
    assertEquals "0" "${rc}" "help: nach make setup im selben Lauf Exit 0"
    assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "help: genau ein make setup"
    assertOutputContains "Alle verfügbaren Befehle anzeigen" "help: nach make setup die Hilfe"
    assertOutputContains "project $(sed -n 's/^version = "\(.*\)"$/\1/p' "${project}/pyproject.toml")" \
        "help: Kopf mit Projekt und Version"
    command rm -rf -- "${project}/.venv" "${project}/.tools" "${project}/.git"
    # repo-info braucht BashLib; beim Einlesen des Makefiles bleibt es still (T-61).
    MAKE_ENV=(BASH_LIBS= DEVTOOLS_RC=5)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake info
    MAKE_ENV=()
    assertEquals "no" "$([[ "${output}" == *"tools.lib.sh"* ]] && echo yes || echo no)" \
        "info: ohne BashLib keine rohen Fehler von repo-info"
    command rm -rf -- "${bin}" "${log}" "${project}/.venv"
}

# Der Stempel der .venv folgt den Abhaengigkeiten aus pyproject.toml (devtools
# tstamp, T-98): Ein Versionssprung wie bei make tag-* macht die Einrichtung
# nicht veraltet; eine geaenderte Abhaengigkeit, ein neuer Befehl in script-files
# oder ein geaenderter Starter (je eine Kopie in .venv/bin) startet genau ein
# make setup.
# requirements-dev.txt installiert das Projekt selbst (-e .), so kommen BashLib
# und deno aus dessen dependencies.
testEinrichtungFolgtDenAbhaengigkeiten() {
    assertEquals "yes" "$(grep -qxE -- '-e \.' "${fixture}/project/requirements-dev.txt" && echo yes)" \
        "requirements-dev.txt installiert das Projekt selbst (-e .)"
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" project="${fixture}/project"
    local pyproject="${fixture}/project/pyproject.toml"
    makeToolStubs "${bin}" "${log}"
    command cp -- "${pyproject}" "${pyproject}.orig"
    command cp -- "${project}/bin/projecttools" "${fixture}/projecttools.orig"
    fakeVenvPython "${project}"
    MAKE_ENV=(DEVTOOLS_RC=5 "PYTHON_BOOTSTRAP=${PYTHON_OK}")
    # Beim Einlesen schreibt devtools tstamp den Stempel der Abhaengigkeiten.
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake -n status
    assertEquals "yes" "$([[ -s "${project}/.venv/.dependencies" ]] && echo yes || echo no)" \
        "Einlesen: Stempel .venv/.dependencies angelegt"
    touch -t 202001010000 "${project}/.venv/.dependencies" "${project}/requirements-dev.txt" \
        "${project}/src/python/dockerhub-readme.requirements.txt"
    touch -t 202101010000 "${project}/.venv/.installed"

    sed -E 's/^version = ".*"/version = "99.0.0"/' "${pyproject}.orig" > "${pyproject}"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    assertEquals "0" "${rc}" "Versionssprung: require-setup Exit 0"
    assertEquals "0" "$(grep -c -- '--project exec' "${log}")" "Versionssprung: kein make setup"

    sed -E 's/"deno>=2"/"deno>=2.1"/' "${pyproject}.orig" > "${pyproject}"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    assertOutputContains "Pakete nicht installiert" "Abhaengigkeit geaendert: make setup laeuft"
    assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "Abhaengigkeit geaendert: genau ein make setup"

    command cp -- "${pyproject}.orig" "${pyproject}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake -n status
    touch -t 202001010000 "${project}/.venv/.dependencies"
    ln -s projecttools "${project}/bin/neu-befehl"
    sed 's|^    "bin/projecttools",$|    "bin/projecttools",\n    "bin/neu-befehl",|' "${pyproject}.orig" > "${pyproject}"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "neuer Befehl: genau ein make setup"
    command rm -f -- "${project}/bin/neu-befehl"

    command cp -- "${pyproject}.orig" "${pyproject}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake -n status
    touch -t 202001010000 "${project}/.venv/.dependencies"
    printf '# geaendert\n' >> "${project}/bin/projecttools"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    MAKE_ENV=()
    assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "geaenderter Starter: genau ein make setup"
    command mv -- "${fixture}/projecttools.orig" "${project}/bin/projecttools"
    command mv -- "${pyproject}.orig" "${pyproject}"
    command rm -rf -- "${bin}" "${log}" "${project}/.venv"
}

# Macht die Einrichtung in $1 aktuell, ohne make setup: Beim Einlesen schreibt make
# den Stempel der Abhaengigkeiten (devtools tstamp), danach kommt .venv/.installed.
# Ein Stempel in der Zukunft taugt nicht, make warnt dann mit wechselnder Sekundenzahl.
#
# Params:
#   $1 - Arbeitskopie
#   $2 - PATH fuer make, mit devtools
markSetupCurrent() {
    fakeVenvPython "$1"
    MAKE_PATH="$2" runMakeIn "$1" -n status
    touch "$1/.venv/.installed"
}

# Legt in $1 ein startbares .venv/bin/python an: Startet es nicht, ist die
# Einrichtung veraltet, und make baut die venv neu. Ein schon vorhandenes (Stub
# eines Tests) bleibt.
fakeVenvPython() {
    mkdir -p "$1/.venv/bin"
    [[ -e "$1/.venv/bin/python" ]] || printf '#!/bin/sh\nexit 0\n' > "$1/.venv/bin/python"
    chmod +x "$1/.venv/bin/python"
    touch -t 202001010000 "$1/.venv/bin/python"
}

# Schlanke echte .venv in $1 fuer Targets mit require-setup, die bin/changelog
# aufrufen: Python der Suite ohne pip, die Pakete (cli_theme, BashLib) ueber eine
# .pth-Datei aus der .venv dieses Checkouts; die Einrichtung gilt danach als aktuell.
linkedVenv() {
    local -r project="$1"
    local site
    "${PYTHON_OK}" -m venv --without-pip "${project}/.venv"
    site="$("${project}/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
    "${PROJECT_ROOT}/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_path("purelib"))' \
        > "${site}/projecttools-dev.pth"
    runMakeIn "${project}" --question .venv/.installed   # Einlesen legt .venv/.dependencies an
    touch "${project}/.venv/.installed"
}

# Legt in $1 ein bashlib-path an, das $2 ausgibt.
fakeBashlibPath() {
    mkdir -p "$1"
    printf '#!/bin/sh\necho "%s"\n' "$2" > "$1/bashlib-path"
    chmod +x "$1/bashlib-path"
}

# BashLib in der Reihenfolge nach q-12 (DevTools T-20): gesetztes BASH_LIBS,
# dann .tools/ des Checkouts, dann .venv. Ein bashlib-path im PATH (globales
# pipx) zaehlt nicht, auch wenn es vorn steht. Belegt ueber make info und setup;
# setup legt keine .libs-Links an.
testBashLibReihenfolge() {
    local project="${fixture}/project" pipx_bin="${fixture}/pipxbin" dir
    local env_lib="${fixture}/envlib" tools_lib="${fixture}/toolslib"
    local venv_lib="${fixture}/venvlib" pipx_lib="${fixture}/pipxlib"
    git -C "${project}" init -q
    for dir in "${env_lib}" "${tools_lib}" "${venv_lib}" "${pipx_lib}"; do
        mkdir -p "${dir}"
        ln -s "${BASH_LIBS}"/*.lib.sh "${dir}/"
    done
    fakeBashlibPath "${pipx_bin}" "${pipx_lib}"
    fakeBashlibPath "${project}/.tools/bin" "${tools_lib}"
    fakeBashlibPath "${project}/.venv/bin" "${venv_lib}"
    # Sonst installierte setup echt nach und ersetzte das bashlib-path der .venv.
    markSetupCurrent "${project}" "${PATH}"
    local -r path_with_pipx="${pipx_bin}:${PATH}"

    MAKE_ENV=(BASH_LIBS="${env_lib}")
    MAKE_PATH="${path_with_pipx}" runMake info
    assertOutputContains "${env_lib}" "info: gesetztes BASH_LIBS geht vor"
    MAKE_ENV=(BASH_LIBS=)
    MAKE_PATH="${path_with_pipx}" runMake info
    assertOutputContains "${tools_lib}" "info: ohne BASH_LIBS BashLib aus .tools/, nicht aus dem PATH"
    command rm -rf -- "${project}/.tools"
    MAKE_PATH="${path_with_pipx}" runMake info
    assertOutputContains "${venv_lib}" "info: ohne .tools/ BashLib aus der .venv, nicht aus dem PATH"
    MAKE_PATH="${path_with_pipx}" runMake setup
    MAKE_ENV=()
    assertEquals "0" "${rc}" "setup: Exit 0 mit BashLib aus der .venv"
    assertOutputContains "BashLib: ${venv_lib}" "setup: nennt die BashLib aus der .venv"
    assertEquals "no" "$([[ -e "${project}/.libs" ]] && echo yes || echo no)" \
        "setup: legt kein .libs/ an"
    command rm -rf -- "${project}/.venv" "${project}/.git" "${env_lib}" "${tools_lib}" \
        "${venv_lib}" "${pipx_lib}" "${pipx_bin}"
}

# Ohne PYTHON_BOOTSTRAP nimmt das Makefile python3 aus dem PATH; ein gesetzter
# Wert geht vor und landet nur ueber die Umgebung im Rezept. Ist das Python
# aelter als requires-python oder fehlt es, bricht setup ab, sagt, dass ein
# neueres Python noetig ist, und legt keine .venv an.
testPythonAusDemPath() {
    local pyproject="${fixture}/project/pyproject.toml" pybin="${fixture}/pybin" version
    version="$("${PYTHON_OK}" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
    mkdir -p "${pybin}"
    ln -s "${PYTHON_OK}" "${pybin}/python3"
    command cp -- "${pyproject}" "${pyproject}.orig"
    sed 's/^requires-python = ".*"/requires-python = ">=3.99"/' "${pyproject}.orig" > "${pyproject}"
    MAKE_PATH="${pybin}:${PATH}" runMake setup
    assertFailed "setup: zu altes Python bricht ab"
    assertOutputContains "Python 3.99 oder neuer nötig, python3 ist ${version} (${pybin}/python3): neueres Python installieren" \
        "setup: python3 aus dem PATH, Version und Pfad in der Meldung"
    assertEquals "no" "$([[ -e "${fixture}/project/.venv/bin/python" ]] && echo yes || echo no)" \
        "setup: zu altes Python legt keine venv an"
    MAKE_ENV=(PYTHON_BOOTSTRAP=python-aus-der-umgebung)
    runMake setup
    MAKE_ENV=()
    assertOutputContains "Python 3.99 oder neuer nötig, python-aus-der-umgebung ist nicht installiert" \
        "setup: gesetztes PYTHON_BOOTSTRAP geht vor"
    command mv -- "${pyproject}.orig" "${pyproject}"
    command rm -rf -- "${fixture}/project/.venv" "${pybin}"
    if grep -qE 'python3\.[0-9]+' "${fixture}/project/Makefile"; then
        report 1 "Makefile: keine feste Python-Version"
    else
        report 0 "Makefile: keine feste Python-Version"
    fi
}

# Startet .venv/bin/python nicht, weil der Link ins Leere zeigt (Homebrew hat die
# Python-Version gewechselt) oder die Datei nicht ausfuehrbar ist, baut
# require-setup die venv neu, auch bei aktuellem Stempel. Danach ist die
# Einrichtung aktuell: Der naechste Aufruf richtet nichts mehr ein.
testToteVenvWirdNeuGebaut() {
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" project="${fixture}/project"
    makeToolStubs "${bin}" "${log}"
    git -C "${project}" init -q
    MAKE_ENV=(BASH_LIBS= "STUB_BASHLIB=${BASH_LIBS}" "PYTHON_BOOTSTRAP=${PYTHON_OK}")
    mkdir -p "${project}/.venv/bin"
    ln -s /nicht/mehr/da/python3.14 "${project}/.venv/bin/python"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake -n status
    touch "${project}/.venv/.installed"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    assertEquals "0" "${rc}" "tote venv: require-setup Exit 0"
    assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "tote venv: genau ein make setup"
    assertEquals "yes" "$("${project}/.venv/bin/python" -c 'print("yes")' 2>/dev/null)" \
        "tote venv: .venv/bin/python laeuft wieder"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    assertEquals "0" "$(grep -c -- '--project exec' "${log}")" "nach dem Neubau: kein weiteres make setup"

    command rm -f -- "${project}/.venv/bin/python"
    printf '#!/bin/sh\nexit 0\n' > "${project}/.venv/bin/python"
    chmod -x "${project}/.venv/bin/python"
    touch "${project}/.venv/.installed"
    : > "${log}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
    MAKE_ENV=()
    assertEquals "1" "$(grep -c -- '--project exec' "${log}")" "nicht ausfuehrbar: genau ein make setup"
    assertEquals "yes" "$("${project}/.venv/bin/python" -c 'print("yes")' 2>/dev/null)" \
        "nicht ausfuehrbar: .venv/bin/python laeuft wieder"
    command rm -rf -- "${bin}" "${log}" "${project}/.venv" "${project}/.git"
}

# Ist .venv ein Link auf eine venv ausserhalb des Checkouts, ersetzt require-setup den
# Link durch eine eigene venv, ob deren Python laeuft oder nicht; das Ziel bleibt bis
# auf den Stempel .dependencies, wie es war (T-107). venv --clear folgte dem Link und
# leerte das Ziel. Laesst sich der Link nicht entfernen, scheitert setup vor venv.
testVerlinkteVenvWirdErsetzt() {
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" project="${fixture}/project"
    local target="${fixture}/fremde venv" python before
    makeToolStubs "${bin}" "${log}"
    git -C "${project}" init -q
    # Inhalt des Ziels ohne den Stempel, den das Einlesen hineinschreiben darf.
    snapshotTarget() {
        (cd "${target}" && find . ! -name .dependencies | sort && cat keep.txt && readlink bin/python)
    }
    makeTarget() {
        mkdir -p "${target}/bin"
        printf 'fremd\n' > "${target}/keep.txt"
        touch "${target}/.installed"
        ln -sfn "$1" "${target}/bin/python"
        ln -sfn "${target}" "${project}/.venv"
    }
    MAKE_ENV=(BASH_LIBS= "STUB_BASHLIB=${BASH_LIBS}" "PYTHON_BOOTSTRAP=${PYTHON_OK}")
    for python in /nicht/mehr/da/python3.14 "${PYTHON_OK}"; do
        makeTarget "${python}"
        before="$(snapshotTarget)"
        : > "${log}"
        MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup
        assertEquals "0" "${rc}" "verlinkte venv (${python##*/}): require-setup Exit 0"
        assertEquals "1" "$(grep -c -- '--project exec' "${log}")" \
            "verlinkte venv (${python##*/}): genau ein make setup"
        assertEquals "no" "$([[ -L "${project}/.venv" ]] && echo yes || echo no)" \
            "verlinkte venv (${python##*/}): Link durch eigene venv ersetzt"
        assertEquals "yes" "$("${project}/.venv/bin/python" -c 'print("yes")' 2>/dev/null)" \
            "verlinkte venv (${python##*/}): eigenes Python laeuft"
        assertEquals "${before}" "$(snapshotTarget)" "verlinkte venv (${python##*/}): Ziel unveraendert"
        command rm -rf -- "${project}/.venv" "${target}"
    done
    # VENV von der Kommandozeile lenkt den Neubau nicht auf einen anderen Ordner.
    makeTarget /nicht/mehr/da/python3.14
    mkdir -p "${fixture}/anderswo" && printf 'bleibt\n' > "${fixture}/anderswo/keep.txt"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake require-setup "VENV=${fixture}/anderswo"
    assertEquals "bleibt" "$(cat "${fixture}/anderswo/keep.txt" 2>/dev/null)" \
        "make VENV=…: anderer Ordner unberuehrt"
    command rm -rf -- "${project}/.venv" "${target}" "${fixture}/anderswo"
    # Schreibgeschuetzter Checkout: rm -rf scheitert am Link, venv laeuft nicht.
    makeTarget /nicht/mehr/da/python3.14
    before="$(snapshotTarget)"
    chmod 555 "${project}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake setup
    chmod 755 "${project}"
    MAKE_ENV=()
    assertFailed "Link nicht entfernbar: setup scheitert"
    assertEquals "yes" "$([[ -L "${project}/.venv" ]] && echo yes || echo no)" \
        "Link nicht entfernbar: Link bleibt"
    assertEquals "${before}" "$(snapshotTarget)" "Link nicht entfernbar: Ziel unveraendert"
    command rm -rf -- "${bin}" "${log}" "${project}/.venv" "${project}/.git" "${target}"
    unset -f snapshotTarget makeTarget
}

testPythonBootstrapNurAusUmgebung() {
    local value="x'; touch PWNED2; echo '"
    MAKE_ENV=(PYTHON_BOOTSTRAP="${value}")
    runMake setup
    MAKE_ENV=()
    assertFailed "setup: unbekannter Interpreter bricht ab"
    assertOutputContains "${value} ist nicht installiert" "setup: nennt den Interpreter unveraendert"
    assertEquals "no" "$([[ -e "${fixture}/project/PWNED2" ]] && echo yes || echo no)" \
        "PYTHON_BOOTSTRAP: touch PWNED2 nicht ausgefuehrt"
    command rm -rf -- "${fixture}/project/PWNED2" "${fixture}/project/.venv"
}

# ARGS von der Kommandozeile erreicht pytest als Worte, nie als Shell-Text.
testArgsNurAusUmgebung() {
    local venv="${fixture}/project/.venv"
    mkdir -p "${venv}/bin"
    printf '#!/bin/sh\necho "PYTEST-ARGS $*"\n' > "${venv}/bin/python"
    fakeVenvPython "${fixture}/project"
    touch "${venv}/.installed"
    runMake test-python "ARGS=-k x; touch PWNED3"
    assertEquals "no" "$([[ -e "${fixture}/project/PWNED3" ]] && echo yes || echo no)" \
        "ARGS: ; touch PWNED3 nicht ausgefuehrt"
    runMake test-python "ARGS=-k changelog"
    assertOutputContains "PYTEST-ARGS -m pytest -q tests/python -k changelog" "ARGS: als Worte an pytest"
    command rm -rf -- "${fixture}/project/PWNED3" "${venv}"
}

# Ein Pfad mit Apostroph, Leerzeichen und $(…) aendert nur den Pfad in der
# Ausgabe; die Shell fuehrt nichts davon aus. Geprueft wird das Makefile, darum
# der devtools-Stub: Das echte devtools lehnt einen Checkout-Pfad mit $ selbst ab
# (DevTools T-53), sein Verhalten haengt also vom installierten Stand ab.
testPfadMitSonderzeichen() {
    local name="it's \$(touch PWNED)" plain="${fixture}/plainws" odd target dir normal strange odd_sq
    local bin="${fixture}/stubbin" log="${fixture}/tools.log"
    makeToolStubs "${bin}" "${log}"
    local MAKE_PATH="${bin}:${PATH}"
    odd="${fixture}/${name}"
    # Wie WORKSPACE_SQ im Makefile.
    odd_sq="'$(printf '%s' "${odd}" | sed "s/'/'\\\\''/g")'"
    for dir in "${plain}" "${odd}"; do
        command cp -R "${fixture}/project" "${dir}"
        git -C "${dir}" init -q
        # Sonst installierte setup echt nach, und pip-Warnungen (Cache) erschienen nur
        # in einem der beiden Ordner.
        markSetupCurrent "${dir}" "${MAKE_PATH}"
    done
    for target in setup require-setup; do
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
    assertEquals "2" "$(grep -cx 'devtools --project install' "${log}")" \
        "Pfad: setup ruft devtools in beiden Ordnern"
    command rm -rf -- "${odd}" "${plain}" "${fixture}/PWNED" "${bin}" "${log}"
}

# deno aus der venv (.venv/tools), auch wenn der PATH keins kennt.
testDenoAusVenv() {
    mkdir -p "${fixture}/project/.venv/tools"
    printf '#!/bin/sh\necho "VENV-DENO $*"\n' > "${fixture}/project/.venv/tools/deno"
    chmod +x "${fixture}/project/.venv/tools/deno"
    # Eingerichtet: Stempel der Abhaengigkeiten aelter als der der Einrichtung.
    touch -t 202001010000 "${fixture}/project/.venv/.dependencies"
    fakeVenvPython "${fixture}/project"
    touch "${fixture}/project/.venv/.installed"
    MAKE_PATH="${bash_dir}:/usr/bin:/bin" runMake test-deno
    assertOutputContains "VENV-DENO test" "test-deno: nimmt deno aus .venv/tools"
    command rm -rf -- "${fixture}/project/.venv"
}

# Ohne Paketindex bricht setup klar ab und legt keinen Stempel an.
testSetupOhneIndexKlar() {
    MAKE_ENV=(PIP_NO_INDEX=1 PIP_FIND_LINKS= "PYTHON_BOOTSTRAP=${PYTHON_OK}")
    runMake setup
    MAKE_ENV=()
    assertFailed "setup: ohne Paketindex Abbruch"
    assertOutputContains "Pakete nicht installiert" "setup: klare Meldung"
    assertEquals "no" "$([[ -e "${fixture}/project/.venv/.installed" ]] && echo yes || echo no)" \
        "setup: kein Stempel nach Abbruch"
    command rm -rf -- "${fixture}/project/.venv"
}

# Ohne den DevTools-Starter bricht setup ab, nennt den Installationsbefehl mit
# Quelle und Tag aus .dev-tools.conf.sh und legt keine .venv an.
testSetupOhneStarter() {
    local tag
    tag="$(sed -n 's/^DEVTOOLS_TAG=//p' "${fixture}/project/.dev-tools.conf.sh")"
    MAKE_PATH="${bash_dir}:/usr/bin:/bin" runMake setup
    assertFailed "setup: ohne devtools Abbruch"
    assertOutputContains "devtools fehlt: pipx install 'git+https://github.com/MikeMitterer/python-devtools.git@${tag}'" \
        "setup: nennt den Starter mit Tag aus .dev-tools.conf.sh"
    assertEquals "no" "$([[ -e "${fixture}/project/.venv" ]] && echo yes || echo no)" \
        "setup: keine .venv ohne devtools"
    command rm -rf -- "${fixture}/project/.venv"
}

# Das Rezept von tag-* verknuepft drei Schritte in dieser Reihenfolge:
# tag-version, changelog --commit, tag-version --fast-forward. Danach steht der
# Tag auf dem Bump-Commit, der letzte Commit enthaelt nur CHANGELOG.md, develop
# steht auf master, und nichts ist gepusht. make changelog schreibt die Datei
# ohne Commit. Was die Werkzeuge einzeln tun, pruefen ihre Suiten.
testTagPatchVerknuepftDieSchritte() {
    local project="${fixture}/project" remote="${fixture}/remote.git" before start tag head
    # Make wertet $ in einer Variablen von aussen beim Export an das Rezept aus (T-63)
    local -r msg="-- \"Fix\" & 'so' \$HOME \$\$ \$(shell touch PWNED) \$(touch PWNED2)"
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
    linkedVenv "${project}"

    MAKE_ENV=(BASH_LIBS="${BASH_LIBS}")
    runMake tag-patch "MSG=${msg}"
    MAKE_ENV=()
    assertEquals "0" "${rc}" "tag-patch: Exit 0 mit BashLib"
    tag="$(git -C "${project}" tag --points-at HEAD~1 | grep '^v')"
    assertEquals "1" "$(grep -c . <<< "${tag}")" "tag-patch: Release-Tag auf dem Bump-Commit"
    assertEquals "${msg}" "$(git -C "${project}" tag --list --format='%(contents:subject)' "${tag}")" \
        "tag-patch: MSG unveraendert als Tag-Nachricht"
    assertEquals "1" "$(grep -cF -- "${msg}" "${project}/CHANGELOG.md")" \
        "tag-patch: MSG unveraendert in CHANGELOG.md"
    assertEquals "no" "$([[ -e "${project}/PWNED" || -e "${project}/PWNED2" ]] && echo yes || echo no)" \
        "tag-patch: nichts aus MSG ausgefuehrt"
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
    command rm -rf -- "${project}/.git" "${remote}" "${project}/.venv"
}

# Legt in $1 Stubs fuer devtools und pipx an; beide haengen ihren Aufruf an $2 an.
# devtools fuehrt den Befehl hinter -- aus (wie devtools exec), DEVTOOLS_RC laesst
# es scheitern; mit STUB_BASHLIB legt exec statt dessen .venv/bin/bashlib-path an,
# das STUB_BASHLIB ausgibt (wie pip mit BashLib, ohne Netz); tstamp reicht es an
# das installierte devtools weiter (schreibt nur den Stempel); pipx gibt bei list
# PIPX_LIST aus und endet mit PIPX_RC. Wie das echte (1.19) meldet pipx Fortschritt
# und Ergebnis auf stderr, mit --quiet nichts; seine Fehlermeldung steht immer da.
makeToolStubs() {
    local -r bin="$1" log="$2"
    local real
    real="$(command -v devtools || true)"
    mkdir -p "${bin}"
    cat > "${bin}/devtools" <<STUB
#!/bin/sh
# tstamp schreibt nur einen Stempel: an das echte devtools, ohne Eintrag im Log.
[ "\$2" = tstamp ] && [ -x "${real}" ] && exec "${real}" "\$@"
# devtools --project install bringt CLITheme nach .tools/: clilib-path nennt STUB_CLILIB.
if [ -n "\${STUB_CLILIB:-}" ] && [ "\$2" = install ]; then
    mkdir -p .tools/bin && printf '#!/bin/sh\necho "%s"\n' "\${STUB_CLILIB}" > .tools/bin/clilib-path
    chmod +x .tools/bin/clilib-path
fi
echo "devtools \$*" >> "${log}"
[ -n "\${DEVTOOLS_RC:-}" ] && exit "\${DEVTOOLS_RC}"
if [ -n "\${STUB_BASHLIB:-}" ] && [ "\$2" = exec ]; then
    mkdir -p .venv/bin && printf '#!/bin/sh\necho "%s"\n' "\${STUB_BASHLIB}" > .venv/bin/bashlib-path
    chmod +x .venv/bin/bashlib-path; exit 0
fi
while [ "\$#" -gt 0 ] && [ "\$1" != "--" ]; do shift; done
[ "\$#" -gt 0 ] && { shift; exec "\$@"; }
exit 0
STUB
    cat > "${bin}/pipx" <<STUB
#!/bin/sh
echo "pipx \$*" >> "${log}"
[ "\$1" = list ] && { printf '%s\\n' "\${PIPX_LIST:-}"; exit 0; }
[ -z "\${PIPX_RC:-}" ] || { echo "pipx kaputt" >&2; exit "\${PIPX_RC}"; }
case " \$* " in *" --quiet "*) ;; *) { echo "creating virtual environment..."; echo "done! These apps are now available"; } >&2 ;; esac
exit 0
STUB
    chmod +x "${bin}/devtools" "${bin}/pipx"
}

# setup bringt die Werkzeuge mit devtools --project install nach .tools/ (Konzept
# DevTools T-43); bei aktuellem Stempel bleibt die .venv, wie sie ist.
testSetupBringtWerkzeuge() {
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" project="${fixture}/project"
    makeToolStubs "${bin}" "${log}"
    git -C "${project}" init -q
    fakeVenvPython "${project}" && touch "${project}/.venv/.installed"
    MAKE_ENV=(BASH_LIBS=)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake setup
    MAKE_ENV=()
    assertEquals "0" "${rc}" "setup: Exit 0 mit Starter"
    assertEquals "yes" "$(grep -qx 'devtools --project install' "${log}" && echo yes)" \
        "setup: devtools --project install"
    command rm -rf -- "${bin}" "${log}" "${project}/.venv" "${project}/.git"
}

# build richtet fehlende Einrichtung selbst ein, statt mit „make setup“ abzubrechen:
# Ohne .venv laeuft die Einrichtung an (hier scheitert sie am devtools-Stub).
testBuildOhneSetup() {
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" python
    python="${PYTHON_OK}"
    makeToolStubs "${bin}" "${log}"
    MAKE_ENV=(DEVTOOLS_RC=5 "PYTHON_BOOTSTRAP=${python}")
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake build
    MAKE_ENV=()
    assertFailed "build: scheitert mit scheiterndem devtools"
    assertOutputContains "Pakete nicht installiert" "build: richtet die .venv selbst ein"
    command rm -rf -- "${bin}" "${log}" "${fixture}/project/.venv"
}

# install installiert die Arbeitskopie editierbar fuer den User, ueber devtools exec
# und ohne setup und BashLib; fehlt der Starter, installiert install ihn zuerst; in
# einem Worktree bricht es ab und nennt den Hauptcheckout; uninstall entfernt nur,
# was installiert ist.
testInstallUndUninstall() {
    local bin="${fixture}/stubbin" log="${fixture}/tools.log" project="${fixture}/project"
    local tag wt="${fixture}/wt"
    tag="$(sed -n 's/^DEVTOOLS_TAG=//p' "${project}/.dev-tools.conf.sh")"
    makeToolStubs "${bin}" "${log}"
    git -C "${project}" init -q
    MAKE_ENV=(BASH_LIBS=)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake install
    assertEquals "0" "${rc}" "install: Exit 0 ohne setup und ohne BashLib"
    assertEquals "yes" "$(grep -qx "pipx install --force --quiet --editable ${project}" "${log}" && echo yes)" \
        "install: pipx install --force --quiet --editable <Arbeitskopie>"
    assertOutputContains "✓ mmit-projecttools aus ${project}" "install: Statuszeile nennt Paket und Arbeitskopie"
    assertEquals "no" "$([[ "${output}" == *"These apps"* ]] && echo yes || echo no)" \
        "install: keine Meldungen von pipx, auch nicht von stderr"
    assertEquals "no" "$([[ "${output}" == *"creating virtual environment"* ]] && echo yes || echo no)" \
        "install: kein Fortschritt von pipx"
    assertEquals "yes" "$(grep -q '^devtools --project exec -- pipx install' "${log}" && echo yes)" \
        "install: ueber devtools --project exec (Zuordnung)"
    assertEquals "no" "$([[ -e "${project}/.venv/.installed" ]] && echo yes || echo no)" "install: kein setup"

    : > "${log}"
    MAKE_ENV=(BASH_LIBS= PIPX_RC=3)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake install
    assertFailed "install: Exit ungleich 0, wenn pipx scheitert"
    assertOutputContains "pipx kaputt" "install: Meldung von pipx trotz --quiet, wenn es scheitert"
    assertEquals "no" "$([[ "${output}" == *"✓ mmit-projecttools aus"* ]] && echo yes || echo no)" \
        "install: keine Erfolgszeile, wenn pipx scheitert"

    : > "${log}"
    command rm -f -- "${bin}/devtools"
    MAKE_ENV=(BASH_LIBS=)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake install
    assertEquals "yes" \
        "$(grep -qx "pipx install git+https://github.com/MikeMitterer/python-devtools.git@${tag}" "${log}" && echo yes)" \
        "install: ohne Starter installiert es ihn mit Tag aus .dev-tools.conf.sh"
    makeToolStubs "${bin}" "${log}"

    git -C "${project}" add -A
    git -C "${project}" -c user.email=t@t -c user.name=t commit -q -m init
    git -C "${project}" worktree add -q "${wt}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMakeIn "${wt}" install
    assertFailed "install: im Worktree Abbruch"
    assertOutputContains "make install nur im Hauptcheckout: make -C '${project}' install" \
        "install: nennt den Hauptcheckout"

    # Mit Apostroph und Leerzeichen im Pfad bleibt der genannte Befehl kopierbar.
    local odd="${fixture}/it's main" oddwt="${fixture}/oddwt" command
    command cp -R "${project}" "${odd}"
    git -C "${odd}" worktree prune
    git -C "${odd}" worktree add -q "${oddwt}"
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMakeIn "${oddwt}" install
    command="$(sed -n 's/.*make install nur im Hauptcheckout: //p' <<< "${output}" | head -1)"
    assertEquals "0" "$(bash -n -c "${command}" 2>/dev/null && echo 0 || echo 1)" \
        "install: Befehl mit Apostroph im Pfad ist gueltige Shell"
    # Ohne Backslash: BashLib bis v0.10 gibt Meldungen mit printf %b aus, das \' verschluckte.
    assertEquals "no" "$([[ "${command}" == *\\* ]] && echo yes || echo no)" \
        "install: Befehl ohne Backslash, uebersteht printf %b"
    eval "set -- ${command}"
    assertEquals "${odd}" "${3:-}" "install: Befehl nennt den Hauptcheckout unveraendert"
    # hints nennt aus dem Worktree denselben Befehl fuer den Hauptcheckout.
    local saved_env=("${MAKE_ENV[@]+"${MAKE_ENV[@]}"}")
    MAKE_ENV=()
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMakeIn "${oddwt}" hints
    MAKE_ENV=("${saved_env[@]+"${saved_env[@]}"}")
    command="$(sed -n 's/.*Diese Arbeitskopie *//p' <<< "${output}" | head -1)"
    eval "set -- ${command}"
    assertEquals "make -C ${odd} install" "${1:-} ${2:-} ${3:-} ${4:-}" \
        "hints: aus dem Worktree make -C <Hauptcheckout> install"
    command rm -rf -- "${odd}" "${oddwt}"

    : > "${log}"
    MAKE_ENV=(BASH_LIBS= "PIPX_LIST=mmit-projecttools 0.8.0")
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake uninstall
    assertEquals "yes" "$(grep -qx 'pipx uninstall --quiet mmit-projecttools' "${log}" && echo yes)" \
        "uninstall: pipx uninstall --quiet mmit-projecttools"
    assertOutputContains "✓ mmit-projecttools entfernt" "uninstall: Statuszeile"
    assertEquals "no" "$([[ "${output}" == *"These apps"* ]] && echo yes || echo no)" \
        "uninstall: keine Meldungen von pipx"
    MAKE_ENV=(BASH_LIBS= "PIPX_LIST=mmit-projecttools 0.8.0" PIPX_RC=3)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake uninstall
    assertFailed "uninstall: Exit ungleich 0, wenn pipx scheitert"
    assertOutputContains "pipx kaputt" "uninstall: Meldung von pipx trotz --quiet, wenn es scheitert"
    assertEquals "no" "$([[ "${output}" == *"entfernt"* ]] && echo yes || echo no)" \
        "uninstall: keine Erfolgszeile, wenn pipx scheitert"
    : > "${log}"
    MAKE_ENV=(BASH_LIBS= PIPX_LIST=)
    MAKE_PATH="${bin}:${bash_dir}:/usr/bin:/bin" runMake uninstall
    MAKE_ENV=()
    assertEquals "0" "${rc}" "uninstall: ohne Installation Exit 0"
    assertOutputContains "nicht installiert" "uninstall: sagt, dass nichts installiert ist"
    assertEquals "no" "$(grep -q 'pipx uninstall' "${log}" && echo yes || echo no)" \
        "uninstall: ruft pipx uninstall nicht auf"
    command rm -rf -- "${bin}" "${log}" "${wt}" "${project}/.git"
}

# clean setzt den Checkout zurueck: Einrichtung und Build-Reste.
testCleanSetztCheckoutZurueck() {
    local project="${fixture}/project" dir
    mkdir -p "${project}/build/lib" "${project}/dist" "${project}/.venv/bin" "${project}/.tools/bin" \
        "${project}/src/python/demo.egg-info"
    touch "${project}/.venv/.installed"
    runMake clean
    assertEquals "0" "${rc}" "clean: Exit 0"
    for dir in build dist .venv .tools src/python/demo.egg-info; do
        assertEquals "no" "$([[ -e "${project}/${dir}" ]] && echo yes || echo no)" "clean: ${dir} entfernt"
    done
}

# info zeigt den Stand der Werkzeuge, auch ohne Starter.
testInfoZeigtWerkzeuge() {
    local tag
    tag="$(sed -n 's/^DEVTOOLS_TAG=//p' "${fixture}/project/.dev-tools.conf.sh")"
    MAKE_PATH="${bash_dir}:/usr/bin:/bin" runMake info
    assertEquals "0" "${rc}" "info: ohne Starter Exit 0"
    assertOutputContains "${tag}" "info: nennt DEVTOOLS_TAG"
    assertOutputContains "fehlt" "info: ohne Starter fehlt"
}

# Das Makefile hat keine eigene Ausgabe- oder Versionslogik: kein MakeLib, kein
# Theme, kein awk/printf-Rezept fuer help, info und hints, keine von BashLib
# v0.8 entfernten Funktionen, keine eigene Versions- oder pipx-Logik.
testKeineEigeneLogik() {
    local makefile="${fixture}/project/Makefile" pattern found=""
    # Der Standard-Header holt das Theme einmal (CLITHEME_EXPORT); sonst kennt das Makefile
    # kein Theme. Die Ausgabefunktionen von BashLib (make.lib.sh) gibt es nicht mehr (T-108).
    for pattern in 'DEV_MAKE' 'colours.mk' 'hint_row' 'THEME_[A-Z_]+' 'MAINTAINER_MARK' \
        'clitheme export' 'cli-theme' 'showMakeHelp' 'showMakeHints' 'showMakeInfo' 'make-output' \
        'git describe' 'git tag --sort' 'HELP_VALUES' 'PLAIN_' 'printMake' 'showMakeHeader' \
        'showProjectVersion' 'showReleaseTags' 'BASH_LIBS\}/(make|cli)\.lib\.sh' '\{(major|minor|patch)\}'; do
        grep -vE 'CLITHEME_EXPORT' "${makefile}" | grep -qE -- "${pattern}" && found+="${pattern} "
    done
    if sed -n '/^\(help\|info\|hints\):/,/^$/p' "${makefile}" | grep -qE 'awk|printf|sed'; then
        found+="awk/printf/sed in help/info/hints "
    fi
    # help, info und hints laden nur make.lib.sh von CLITheme, nicht tools.lib.sh (T-43).
    grep -qF 'BASH_LIBS}/tools.lib.sh' "${makefile}" && found+="tools.lib.sh statt make.lib.sh "
    # make install laeuft ueber installEditablePackage aus make.lib.sh (T-59).
    grep -qE -- 'PACKAGE_CMDS|pipx install -e' "${makefile}" && found+="eigene pipx-Logik in install "
    assertEquals "" "${found% }" "Makefile: keine eigene Ausgabe- oder Versionslogik"
}

runAll() {
    setupFixture

    echo
    echo -e "${LIGHT_BLUE}Makefile${NC}"
    echo

    testRequireSetup
    testEinrichtungFolgtDenAbhaengigkeiten
    testBashLibReihenfolge
    testPythonAusDemPath
    testToteVenvWirdNeuGebaut
    testVerlinkteVenvWirdErsetzt
    testPythonBootstrapNurAusUmgebung
    testArgsNurAusUmgebung
    testPfadMitSonderzeichen
    testDenoAusVenv
    testSetupOhneIndexKlar
    testSetupOhneStarter
    testTagPatchVerknuepftDieSchritte
    testSetupBringtWerkzeuge
    testBuildOhneSetup
    testInstallUndUninstall
    testCleanSetztCheckoutZurueck
    testInfoZeigtWerkzeuge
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
