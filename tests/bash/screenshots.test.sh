#!/usr/bin/env bash
#------------------------------------------------------------------------------
# screenshots.test.sh — Tests fuer src/bash/screenshots.sh
#
# Integrationstests fuer Hilfe, Optionen, Config-Suche und Beispiel-Config. Das
# Script laeuft als Prozess in einem Temp-Ordner. Aufnahmen, Doctor und die
# Pruefung im Lauf testet tests/deno/screenshots.test.ts mit echtem Chrome.
#
# Verwendung:
#   ./tests/bash/screenshots.test.sh --run
#   ./tests/bash/screenshots.test.sh --help
#
# Optionen:
#   -r | --run    Alle Tests ausfuehren
#   -h | --help   Diese Hilfe anzeigen
#------------------------------------------------------------------------------

set -uo pipefail

BASH_LIBS="${BASH_LIBS:-$(bashlib-path 2>/dev/null || true)}"
if [[ "${__COLORS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/colors.lib.sh"; fi
if [[ "${__TOOLS_LIB__:=""}"  == "" ]]; then . "${BASH_LIBS}/tools.lib.sh";  fi

APPNAME="$(basename "$0")"
readonly APPNAME

SCRIPT_UNDER_TEST="$(cd "$(dirname "$0")/../../src/bash" && pwd)/screenshots.sh"
readonly SCRIPT_UNDER_TEST

tests_run=0
tests_failed=0
fixture=""
output=""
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

# Prueft, ob die letzte Ausgabe einen Text nicht enthaelt.
#
# Params:
#   $1 - Text, der fehlen muss
#   $2 - Beschreibung
assertOutputLacks() {
    if [[ "${output}" != *"$1"* ]]; then report 0 "$2"; else report 1 "$2 ${YELLOW}(gefunden: '$1')${NC}"; fi
}

# Startet das Script im Fixture; Ausgabe in ${output}, Exit-Code in ${rc}.
runScript() {
    rc=0
    output="$(cd "${fixture}" && NO_COLOR=1 TMPDIR="${fixture}" "${SCRIPT_UNDER_TEST}" "$@" 2>&1)" || rc=$?
}

setupFixture() {
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/screenshots-test.XXXXXX")"
    fixture="$(cd "${fixture}" && pwd -P)"
}

teardownFixture() {
    [[ -n "${fixture}" ]] && command rm -rf -- "${fixture}"
}

# Ohne Argument und mit -h: Hilfe mit den Optionen, Exit 0; nichts startet.
testOhneArgumentKommtHilfe() {
    runScript
    assertEquals "0" "${rc}" "ohne Argument: Exit 0"
    assertOutputContains "--doctor" "ohne Argument: Hilfe nennt --doctor"
    assertOutputContains "--example > .screenshots.conf.json" "Hilfe: Hinweis zum Anlegen der Config"
}

testUnbekannteOptionScheitert() {
    runScript --gibt-es-nicht
    assertEquals "1" "${rc}" "unbekannte Option: Exit 1"
    assertOutputContains "Unbekannte Option: --gibt-es-nicht" "unbekannte Option: Meldung"
}

# Ohne Config: Exit 1 und der Befehl zum Anlegen, ohne Deno-Fehler.
testRunOhneConfigScheitert() {
    runScript --run
    assertEquals "1" "${rc}" "ohne Config: Exit 1"
    assertOutputContains "Config fehlt: .screenshots.conf.json" "ohne Config: nennt die Datei"
    assertOutputContains "--example > .screenshots.conf.json" "ohne Config: nennt den Befehl zum Anlegen"
}

# Die Beispiel-Config besteht die Pruefung: Der Lauf kommt bis zur Health-Abfrage (dort
# laeuft keine App) und scheitert nicht an der Config.
testBeispielConfigIstGueltig() {
    runScript --example
    printf '%s\n' "${output}" > "${fixture}/.screenshots.conf.json"
    mkdir -p "${fixture}/docs/images"
    runScript --run
    assertEquals "1" "${rc}" "Beispiel-Config ohne App: Exit 1"
    assertOutputContains "Health: http://localhost:8080/api/health antwortet nicht" \
        "Beispiel-Config: scheitert erst an der fehlenden App"
    assertOutputLacks "Config" "Beispiel-Config: kein Config-Fehler"
}

testConfigOptionGewinnt() {
    printf '{}\n' > "${fixture}/andere.json"
    runScript --run --config andere.json
    assertEquals "1" "${rc}" "--config: Exit 1 bei leerer Config"
    assertOutputContains "baseUrl: Text erwartet" "--config: liest die angegebene Datei"
}

runAll() {
    if ! command -v deno >/dev/null 2>&1; then
        echo -e "${RED}Fehler:${NC} Deno nicht gefunden, Tests uebersprungen." >&2
        return 1
    fi
    setupFixture

    echo
    echo -e "${LIGHT_BLUE}screenshots.sh${NC}"
    echo

    testOhneArgumentKommtHilfe
    testUnbekannteOptionScheitert
    testRunOhneConfigScheitert
    testBeispielConfigIstGueltig
    testConfigOptionGewinnt

    echo
    if [[ "${tests_failed}" -eq 0 ]]; then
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
