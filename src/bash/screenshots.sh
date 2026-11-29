#!/usr/bin/env bash
#------------------------------------------------------------------------------
# screenshots.sh — Anleitungsbilder einer laufenden App nach der Projekt-Config aufnehmen
#
# Was aufgenommen wird, steht in .screenshots.conf.json im Projekt-Root: Basisadresse,
# Zielordner, Fenstergröße, Sprache, Farbschema, localStorage-Vorbelegung und die
# Aufnahmen mit ihren Schritten. Die Config ist JSON statt eines Bash-Snippets, weil
# Aufnahmen geordnete Schritte brauchen; sie wird nur gelesen, nie ausgeführt.
#
# Chrome läuft sichtbar mit Wegwerf-Profil auf dem Hauptmonitor, links 100 px frei.
# In den Zielordner kommen die Bilder nur, wenn der ganze Satz gelingt. Die App startet
# das Werkzeug nicht; sie muss unter der Basisadresse laufen.
#
# Voraussetzung: Deno 2, clitheme ab 0.14.0, Google Chrome (oder CHROME_PATH).
#
# Die Aufnahme macht src/deno/screenshots.ts. Dieses Skript prüft vorher die Config
# (--plan) und setzt daraus die Deno-Rechte: schreiben nur in Arbeits- und Zielordner,
# Netz nur zur Basisadresse, starten nur Chrome und clitheme. Deno sieht nur eine feste,
# kleine Umgebung (SCREENSHOTS_ENV), weil playwright-core die ganze Umgebung liest.
#
# Verwendung:
#   screenshots.sh --run
#   screenshots.sh --doctor
#   screenshots.sh --example > .screenshots.conf.json
#
# Optionen:
#   -r | --run           Alle Aufnahmen der Config machen
#   -d | --doctor        Chrome, Hauptmonitor und Adressen prüfen, ohne Aufnahme
#   -c | --config DATEI  Andere Config (Default: .screenshots.conf.json)
#   -e | --example       Beispiel-Config auf stdout ausgeben
#   -v | --verbose       Jeden Schritt und die Deno-Rechte zeigen
#   -h | --help          Diese Hilfe anzeigen
#
# Exit-Code: 0 alles aufgenommen bzw. in Ordnung, 1 Config ungültig, Schritt oder Prüfung
# gescheitert (die Meldung nennt Bild und Schritt), 2 falscher Aufruf der Deno-Prüfung.
#------------------------------------------------------------------------------

set -euo pipefail

# Ausgabe im Theme von clitheme aus cli.lib.sh von CLITheme (code-conventions, cli.md);
# ein gesetztes CLI_LIBS geht vor. BashLib braucht das Skript nicht.
if ! CLI_LIBS="${CLI_LIBS:-$(clilib-path)}"; then
    echo "clilib-path fehlt: pipx install mmit-clitheme" >&2
    exit 1
fi
# shellcheck source=/dev/null  # der Ordner kommt von clilib-path
. "${CLI_LIBS}/cli.lib.sh"

# Als pipx-Befehl setzt projecttools.cli den Befehlsnamen; Kinder erben ihn nicht.
# Er gilt nur fuer Hilfe und Tipps, die Config folgt immer dem Script-Namen.
APPNAME="${PROJECTTOOLS_APPNAME:-$(basename "$0")}"
unset PROJECTTOOLS_APPNAME
readonly APPNAME

CONFIG_DISPLAY=".$(basename "$0" .sh).conf.json"
readonly CONFIG_DISPLAY
SCREENSHOTS_TS="$(cd "$(dirname "$0")/../deno" && pwd)/screenshots.ts"
CLITHEME_MAP_TS="$(dirname "${SCREENSHOTS_TS}")/clitheme-map.ts"
readonly SCREENSHOTS_TS CLITHEME_MAP_TS

# Umgebung des Deno-Laufs: nur diese Variablen, sofern gesetzt; TMPDIR zeigt auf den
# Arbeitsordner. HOME und PATH braucht Deno für Cache und clitheme, die übrigen
# wählen Theme, Farben und Chrome.
SCREENSHOTS_ENV=(HOME PATH TERM NO_COLOR CLI_THEME XDG_CONFIG_HOME DENO_DIR CHROME_PATH LANG)
readonly SCREENSHOTS_ENV

WORKDIR=""

# Zeigt die Verwendungshinweise an.
#
# Aufbau: Usage-Zeile, Optionen mit usageLine(), Hints-Sektion.
usage() {
    echo
    echo "Usage: ${APPNAME} [ options ]"
    echo
    usageLine "-r | --run          " "Alle Aufnahmen der Config machen; Zielordner nur bei vollem Erfolg"
    usageLine "-d | --doctor       " "Chrome, Hauptmonitor und Adressen prüfen, ohne Aufnahme"
    usageLine "-c | --config DATEI " "Alternative Config-Datei (Default: ${CONFIG_DISPLAY})"
    usageLine "-e | --example      " "Gültige Beispiel-Config auf stdout ausgeben (umleitbar)"
    usageLine "-v | --verbose      " "Jeden Schritt und die Deno-Rechte zeigen"
    usageLine "-h | --help         " "Diese Hilfe anzeigen"
    printThemeHeading "Hints"
    printThemeValue "Config anlegen" "${APPNAME} --example > ${CONFIG_DISPLAY}"
    printThemeValue "Vorab prüfen" "${APPNAME} --doctor"
    printThemeValue "Bilder aufnehmen" "${APPNAME} --run"
    printThemeValue "Andere Config" "${APPNAME} --run --config docs/.screenshots.conf.json"
    echo
}

