#!/usr/bin/env bash
#------------------------------------------------------------------------------
# build-check.sh — Gebautes Paket wie ein externer User installieren
#
# Installiert das Wheel aus dist/ in eine frische venv, ohne die rechnerlokale
# Zuordnung von DevTools, und ruft danach projecttools --version auf (make
# build-check, Konzept DevTools T-20). Scheitert die Installation, nennt es die
# Git-Tags, die das Paket verlangt; meist liegt einer davon noch nicht auf
# GitHub. Nach dem Vorbild von scripts/build-check.sh in DevTools und CLITheme.
#
# Verwendung:
#   ./scripts/build-check.sh --run | --help
#   make build-check
#------------------------------------------------------------------------------
set -euo pipefail

readonly APPNAME="${0##*/}"

# Temporäre venv; global, weil der EXIT-Trap erst nach main läuft.
venv=""

usage() {
    printf '\nUsage: %s [ options ]\n\n' "${APPNAME}"
    printf '    %-12s %s\n' "--run" "Wheel aus dist/ ohne lokale Repos in frischer venv installieren"
    printf '    %-12s %s\n\n' "--help" "Diese Hilfe anzeigen"
}

# Gibt die Git-Abhängigkeiten aus den Metadaten des Wheels aus, je Zeile
# „Paket Tag“.
#
# Params:
#   $1 - Wheel
gitTags() {
    unzip -p "$1" '*.dist-info/METADATA' |
        sed -nE 's/^Requires-Dist: ([A-Za-z0-9._-]+) @ git\+[^@]+@([^ ;]+).*/\1 \2/p'
}

runCheck() {
    local python="${PYTHON_BOOTSTRAP:-python3.14}" log
    local built=(dist/mmit_projecttools-*.whl)
    if [[ ! -f "${built[0]}" ]]; then
        echo "  ✗ Kein Wheel unter dist/: make build" >&2
        exit 1
    fi
    venv="$(mktemp -d)"
    trap 'command rm -rf -- "${venv}"' EXIT
    "${python}" -m venv "${venv}"
    log="${venv}/pip.log"
    # Ohne GIT_CONFIG_COUNT liest git keine Einstellungen aus der Umgebung, also
    # auch keine Zuordnung; DEVTOOLS_LOCAL_SOURCES=off gilt für alles, was
    # DevTools dabei startet.
    if ! env -u GIT_CONFIG_COUNT DEVTOOLS_LOCAL_SOURCES=off GIT_TERMINAL_PROMPT=0 \
        "${venv}/bin/python" -m pip install -q --disable-pip-version-check \
        "mmit-projecttools @ file://${PWD}/${built[0]}" >"${log}" 2>&1; then
        tail -5 "${log}" >&2
        echo "  ✗ ${built[0]} lässt sich ohne lokale Repos nicht installieren" >&2
        echo "    Verlangte Git-Tags, jeder muss auf GitHub liegen (git push --follow-tags):" >&2
        gitTags "${built[0]}" | while read -r name tag; do printf '      %s %s\n' "${name}" "${tag}" >&2; done
        exit 1
    fi
    echo "  ✓ projecttools $("${venv}/bin/projecttools" --version | head -1) aus ${built[0]}, ohne lokale Repos"
}

case "${1:-}" in
    --run) runCheck ;;
    *) usage ;;
esac
