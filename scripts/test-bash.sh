#!/usr/bin/env bash
#------------------------------------------------------------------------------
# test-bash.sh — Alle Bash-Testsuiten unter tests/bash/ ausführen
#
# Die Suiten laufen mit der Bash aus dem PATH; vorausgesetzt ist Bash 5
# (Homebrew), wie für BashLib.
#
# Verwendung:
#   ./scripts/test-bash.sh --run | --help
#   make test-bash
#------------------------------------------------------------------------------
set -euo pipefail

readonly APPNAME="${0##*/}"
PROJECT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly PROJECT_ROOT

usage() {
    printf '\nUsage: %s [ options ]\n\n' "${APPNAME}"
    printf '    %-12s %s\n' "--run" "Alle Suiten mit der Bash aus dem PATH ausführen"
    printf '    %-12s %s\n\n' "--help" "Diese Hilfe anzeigen"
}

# Die Suiten binden BashLib ein (wie in den Suiten: BASH_LIBS, sonst der
# Nachbar im DevBash-Baum). Fehlt sie, einmal klar abbrechen statt in jeder Suite.
#
# Returns:
#   0 wenn BashLib lesbar ist, 1 sonst
requireBashLib() {
    local -r _LIBS="${BASH_LIBS:-${PROJECT_ROOT}/../BashLib/src}"
    [[ -r "${_LIBS}/tools.lib.sh" ]] && return 0
    # Repo-Adresse aus der Abhängigkeit in pyproject.toml, der einzigen Quelle.
    local _URL
    _URL="$(sed -n 's|.*mmit-bashlib @ git+\([^@"]*\)@.*|\1|p' "${PROJECT_ROOT}/pyproject.toml" 2>/dev/null)"
    printf '✗ BashLib fehlt (%s): Die Bash-Tests brauchen sie.\n' "${_LIBS}" >&2
    printf '  Neben ProjectTools klonen: git clone %s ../BashLib\n' \
        "${_URL:-<BashLib-Repo aus pyproject.toml>}" >&2
    printf '  danach make setup, oder BASH_LIBS auf deren src setzen.\n' >&2
    return 1
}

# Führt jede Suite aus und meldet das Ergebnis je Suite.
#
# Returns:
#   0 wenn alle Suiten grün sind, 1 sonst
runSuites() {
    local _SUITE _FAILED=0
    requireBashLib || return 1
    printf '\n%s\n' "$(bash --version | head -1)"
    for _SUITE in "${PROJECT_ROOT}"/tests/bash/*.test.sh; do
        if ! bash "${_SUITE}" --run; then
            printf '✗ %s fehlgeschlagen\n' "${_SUITE#"${PROJECT_ROOT}"/}" >&2
            _FAILED=1
        fi
    done
    return "${_FAILED}"
}

case "${1:-}" in
    --run)    runSuites ;;
    ""|-h|--help) usage ;;
    *) printf '✗ Unbekannte Option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