# Gibt eine gültige Beispiel-Config aus (App ohne Anmeldung auf localhost).
printConfigExample() {
    cat <<'EOF'
{
  "baseUrl": "http://localhost:8080",
  "healthUrl": "/api/health",
  "outputDir": "docs/images",
  "viewport": { "width": 1440, "height": 900 },
  "locale": "en-US",
  "colorScheme": "light",
  "localStorage": { "app.locale": "en" },
  "settle": { "delayMs": 500 },
  "shots": [
    {
      "name": "dashboard.png",
      "steps": [{ "goto": "/" }, { "waitFor": "main" }]
    },
    {
      "name": "detail.png",
      "steps": [{ "click": "text=Details" }, { "waitFor": "main section" }],
      "element": "main section"
    }
  ]
}
EOF
}

# Fehlt Deno oder clitheme, Abbruch mit den Wegen zur Installation.
requireDeno() {
    if ! command -v deno >/dev/null 2>&1; then
        { printThemeStatus "✗" "Deno nicht gefunden; ProjectTools mit pipx bringt deno mit:" ERR
          printThemeHint "pipx reinstall mmit-projecttools"
          printThemeHint "Sonst Deno 2 installieren: https://docs.deno.com/runtime/"; } >&2
        exit 1
    fi
    if ! CLITHEME_MAP="$(deno run --quiet --allow-run=clitheme "${CLITHEME_MAP_TS}")"; then
        { printThemeStatus "✗" "clitheme ab 0.14.0 fehlt (clitheme export --deno); installieren oder aktualisieren:" ERR
          printThemeHint "${THEME_CLITHEME_INSTALL}"
          printThemeHint "pipx upgrade mmit-clitheme"; } >&2
        exit 1
    fi
    readonly CLITHEME_MAP
}

# Prüft die Config (nur lesen) und setzt OUTPUT_DIR, NET_HOST und CHROME aus --plan.
#
# Params:
#   $1 - Config-Datei
readPlan() {
    local plan key value
    plan="$(deno run --quiet --no-prompt --import-map="${CLITHEME_MAP}" --allow-read --allow-env=CHROME_PATH \
        "${SCREENSHOTS_TS}" --plan --config "$1")" || exit 1
    while IFS=$'\t' read -r key value; do
        case "${key}" in
            output) OUTPUT_DIR="${value}" ;;
            net) NET_HOST="${value}" ;;
            chrome) CHROME="${value}" ;;
        esac
    done <<< "${plan}"
    readonly OUTPUT_DIR NET_HOST CHROME
}

# Startet screenshots.ts mit den Rechten aus readPlan in fester Umgebung.
#
# Params:
#   $1 - Modus (--run oder --doctor)
#   $2 - Config-Datei
#   $3 - "verbose" für --verbose
runDeno() {
    local mode="$1" config="$2" verbose="$3" name
    local environment=("TMPDIR=${WORKDIR}")
    for name in "${SCREENSHOTS_ENV[@]}"; do
        [[ -n "${!name+x}" ]] && environment+=("${name}=${!name}")
    done
    local rights=(
        --no-prompt
        --allow-read
        --allow-env
        "--allow-sys=homedir,osRelease,cpus"
        "--allow-run=${CHROME},clitheme"
        "--allow-write=${WORKDIR},${OUTPUT_DIR}"
        "--allow-net=${NET_HOST}"
    )
    local args=("${mode}" --config "${config}" --workdir "${WORKDIR}")
    if [[ "${verbose}" == "verbose" ]]; then
        args+=(--verbose)
        printThemeHeading "Deno-Rechte"
        printf '  %s\n' "${rights[@]}"
    fi
    env -i "${environment[@]}" deno run --quiet --import-map="${CLITHEME_MAP}" "${rights[@]}" \
        "${SCREENSHOTS_TS}" "${args[@]}"
}

# Arbeitsordner nur bei Erfolg entfernen: Nach einem Fehler liegt dort das Fehlerbild.
cleanup() {
    local rc=$?
    if [[ -n "${WORKDIR}" && "${rc}" -eq 0 ]]; then command rm -rf -- "${WORKDIR}"; fi
    return "${rc}"
}
trap cleanup EXIT

if [[ $# -eq 0 ]]; then usage; exit 0; fi

MODE=""
CONFIG_FILE="${CONFIG_DISPLAY}"
VERBOSE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -r|--run) MODE="--run" ;;
        -d|--doctor) MODE="--doctor" ;;
        -c|--config)
            if [[ -z "${2:-}" ]]; then printThemeStatus "✗" "--config braucht eine Datei" ERR >&2; exit 1; fi
            CONFIG_FILE="$2"; shift ;;
        -e|--example) printConfigExample; exit 0 ;;
        -v|--verbose) VERBOSE="verbose" ;;
        -h|--help) usage; exit 0 ;;
        *) printThemeStatus "✗" "Unbekannte Option: $1" ERR >&2; usage; exit 1 ;;
    esac
    shift
done
if [[ -z "${MODE}" ]]; then usage; exit 0; fi

if [[ ! -f "${CONFIG_FILE}" ]]; then
    { printThemeStatus "✗" "Config fehlt: ${CONFIG_FILE}" ERR
      printThemeHint "Anlegen: ${APPNAME} --example > ${CONFIG_DISPLAY}"; } >&2
    exit 1
fi

requireDeno
readPlan "${CONFIG_FILE}"
WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/screenshots.XXXXXX")"
WORKDIR="$(cd "${WORKDIR}" && pwd -P)"
readonly WORKDIR
runDeno "${MODE}" "${CONFIG_FILE}" "${VERBOSE}"
