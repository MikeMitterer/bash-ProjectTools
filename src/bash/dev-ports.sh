#!/usr/bin/env bash
#------------------------------------------------------------------------------
# dev-ports.sh — Ports des Dev-Stacks samt zugehoeriger Prozesse freigeben
#
# `make dev-up` startet Backend und Frontend ueber overmind. Stuerzt overmind
# oder eine App ab, bleiben oft Prozesse uebrig, die den Port weiter belegen:
# ein uvicorn-Reloader, ein Vite-Node-Prozess. `make dev-down` erreicht sie
# dann nicht mehr, und der naechste Start scheitert mit "address in use".
#
# Dieses Script beendet zuerst uebrig gebliebene overmind- und tmux-Prozesse
# dieses Projekts und entfernt eine verwaiste .overmind.sock. Danach findet es
# die Prozesse, die auf den konfigurierten Ports lauschen, beendet sie samt
# Kindprozessen (erst SIGTERM, nach Ablauf der Wartezeit SIGKILL) und prueft,
# dass jeder Port wirklich frei ist.
#
# Beendet werden nur Prozesse des eigenen Benutzers, deren Arbeitsverzeichnis
# im aktuellen Projekt liegt. Fremde Lauscher — etwa Docker bei `make up`, eine
# App aus einem anderen Projekt oder aus einem Git-Worktree unterhalb des
# Projekts — bleiben unberuehrt und werden gemeldet.
#
# Mit --check prueft es vor dem Start nur, ob die Ports frei sind, und endet
# sonst mit Exit-Code 1 — mit und ohne overmind.
#
# Mit --list nennt es die Ports mit Namen, mit --port-of NAME genau einen Port,
# ohne Farben und ohne Text darum: So uebernimmt ein Makefile sie, statt
# Procfile.dev und Config selbst zu lesen.
#
# Mit --all zeigt es alle offenen Ports der Maschine samt Anwendung, auch
# ausserhalb des Projekts; freigeben laesst sich einer davon mit
# --kill --port N (ausserhalb des Projekts nur mit --any-dir).
#
# Die Ports liest es bei jedem Aufruf aus den Dateien, die der Dev-Stack
# ohnehin hat, im aktuellen Verzeichnis (Projekt-Root): je Prozesszeile im
# Procfile.dev `--port N`, sonst `PORT=N`, sonst server.port der
# Vite-Konfiguration im Ordner, in dem die Zeile Vite startet, oder der Datei,
# die der Aufruf mit `--config` nennt (auch im per `npm run` gestarteten
# Skript). Ohne Procfile.dev gilt das npm-Skript dev des Projekts. Der Name eines
# Ports ist der Prozessname (`backend: … --port 8000`). Eine vorhandene Config
# gilt weiter und zusammen mit dem Procfile (`BACKEND_PORT=8000` → backend);
# neu anlegen muss sie kein Projekt.
#
# Verwendung:
#   dev-ports.sh [--status] [--check] [--list] [--port-of NAME] [--all] [--kill [--dry-run]] [--port <n>]
#
# Optionen:
#   -s | --status          Zeigen, ob und von wem die Ports belegt sind
#   -C | --check           Vor dem Start: Exit 1, wenn ein Port belegt ist
#   -l | --list            Ports mit Namen ausgeben: "NAME PORT" je Zeile, ohne Namen "-"
#   -o | --port-of NAME    Nur den Port dieses Namens ausgeben (fuer Makefiles)
#   -A | --all             Alle offenen Ports der Maschine samt Anwendung zeigen
#   -k | --kill            overmind-Reste und lauschende Prozesse beenden
#   -n | --dry-run         Mit --kill: nur anzeigen, nichts beenden
#   -p | --port N          Nur diesen Port (mehrfach), statt der Ports des Projekts; overmind bleibt
#   -a | --any-dir         Auch Prozesse ausserhalb des Projekts beenden
#   -t | --timeout SEK     Wartezeit vor SIGKILL (Default: 5)
#   -c | --config DATEI    Alternative Config-Datei (Default: ./.dev-ports.conf.sh)
#   -h | --help            Diese Hilfe anzeigen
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
APPNAME_WITHOUT_EXTENSION="$(basename "$0")"
APPNAME_WITHOUT_EXTENSION="${APPNAME_WITHOUT_EXTENSION%%.*}"
readonly APPNAME_WITHOUT_EXTENSION

CONFIG_BASE="./.${APPNAME_WITHOUT_EXTENSION}.conf"
if [[ -f "${CONFIG_BASE}" ]]; then
    CONFIG_NAME="${CONFIG_BASE}"
else
    CONFIG_NAME="${CONFIG_BASE}.sh"
fi
CONFIG_DISPLAY="${CONFIG_NAME#./}"

# Physischer Pfad: lsof meldet Arbeitsverzeichnisse ebenfalls physisch.
PROJECT_DIR="$(pwd -P)"
readonly PROJECT_DIR

readonly PROCFILE="Procfile.dev"
readonly OVERMIND_SOCKET="${PROJECT_DIR}/.overmind.sock"
# overmind selbst und sein tmux-Server (`tmux -C -L overmind-<projekt>-…`)
readonly OVERMIND_PATTERN='^(overmind start|tmux .*-L overmind-)'
readonly POLL_INTERVAL=0.2
# Hoechstbreite der Spalte ORT in --all; ein laengerer Pfad behaelt sein Ende,
# dort steht der Ordner des Projekts.
readonly ALL_WHERE_WIDTH=32
# Breite der Spalte BEFEHL in --all, wenn die Ausgabe nicht am Terminal landet
readonly ALL_COMMAND_WIDTH=90

# Ergebnis von locateCwd
WHERE_KIND=""
WHERE_PATH=""

# Defaults — von Config und Optionen ueberschrieben
PORTS=()
# Benannte Ports, je Eintrag "name port" (Namen klein, - statt _)
NAMED_PORTS=()
CLI_PORTS=()
PORT_OF=""
CONFIG_EXPLICIT=false
ACTION=""
DRY_RUN=false
ANY_DIR=false
TIMEOUT=5

# Zeigt die Verwendungshinweise an.
usage() {
    echo
    echo "Usage: ${APPNAME} [ options ]"
    printThemeHeading "Anzeigen"
    usageLine "-s | --status          " "Zeigen, ob und von wem die Ports belegt sind"
    usageLine "-C | --check           " "Vor dem Start: Exit 1, wenn ein Port belegt ist"
    usageLine "-l | --list            " "Ports mit Namen ausgeben: NAME PORT je Zeile, ohne Namen -"
    usageLine "-o | --port-of NAME    " "Nur den Port dieses Namens ausgeben (fuer Makefiles)"
    usageLine "-A | --all             " "Alle offenen Ports dieser Maschine zeigen, mit Anwendung dahinter"
    printThemeHeading "Freigeben"
    usageLine "-k | --kill            " "overmind-Reste und lauschende Prozesse beenden"
    usageLine "-n | --dry-run         " "Mit --kill: nur anzeigen, nichts beenden"
    usageLine "-p | --port N          " "Nur diesen Port (mehrfach), statt der Ports des Projekts; overmind bleibt"
    usageLine "-a | --any-dir         " "Auch Prozesse ausserhalb des aktuellen Projekts beenden"
    usageLine "-t | --timeout SEK     " "Wartezeit vor SIGKILL (Default: $(themeAccent "${TIMEOUT}"))"
    printThemeHeading "Config / Help"
    usageLine "-c | --config DATEI    " "Andere Config statt ${CONFIG_DISPLAY} (nur fuer bestehende)"
    usageLine "-h | --help            " "Diese Hilfe anzeigen"
    printThemeHeading "Woher die Ports kommen"
    printThemeValue "Procfile.dev" "je Prozess --port N oder PORT=N in der Zeile"
    printThemeValue "Vite" "server.port in vite.config.ts, wo der Prozess Vite startet, oder in der Datei aus --config"
    printThemeValue "Ohne Procfile" "das npm-Skript dev des Projekts, Name vite"
    printThemeValue "Name" "der Prozessname im Procfile.dev, etwa backend"
    printThemeHeading "Hints"
    printThemeValue "Belegung zeigen" "${APPNAME} --status"
    printThemeValue "Vor dev-up" "${APPNAME} --check"
    printThemeValue "Ports mit Namen" "${APPNAME} --list"
    printThemeValue "Port fuer Makefile" "${APPNAME} --port-of backend"
    printThemeValue "Erst ansehen" "${APPNAME} --kill --dry-run"
    printThemeValue "Ports freigeben" "${APPNAME} --kill"
    printThemeValue "Einzelner Port" "${APPNAME} --kill --port 8000"
    printThemeValue "Alle offenen Ports" "${APPNAME} --all"
    printThemeValue "Fremde Anwendung" "${APPNAME} --kill --port 3000 --any-dir --dry-run"
    echo
}

# Statuszeile unter einem Port oder Prozess: um $1 Leerzeichen weiter
# eingerueckt als die Statuszeilen der Ports, damit die Gliederung bleibt.
#
# Params:
#   $1 - zusaetzliche Einrueckung (Leerzeichen)
#   $2 - Symbol
#   $3 - Text
#   $4 - Rolle (OK, WARN, ERR, HINT, …)
printNestedStatus() {
    printf '%*s' "$1" ''
    printThemeStatus "$2" "$3" "$4"
}

# Gibt die Ports aus den Dateien des Dev-Stacks aus (je Zeile einer,
# sortiert, ohne Doppelte).
projectPorts() {
    projectNamedPorts | awk '{ print $2 }' | sort -un
}

# Gibt die benannten Ports aus den Dateien des Dev-Stacks aus ("name port"):
# aus dem Procfile.dev, ohne Procfile.dev den server.port der
# Vite-Konfiguration unter dem Namen vite: die Datei aus --config des
# npm-Skripts dev, sonst die im Projekt-Root.
projectNamedPorts() {
    if [[ -f "${PROCFILE}" ]]; then
        procfileNamedPorts
        return 0
    fi
    local _PORT _CONFIG=""
    if viteDir "npm run dev" >/dev/null; then
        _CONFIG="$(viteConfigFile . "npm run dev")"
    fi
    _PORT="$(viteServerPort . "${_CONFIG}")"
    [[ -n "${_PORT}" ]] && printf 'vite %s\n' "${_PORT}"
    return 0
}

# Gibt die benannten Ports aus dem Procfile.dev aus: je Prozesszeile, die
# einen Port setzt, der Prozessname und der Port ("name port").
procfileNamedPorts() {
    [[ -f "${PROCFILE}" ]] || return 0
    local _LINE _PORT
    while IFS= read -r _LINE || [[ -n "${_LINE}" ]]; do
        [[ "${_LINE}" =~ ^([A-Za-z0-9_-]+):[[:space:]]*(.*)$ ]] || continue
        local _NAME="${BASH_REMATCH[1]}"
        _PORT="$(commandPort "${BASH_REMATCH[2]}")"
        [[ -n "${_PORT}" ]] && printf '%s %s\n' "${_NAME}" "${_PORT}"
    done <"${PROCFILE}"
    return 0
}

# Gibt den Port aus, den eine Prozesszeile setzt; leer, wenn sie keinen nennt.
# Reihenfolge wie beim Start: `--port N`, dann `PORT=N` in der Zeile, dann
# server.port der Vite-Konfiguration. Steht `--port` mit einer Variablen da,
# ist der Port hier nicht bekannt; die Vite-Konfiguration gilt dann nicht.
#
# Params:
#   $1 - Befehl der Prozesszeile (ohne "name:")
commandPort() {
    local -r _COMMAND="$1"
    local -r _FLAG='--port[ =]+([^[:space:]]+)'
    local -r _ENV="(^|[[:space:]])PORT=[\"']?([0-9]+)[\"']?([[:space:]]|$)"
    if [[ "${_COMMAND}" =~ ${_FLAG} ]]; then
        local -r _VALUE="${BASH_REMATCH[1]}"
        [[ "${_VALUE}" =~ ^[0-9]+$ ]] && printf '%s\n' "${_VALUE}"
        return 0
    fi
    if [[ "${_COMMAND}" =~ ${_ENV} ]]; then
        printf '%s\n' "${BASH_REMATCH[2]}"
        return 0
    fi
    local _DIR
    _DIR="$(viteDir "${_COMMAND}")" || return 0
    viteServerPort "${_DIR}" "$(viteConfigFile "${_DIR}" "${_COMMAND}")"
}

# Gibt den Befehl eines npm-Skripts aus DIR/package.json aus; leer, wenn es fehlt.
#
# Params:
#   $1 - Ordner mit package.json
#   $2 - Name des Skripts
npmScript() {
    [[ -f "$1/package.json" ]] || return 0
    sed -nE "s/^.*\"$2\"[[:space:]]*:[[:space:]]*\"([^\"]*)\".*$/\1/p" "$1/package.json" | head -1
}

# Gibt die Vite-Konfiguration aus, die ein Aufruf mit `--config DATEI` nennt,
# relativ zu DIR; leer ohne --config. Nennt die Zeile selbst kein --config und
# startet sie per `npm run NAME` ein Skript, gilt dessen --config.
#
# Params:
#   $1 - Ordner, in dem Vite startet (viteDir)
#   $2 - Befehl der Prozesszeile
viteConfigFile() {
    local -r _DIR="$1"
    local -r _CONFIG='(^|[[:space:]])--config[ =]+([^[:space:];&|]+)'
    local -r _RUN='(^|[[:space:]])npm([[:space:]].*)?[[:space:]]run(-script)?[[:space:]]+([A-Za-z0-9:_.-]+)'
    local _TEXT="$2"
    if [[ ! "${_TEXT}" =~ ${_CONFIG} && "${_TEXT}" =~ ${_RUN} ]]; then
        _TEXT="$(npmScript "${_DIR}" "${BASH_REMATCH[4]}")"
    fi
    [[ "${_TEXT}" =~ ${_CONFIG} ]] || return 0
    local _FILE="${BASH_REMATCH[2]//[\"\']/}"
    [[ "${_FILE}" == /* ]] || _FILE="${_DIR}/${_FILE}"
    printf '%s\n' "${_FILE}"
}

# Gibt den Ordner aus, in dem eine Prozesszeile Vite startet; Exit 1, wenn
# sie kein Vite startet. Ordner: `--prefix DIR` (npm), sonst `cd DIR`, sonst
# der Projekt-Root. Vite laeuft, wenn die Zeile `vite` nennt oder das per
# `npm run NAME` gestartete Script in DIR/package.json mit `vite` beginnt.
#
# Params:
#   $1 - Befehl der Prozesszeile
viteDir() {
    local -r _COMMAND="$1"
    local -r _PREFIX='--prefix[ =]+([^[:space:];&|]+)'
    local -r _CD='(^|[[:space:];&|])cd[[:space:]]+([^[:space:];&|]+)'
    local -r _WORD='(^|[^A-Za-z0-9_-])vite([^A-Za-z0-9_-]|$)'
    local -r _RUN='(^|[[:space:]])npm([[:space:]].*)?[[:space:]]run(-script)?[[:space:]]+([A-Za-z0-9:_.-]+)'
    local _DIR="."
    if [[ "${_COMMAND}" =~ ${_PREFIX} ]]; then
        _DIR="${BASH_REMATCH[1]}"
    elif [[ "${_COMMAND}" =~ ${_CD} ]]; then
        _DIR="${BASH_REMATCH[2]}"
    fi
    _DIR="${_DIR//[\"\']/}"
    if [[ ! "${_COMMAND}" =~ ${_WORD} ]]; then
        [[ "${_COMMAND}" =~ ${_RUN} ]] || return 1
        local -r _SCRIPT="${BASH_REMATCH[4]}"
        grep -qE "\"${_SCRIPT}\"[[:space:]]*:[[:space:]]*\"vite([[:space:]]|\")" \
            "${_DIR}/package.json" 2>/dev/null || return 1
    fi
    printf '%s\n' "${_DIR}"
}

# Gibt server.port aus der Vite-Konfiguration eines Ordners aus
# (vite.config.ts, .mts, .js oder .mjs); leer, wenn dort keine Zahl steht.
# Gelesen wird nur der Text, ausgefuehrt nichts: Zaehlt nur `port: N` direkt
# im aeussersten Block `server: { … }`, nicht in Kommentaren, Zeichenketten
# (Proxy-Ziele), tieferen Bloecken (hmr), anderen Bloecken (preview) oder
# einem tiefer liegenden `server` (Vitest: test.server).
#
# Params:
#   $1 - Ordner
#   $2 - Datei aus --config (viteConfigFile); leer: vite.config.* im Ordner
viteServerPort() {
    local _FILE _FILES=("$1"/vite.config.{ts,mts,js,mjs})
    [[ -n "${2:-}" ]] && _FILES=("$2")
    for _FILE in "${_FILES[@]}"; do
        [[ -f "${_FILE}" ]] || continue
        awk '
            BEGIN { depth = 0; inComment = 0; best = 0; port = "" }
            {
                line = $0; n = length(line); i = 1
                while (i <= n) {
                    c = substr(line, i, 1); two = substr(line, i, 2)
                    if (inComment) { if (two == "*/") { inComment = 0; i += 2 } else i++; continue }
                    if (two == "/*") { inComment = 1; i += 2; continue }
                    if (two == "//") break
                    if (c == "\"" || c == "\047" || c == "`") {
                        j = i + 1
                        while (j <= n && substr(line, j, 1) != c) j += (substr(line, j, 1) == "\\") ? 2 : 1
                        word = substr(line, i + 1, j - i - 1); key = ""; i = j + 1; continue
                    }
                    if (c ~ /[A-Za-z_$]/) {
                        j = i
                        while (j <= n && substr(line, j, 1) ~ /[A-Za-z0-9_$]/) j++
                        word = substr(line, i, j - i); key = ""; i = j; continue
                    }
                    if (c ~ /[0-9]/) {
                        j = i
                        while (j <= n && substr(line, j, 1) ~ /[0-9]/) j++
                        # Der aeusserste server-Block gilt, nicht test.server (Vitest)
                        if (key == "port" && inServer[depth] && (best == 0 || depth < best)) {
                            best = depth; port = substr(line, i, j - i)
                        }
                        word = ""; key = ""; i = j; continue
                    }
                    if (c == ":") { key = word; word = "" }
                    else if (c == "{") { depth++; inServer[depth] = (key == "server"); key = ""; word = "" }
                    else if (c == "}") { inServer[depth] = 0; depth--; key = ""; word = "" }
                    else if (c !~ /[ \t\r]/) { key = ""; word = "" }
                    i++
                }
            }
            END { if (port != "") print port }
        ' "${_FILE}"
        return 0
    done
}

# Gibt die Namen der Variablen <NAME>_PORT aus, die die Config selbst setzt
# (ohne _PORT). Nur aus dem Text der Config: Gleichnamige Variablen aus der
# Umgebung (DB_PORT) gehoeren nicht zum Dev-Stack.
configPortNames() {
    [[ -f "${CONFIG_NAME}" ]] || return 0
    sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Z][A-Z0-9_]*)_PORT=.*/\2/p' "${CONFIG_NAME}" | sort -u
}

# Gibt den Namen eines Ports in fester Schreibweise aus: klein, - statt _.
#
# Params:
#   $1 - Name aus Procfile.dev, Config oder --port-of
portName() {
    local _NAME="${1,,}"
    printf '%s\n' "${_NAME//_/-}"
}

# Laedt die Config, falls vorhanden, und fuehrt ihre Ports mit denen aus
# Procfile.dev und Vite-Konfiguration zusammen (sortiert, ohne Doppelte). Benannte Ports landen
# zusaetzlich in NAMED_PORTS.
#
# Returns:
#   0 bei Erfolg, 2 wenn eine per --config genannte Datei fehlt,
#   3 wenn keine Quelle einen Port nennt, 4 bei einem ungueltigen Port,
#   5 wenn ein Name zwei verschiedene Ports hat
loadPorts() {
    if [[ -f "${CONFIG_NAME}" ]]; then
        # shellcheck source=/dev/null
        . "${CONFIG_NAME}"
    elif [[ "${CONFIG_EXPLICIT}" == true ]]; then
        return 2
    fi
    local _NAME _PORT _VARIABLE
    local _NAMED=()
    while read -r _NAME _PORT; do
        _NAMED+=("$(portName "${_NAME}") ${_PORT}")
    done < <(projectNamedPorts)
    while read -r _NAME; do
        _VARIABLE="${_NAME}_PORT"
        _PORT="${!_VARIABLE-}"
        if ! isValidPort "${_PORT}"; then
            PORTS=("${_VARIABLE}=${_PORT}")
            return 4
        fi
        _NAMED+=("$(portName "${_NAME}") ${_PORT}")
    done < <(configPortNames)
    mapfile -t NAMED_PORTS < <(printf '%s\n' "${_NAMED[@]+"${_NAMED[@]}"}" | grep -v '^$' | sort -u || true)
    # Ein Name, zwei Ports: --port-of haette keine eindeutige Antwort.
    local _CONFLICT
    _CONFLICT="$(printf '%s\n' "${NAMED_PORTS[@]+"${NAMED_PORTS[@]}"}" | awk 'NF && SEEN[$1]++ { print $1; exit }')"
    if [[ -n "${_CONFLICT}" ]]; then
        PORTS=("${_CONFLICT}")
        return 5
    fi
    local _MERGED=()
    mapfile -t _MERGED < <(
        {
            projectPorts
            printf '%s\n' "${PORTS[@]+"${PORTS[@]}"}" "${NAMED_PORTS[@]+"${NAMED_PORTS[@]##* }"}"
        } | grep -v '^$' | sort -un || true
    )
    PORTS=("${_MERGED[@]+"${_MERGED[@]}"}")
    [[ ${#PORTS[@]} -gt 0 ]] || return 3
    local _PORT
    for _PORT in "${PORTS[@]}"; do
        isValidPort "${_PORT}" || return 4
    done
    return 0
}

# Prueft, ob der Wert ein gueltiger TCP-Port ist.
#
# Params:
#   $1 - Kandidat
isValidPort() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 ))
}

# Gibt die PIDs aller Prozesse aus, die auf dem Port lauschen (eine je Zeile).
#
# Params:
#   $1 - Port
listenerPids() {
    lsof -nP -t -iTCP:"$1" -sTCP:LISTEN 2>/dev/null | sort -un || true
}

# Gibt das Arbeitsverzeichnis eines Prozesses aus (leer, wenn unbekannt).
#
# Params:
#   $1 - PID
processCwd() {
    lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n1 || true
}

# Gibt die Kommandozeile eines Prozesses aus (leer, wenn er nicht mehr laeuft).
# Das Programm steht ohne Pfad da: Aus einem langen Python-Framework-Pfad
# wuerde sonst nur der Pfad sichtbar, nicht `uvicorn app.main:app`.
#
# Params:
#   $1 - PID
processCommand() {
    local _COMMAND
    _COMMAND="$(ps -o command= -p "$1" 2>/dev/null || true)"
    local -r _PROGRAM="${_COMMAND%% *}"
    echo "${_PROGRAM##*/}${_COMMAND#"${_PROGRAM}"}"
}

# Gibt die UID eines Prozesses aus; leer, wenn er beendet ist oder gerade endet.
# ps sieht auch Prozesse anderer Benutzer (kill -0 kann sie nicht von beendeten
# unterscheiden).
#
# Params:
#   $1 - PID
processUid() {
    ps -o uid= -p "$1" 2>/dev/null | tr -d ' ' || true
}

# Gibt den Wurzelordner eines anderen Checkouts aus, wenn das Verzeichnis in
# einem liegt: ein Git-Worktree oder eigenes Repo unterhalb des Projekts
# (`.git` als Datei oder Ordner). Sonst gibt es nichts aus und liefert 1.
#
# Params:
#   $1 - Verzeichnis
otherCheckout() {
    local _DIR="$1"
    while [[ "${_DIR}" == "${PROJECT_DIR}/"* ]]; do
        if [[ -e "${_DIR}/.git" ]]; then
            printf '%s\n' "${_DIR}"
            return 0
        fi
        _DIR="${_DIR%/*}"
    done
    return 1
}

# Prueft, ob ein Verzeichnis im Projekt liegt, aber nicht in einem anderen
# Checkout darunter (Worktree): Dessen Dev-Stack gehoert nicht zu diesem.
#
# Params:
#   $1 - Verzeichnis
isInsideProject() {
    [[ -n "$1" && ( "$1" == "${PROJECT_DIR}" || "$1" == "${PROJECT_DIR}/"* ) ]] || return 1
    ! otherCheckout "$1" >/dev/null
}

# Gibt alle Nachkommen eines Prozesses aus (Kinder zuerst, je Zeile eine PID).
#
# Params:
#   $1 - PID
descendantPids() {
    local _CHILD
    for _CHILD in $(pgrep -P "$1" 2>/dev/null || true); do
        descendantPids "${_CHILD}"
        echo "${_CHILD}"
    done
}

# Prueft, ob noch einer der Prozesse laeuft.
#
# Params:
#   $@ - PIDs
anyAlive() {
    local _PID
    for _PID in "$@"; do
        kill -0 "${_PID}" 2>/dev/null && return 0
    done
    return 1
}

# Sendet ein Signal an alle noch laufenden Prozesse.
#
# Params:
#   $1    - Signal (TERM, KILL)
#   $2... - PIDs
signalAll() {
    local -r _SIGNAL="$1"
    shift
    local _PID
    for _PID in "$@"; do
        kill -s "${_SIGNAL}" "${_PID}" 2>/dev/null || true
    done
}

# Beendet die Prozesse: SIGTERM, Wartezeit, dann SIGKILL fuer den Rest.
#
# Params:
#   $@ - PIDs
#
# Returns:
#   0 wenn alle beendet sind, 1 sonst
terminate() {
    signalAll TERM "$@"
    local _WAITED=0
    local -r _LIMIT="$(( TIMEOUT * 5 ))"
    while anyAlive "$@" && (( _WAITED < _LIMIT )); do
        sleep "${POLL_INTERVAL}"
        _WAITED=$(( _WAITED + 1 ))
    done
    if anyAlive "$@"; then
        printNestedStatus 4 "⚠" "nach ${TIMEOUT}s noch aktiv — SIGKILL" WARN
        signalAll KILL "$@"
        sleep "${POLL_INTERVAL}"
    fi
    ! anyAlive "$@"
}

# Beschreibt einen lauschenden Prozess in einer Zeile.
#
# Params:
#   $1 - PID
#   $2 - Arbeitsverzeichnis
describeProcess() {
    local -r _PID="$1"
    local -r _CWD="$2"
    locateCwd "${_CWD}"
    local _USER
    _USER="$(processUser "${_PID}")"
    # Einrueckung wie die Statuszeilen darunter (printNestedStatus 4 bzw. 6)
    printf '%s    PID ' "${THEME_INDENT_GROUP}"
    themeStyle "${_PID}" "${THEME_COLOR_VALUE}"
    printf '  %s  %s\n' "${_USER:-?}" "$(processCommand "${_PID}" | cut -c1-90)"
    printf '%s      ' "${THEME_INDENT_GROUP}"
    case "${WHERE_KIND}" in
        root)   printf 'im Projekt (Root)\n' ;;
        inside) printf 'im Projekt: %s\n' "${WHERE_PATH}" ;;
        checkout)
            themeStyle "anderer Checkout" "${THEME_COLOR_WARNING}"
            printf ': %s\n' "${WHERE_PATH}"
            ;;
        *)
            themeStyle "ausserhalb des Projekts" "${THEME_COLOR_WARNING}"
            printf ': %s\n' "${WHERE_PATH:-unbekannt}"
            ;;
    esac
}

# Gibt den Benutzer eines Prozesses aus (leer, wenn er nicht mehr laeuft).
#
# Params:
#   $1 - PID
processUser() {
    ps -o user= -p "$1" 2>/dev/null | tr -d ' ' || true
}

# Ordnet das Arbeitsverzeichnis eines Prozesses ein. Setzt WHERE_KIND (root,
# inside, checkout, outside) und WHERE_PATH: bei inside den Pfad im Projekt,
# bei checkout den Wurzelordner des Checkouts relativ zum Projekt, sonst das
# Verzeichnis selbst (leer, wenn unbekannt).
#
# Params:
#   $1 - Arbeitsverzeichnis
locateCwd() {
    local -r _CWD="$1"
    local _CHECKOUT
    if [[ "${_CWD}" == "${PROJECT_DIR}" ]]; then
        WHERE_KIND="root"
        WHERE_PATH=""
    elif isInsideProject "${_CWD}"; then
        WHERE_KIND="inside"
        WHERE_PATH="${_CWD#"${PROJECT_DIR}"/}"
    elif _CHECKOUT="$(otherCheckout "${_CWD}")"; then
        WHERE_KIND="checkout"
        WHERE_PATH="${_CHECKOUT#"${PROJECT_DIR}"/}"
    else
        WHERE_KIND="outside"
        WHERE_PATH="${_CWD}"
    fi
}

# Zeigt je Port, ob er frei ist oder welche Prozesse ihn belegen.
#
# Params:
#   $@ - Ports
showPortOwners() {
    local _PORT _PID
    for _PORT in "$@"; do
        local _PIDS=()
        mapfile -t _PIDS < <(listenerPids "${_PORT}")
        if [[ ${#_PIDS[@]} -eq 0 ]]; then
            printThemeStatus "✓" "${_PORT} frei" OK
            continue
        fi
        printThemeStatus "●" "${_PORT} belegt" WARN
        for _PID in "${_PIDS[@]}"; do
            describeProcess "${_PID}" "$(processCwd "${_PID}")"
        done
    done
}

# Zeigt, ob und von wem die Ports belegt sind.
showPorts() {
    themeStyle "▶ Ports in ${PROJECT_DIR}" "${THEME_COLOR_GROUP}"
    echo
    showOvermind
    showPortOwners "${PORTS[@]}"
}

# Gibt alle TCP-Ports aus, auf denen auf dieser Maschine jemand lauscht (je
# Zeile einer, sortiert). lsof sieht ohne root nur, was der Benutzer sehen darf.
allListeningPorts() {
    lsof -nP -iTCP -sTCP:LISTEN -Fn 2>/dev/null | sed -nE 's/^n.*:([0-9]+)$/\1/p' | sort -un || true
}

# Kuerzt Text auf hoechstens die Breite; "…" zeigt den Schnitt an.
#
# Params:
#   $1 - Text
#   $2 - Hoechstbreite in Zeichen (mindestens 2)
#   $3 - head: Anfang behalten, tail: Ende behalten
clipText() {
    local -r _TEXT="$1" _MAX="$2" _KEEP="$3"
    if (( ${#_TEXT} <= _MAX )); then
        printf '%s' "${_TEXT}"
    elif [[ "${_KEEP}" == tail ]]; then
        printf '…%s' "${_TEXT:${#_TEXT}-_MAX+1}"
    else
        printf '%s…' "${_TEXT:0:_MAX-1}"
    fi
}

# Gibt eine Tabellenzelle aus: Text in Farbe, mit Leerzeichen auf die Breite
# gebracht. Gemessen wird in Zeichen, nicht in Bytes (wie printf %-Ns), damit
# Umlaute und "…" die Spalten nicht verschieben.
#
# Params:
#   $1 - Text
#   $2 - Spaltenbreite in Zeichen
#   $3 - Farbe (leer: keine)
#   $4 - left oder right (Ausrichtung)
printCell() {
    local -r _TEXT="$1" _WIDTH="$2" _COLOR="$3" _ALIGN="$4"
    local _PAD=$(( _WIDTH - ${#_TEXT} ))
    (( _PAD > 0 )) || _PAD=0
    [[ "${_ALIGN}" == right ]] && printf '%*s' "${_PAD}" ''
    themeStyle "${_TEXT}" "${_COLOR}"
    [[ "${_ALIGN}" == right ]] || printf '%*s' "${_PAD}" ''
}

# Zeigt alle offenen Ports der Maschine als Tabelle: je Port und Prozess eine
# Zeile mit PORT, PID, BENUTZER, ORT und BEFEHL. Prozesse aus dem Projekt
# stehen als "im Projekt" da, andere mit ihrem Ordner (~ fuer das Home). Am
# Terminal wird der Befehl auf die Fensterbreite gekuerzt, damit keine Zeile
# umbricht. Beendet nichts.
showAllPorts() {
    themeStyle "▶ Offene Ports dieser Maschine (aktuelles Projekt: ${PROJECT_DIR})" "${THEME_COLOR_GROUP}"
    echo
    local _ALL=()
    mapfile -t _ALL < <(allListeningPorts)
    if [[ ${#_ALL[@]} -eq 0 ]]; then
        printThemeStatus "✓" "kein offener Port" OK
        return 0
    fi

    # Erst alle Zeilen sammeln, dann die Spaltenbreiten messen. Ein Prozess
    # lauscht oft auf mehreren Ports; ps und lsof laufen je PID nur einmal.
    local -A _USER_OF=() _WHERE_OF=() _COLOR_OF=() _COMMAND_OF=()
    local _ROW_PORT=() _ROW_PID=()
    local _PORT _PID _WHERE
    local _W_PORT=4 _W_PID=3 _W_USER=8 _W_WHERE=3
    for _PORT in "${_ALL[@]}"; do
        local _PIDS=()
        mapfile -t _PIDS < <(listenerPids "${_PORT}")
        for _PID in "${_PIDS[@]}"; do
            if [[ -z "${_USER_OF[${_PID}]+x}" ]]; then
                _USER_OF[${_PID}]="$(processUser "${_PID}")"
                _USER_OF[${_PID}]="${_USER_OF[${_PID}]:-?}"
                _COMMAND_OF[${_PID}]="$(processCommand "${_PID}")"
                locateCwd "$(processCwd "${_PID}")"
                _COLOR_OF[${_PID}]="${THEME_COLOR_WARNING}"
                case "${WHERE_KIND}" in
                    root)     _WHERE="im Projekt"; _COLOR_OF[${_PID}]="" ;;
                    inside)   _WHERE="im Projekt: ${WHERE_PATH}"; _COLOR_OF[${_PID}]="" ;;
                    checkout) _WHERE="Checkout: ${WHERE_PATH}" ;;
                    *)
                        _WHERE="${WHERE_PATH:-unbekannt}"
                        # ~ nur fuer das Home selbst und Ordner darin, nicht fuer
                        # einen Nachbarn mit gleichem Anfang (/Users/mike-alt)
                        if [[ -n "${HOME:-}" && ( "${_WHERE}" == "${HOME}" || "${_WHERE}" == "${HOME}/"* ) ]]; then
                            _WHERE="~${_WHERE#"${HOME}"}"
                        fi
                        ;;
                esac
                _WHERE_OF[${_PID}]="${_WHERE}"
            fi
            _ROW_PORT+=("${_PORT}")
            _ROW_PID+=("${_PID}")
            (( ${#_PORT} > _W_PORT )) && _W_PORT=${#_PORT}
            (( ${#_PID} > _W_PID )) && _W_PID=${#_PID}
            (( ${#_USER_OF[${_PID}]} > _W_USER )) && _W_USER=${#_USER_OF[${_PID}]}
            (( ${#_WHERE_OF[${_PID}]} > _W_WHERE )) && _W_WHERE=${#_WHERE_OF[${_PID}]}
        done
    done
    (( _W_WHERE <= ALL_WHERE_WIDTH )) || _W_WHERE="${ALL_WHERE_WIDTH}"

    # Am Terminal teilen sich ORT und BEFEHL, was nach den festen Spalten
    # bleibt: ORT hoechstens 2/5 davon, BEFEHL den Rest (je mindestens 10).
    local -r _GAP="  "
    local _W_COMMAND="${ALL_COMMAND_WIDTH}"
    local _COLS="" _REST _CAP
    # Gemessen wird das Terminal der Ausgabe selbst: In $(…) ist stdout eine
    # Pipe, deshalb bekommt stty es als fd 3; tput faellt dort auf 80 zurueck.
    if [[ -t 1 ]]; then
        { _COLS="$(stty size <&3 2>/dev/null || true)"; } 3>&1
        _COLS="${_COLS#* }"
    fi
    if [[ "${_COLS}" =~ ^[0-9]+$ ]] && (( _COLS > 0 )); then
        _REST=$(( _COLS - ${#THEME_INDENT_GROUP} - _W_PORT - _W_PID - _W_USER - 4 * ${#_GAP} ))
        _CAP=$(( _REST * 2 / 5 ))
        (( _CAP >= 10 )) || _CAP=10
        (( _W_WHERE <= _CAP )) || _W_WHERE="${_CAP}"
        _W_COMMAND=$(( _REST - _W_WHERE ))
        (( _W_COMMAND >= 10 )) || _W_COMMAND=10
    fi

    printf '%s' "${THEME_INDENT_GROUP}"
    printCell "PORT" "${_W_PORT}" "${THEME_COLOR_HINT}" right; printf '%s' "${_GAP}"
    printCell "PID" "${_W_PID}" "${THEME_COLOR_HINT}" right; printf '%s' "${_GAP}"
    printCell "BENUTZER" "${_W_USER}" "${THEME_COLOR_HINT}" left; printf '%s' "${_GAP}"
    printCell "ORT" "${_W_WHERE}" "${THEME_COLOR_HINT}" left; printf '%s' "${_GAP}"
    themeStyle "BEFEHL" "${THEME_COLOR_HINT}"
    echo
    local _I
    for _I in "${!_ROW_PORT[@]}"; do
        _PID="${_ROW_PID[${_I}]}"
        printf '%s' "${THEME_INDENT_GROUP}"
        printCell "${_ROW_PORT[${_I}]}" "${_W_PORT}" "${THEME_COLOR_TARGET}" right; printf '%s' "${_GAP}"
        printCell "${_PID}" "${_W_PID}" "${THEME_COLOR_VALUE}" right; printf '%s' "${_GAP}"
        printCell "${_USER_OF[${_PID}]}" "${_W_USER}" "" left; printf '%s' "${_GAP}"
        printCell "$(clipText "${_WHERE_OF[${_PID}]}" "${_W_WHERE}" tail)" "${_W_WHERE}" "${_COLOR_OF[${_PID}]}" left; printf '%s' "${_GAP}"
        printCell "$(clipText "${_COMMAND_OF[${_PID}]}" "${_W_COMMAND}" head)" 0 "" left
        echo
    done
    echo
    printThemeStatus "ℹ" "Einen Port samt Anwendung freigeben (ausserhalb des Projekts mit --any-dir, erst ansehen mit --dry-run):" HINT
    printThemeHint "${APPNAME} --kill --port ${_ALL[0]} --any-dir --dry-run"
}

# Prueft vor dem Start, ob alle Ports frei sind; beendet nichts. Braucht
# weder overmind noch Procfile.dev: Es schaut nur auf die Ports.
#
# Returns:
#   0 wenn alle Ports frei sind, 1 sonst
checkPorts() {
    local _BUSY=0 _OWN=0 _FOREIGN=0
    local _PORT _PID _CWD
    themeStyle "▶ Ports pruefen in ${PROJECT_DIR}" "${THEME_COLOR_GROUP}"
    echo
    for _PORT in "${PORTS[@]}"; do
        local _PIDS=()
        mapfile -t _PIDS < <(listenerPids "${_PORT}")
        if [[ ${#_PIDS[@]} -eq 0 ]]; then
            printThemeStatus "✓" "${_PORT} frei" OK
            continue
        fi
        _BUSY=1
        printThemeStatus "✗" "${_PORT} belegt" ERR
        for _PID in "${_PIDS[@]}"; do
            _CWD="$(processCwd "${_PID}")"
            describeProcess "${_PID}" "${_CWD}"
            if isInsideProject "${_CWD}"; then _OWN=1; else _FOREIGN=1; fi
        done
    done
    [[ "${_BUSY}" -eq 0 ]] && return 0
    # Naechster Schritt in eigener Zeile, wie bei den anderen Fehlern
    {
        echo
        if [[ "${_OWN}" -eq 1 ]]; then
            printThemeStatus "✗" "Reste dieses Projekts belegen den Port. Beenden mit:" ERR
            printThemeHint "${APPNAME} --kill"
        fi
        if [[ "${_FOREIGN}" -eq 1 ]]; then
            printThemeStatus "✗" "Den Prozess dort beenden, wo er laeuft (Verzeichnis oben), oder den Port aendern." ERR
        fi
        echo
    } >&2
    return 1
}

# Gibt die PIDs von overmind und seinem tmux-Server aus, die zu diesem Projekt
# gehoeren: eigener Benutzer, Arbeitsverzeichnis im Projekt. Nach einem
# Absturz haelt der verwaiste tmux-Server die Socket-Datei von overmind nicht
# mehr offen — das Arbeitsverzeichnis ist das verlaessliche Merkmal.
overmindPids() {
    local _PID
    for _PID in $(pgrep -u "$(id -u)" -f "${OVERMIND_PATTERN}" 2>/dev/null || true); do
        isInsideProject "$(processCwd "${_PID}")" && echo "${_PID}"
    done
    return 0
}

# Prueft, ob die Socket-Datei von overmind liegt, aber niemand sie nutzt.
isStaleOvermindSocket() {
    # Verwaist heisst: Die Datei existiert, aber niemand nimmt eine Verbindung an.
    # lsof taugt dafuer nicht: overmind bindet relativ (./.overmind.sock), und
    # lsof findet den Besitzer ueber den absoluten Pfad dann nicht. Verbunden
    # wird deshalb relativ aus dem Projektverzeichnis; das umgeht auch die
    # Laengengrenze fuer Socket-Pfade. Nur eine abgewiesene Verbindung gilt als
    # verwaist; ohne python3 oder bei anderen Fehlern bleibt die Datei liegen,
    # damit kein laufender Stack seinen Socket verliert.
    [[ -S "${OVERMIND_SOCKET}" ]] || return 1
    command -v python3 >/dev/null 2>&1 || return 1
    local _RC=0
    (
        cd "${OVERMIND_SOCKET%/*}" || exit 2
        exec python3 - "${OVERMIND_SOCKET##*/}" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(1)
try:
    s.connect(sys.argv[1])
except (ConnectionRefusedError, FileNotFoundError):
    sys.exit(1)
except OSError:
    sys.exit(2)
finally:
    s.close()
PY
    ) 2>/dev/null || _RC=$?
    [[ ${_RC} -eq 1 ]]
}

# Prueft, ob das Projekt overmind nutzt (Procfile.dev oder dessen Socket).
# Ohne overmind entfaellt die Zeile "overmind laeuft nicht"; gesucht und
# beendet werden Reste trotzdem.
usesOvermind() {
    [[ -f "${PROCFILE}" || -e "${OVERMIND_SOCKET}" ]]
}

# Zeigt overmind-Reste dieses Projekts.
showOvermind() {
    local _PIDS=()
    mapfile -t _PIDS < <(overmindPids)
    if [[ ${#_PIDS[@]} -eq 0 ]]; then
        usesOvermind && printThemeStatus "✓" "overmind laeuft nicht" OK
    else
        printThemeStatus "●" "overmind laeuft" WARN
        local _PID
        for _PID in "${_PIDS[@]}"; do
            describeProcess "${_PID}" "$(processCwd "${_PID}")"
        done
    fi
    if isStaleOvermindSocket; then
        printThemeStatus "⚠" "verwaiste ${OVERMIND_SOCKET##*/} — blockiert den naechsten Start" WARN
    fi
}

# Beendet overmind und seinen tmux-Server samt Kindprozessen und entfernt eine
# verwaiste Socket-Datei, die sonst den naechsten Start blockiert.
#
# Returns:
#   0 wenn nichts mehr laeuft, 1 sonst
releaseOvermind() {
    local _PIDS=()
    mapfile -t _PIDS < <(overmindPids)
    local _TARGETS=()
    local _PID
    if [[ ${#_PIDS[@]} -eq 0 ]]; then
        usesOvermind && printThemeStatus "✓" "overmind laeuft nicht" OK
    else
        printThemeStatus "●" "overmind laeuft" WARN
        for _PID in "${_PIDS[@]}"; do
            describeProcess "${_PID}" "$(processCwd "${_PID}")"
            local _DESCENDANTS=()
            mapfile -t _DESCENDANTS < <(descendantPids "${_PID}")
            _TARGETS+=(${_DESCENDANTS[@]+"${_DESCENDANTS[@]}"} "${_PID}")
        done
        mapfile -t _TARGETS < <(printf '%s\n' "${_TARGETS[@]}" | awk '!SEEN[$0]++')
    fi

    if [[ "${DRY_RUN}" == true ]]; then
        [[ ${#_TARGETS[@]} -gt 0 ]] && printNestedStatus 4 "ℹ" "Dry-Run — wuerde beenden: ${_TARGETS[*]}" HINT
        isStaleOvermindSocket && printNestedStatus 4 "ℹ" "Dry-Run — wuerde ${OVERMIND_SOCKET##*/} entfernen" HINT
        return 0
    fi

    if [[ ${#_TARGETS[@]} -gt 0 ]]; then
        terminate "${_TARGETS[@]}" || true
    fi
    if isStaleOvermindSocket; then
        rm -f "${OVERMIND_SOCKET}"
        printNestedStatus 4 "✓" "verwaiste ${OVERMIND_SOCKET##*/} entfernt" OK
    fi
    if [[ ${#_TARGETS[@]} -gt 0 ]] && anyAlive "${_TARGETS[@]}"; then
        printNestedStatus 4 "✗" "overmind laeuft weiterhin" ERR
        return 1
    fi
    [[ ${#_TARGETS[@]} -gt 0 ]] && printNestedStatus 4 "✓" "overmind beendet" OK
    return 0
}

# Gibt einen Port frei.
#
# Params:
#   $1 - Port
#
# Returns:
#   0 wenn der Port danach frei ist (bei --dry-run: wenn nichts uebersprungen
#   wurde), 1 sonst
releasePort() {
    local -r _PORT="$1"
    local _PIDS=()
    mapfile -t _PIDS < <(listenerPids "${_PORT}")
    if [[ ${#_PIDS[@]} -eq 0 ]]; then
        printThemeStatus "✓" "${_PORT} ist frei" OK
        return 0
    fi

    printThemeStatus "●" "${_PORT} belegt" WARN
    local _TARGETS=()
    local _SKIPPED=0
    local _PID _CWD _UID
    for _PID in "${_PIDS[@]}"; do
        _CWD="$(processCwd "${_PID}")"
        describeProcess "${_PID}" "${_CWD}"
        # Ein gleichzeitiger Aufruf kann den Prozess seit listenerPids beendet
        # haben; ps meldet dann keine UID. Das ist kein fremder Benutzer. Die UID
        # wird genau einmal gelesen, sonst bliebe zwischen zwei ps-Aufrufen ein Fenster.
        _UID="$(processUid "${_PID}")"
        if [[ -z "${_UID}" ]]; then
            printNestedStatus 6 "✓" "inzwischen beendet" OK
        elif [[ "${_UID}" != "$(id -u)" ]]; then
            printNestedStatus 6 "✗" "gehoert einem anderen Benutzer — nicht beendet" ERR
            _SKIPPED=1
        elif ! isInsideProject "${_CWD}" && [[ "${ANY_DIR}" != true ]]; then
            printNestedStatus 6 "✗" "nicht beendet — $(themeAccent --any-dir "${THEME_COLOR_DANGER}") erlaubt es" ERR
            _SKIPPED=1
        else
            local _DESCENDANTS=()
            mapfile -t _DESCENDANTS < <(descendantPids "${_PID}")
            _TARGETS+=(${_DESCENDANTS[@]+"${_DESCENDANTS[@]}"} "${_PID}")
            if [[ ${#_DESCENDANTS[@]} -gt 0 ]]; then
                printNestedStatus 6 "ℹ" "mit ${#_DESCENDANTS[@]} Kindprozess(en): ${_DESCENDANTS[*]}" HINT
            fi
        fi
    done

    if [[ ${#_TARGETS[@]} -eq 0 ]]; then
        # Nichts zu beenden: frei, wenn nichts uebersprungen wurde und keiner mehr lauscht.
        if [[ "${_SKIPPED}" -eq 0 && -z "$(listenerPids "${_PORT}")" ]]; then
            printNestedStatus 4 "✓" "${_PORT} frei" OK
            return 0
        fi
        return 1
    fi
    # Ein uvicorn-Reloader und sein Worker lauschen beide; der Worker steht
    # dann als Lauscher und als Kind in der Liste.
    mapfile -t _TARGETS < <(printf '%s\n' "${_TARGETS[@]}" | awk '!SEEN[$0]++')
    if [[ "${DRY_RUN}" == true ]]; then
        printNestedStatus 4 "ℹ" "Dry-Run — wuerde beenden: ${_TARGETS[*]}" HINT
        return "${_SKIPPED}"
    fi

    terminate "${_TARGETS[@]}" || true

    if [[ -z "$(listenerPids "${_PORT}")" ]]; then
        printNestedStatus 4 "✓" "${_PORT} frei" OK
        return 0
    fi
    printNestedStatus 4 "✗" "${_PORT} weiterhin belegt" ERR
    return 1
}

# Gibt alle Ports frei.
#
# Returns:
#   0 wenn alle Ports frei sind, 1 sonst
releaseAll() {
    local _FAILED=0
    local _PORT
    themeStyle "▶ Ports freigeben in ${PROJECT_DIR}" "${THEME_COLOR_GROUP}"
    echo
    # Zuerst overmind: Sonst koennte er beendete Apps neu starten. Mit --port N
    # gilt nur dieser Port; der Dev-Stack des Projekts bleibt (etwa wenn
    # nach --all eine fremde App beendet wird).
    if [[ ${#CLI_PORTS[@]} -eq 0 ]]; then
        releaseOvermind || _FAILED=1
    fi
    for _PORT in "${PORTS[@]}"; do
        releasePort "${_PORT}" || _FAILED=1
    done
    if [[ "${_FAILED}" -ne 0 ]]; then
        {
            echo
            printThemeStatus "✗" "Nicht alle Ports sind frei; wer sie belegt, zeigt:" ERR
            printThemeHint "${APPNAME} --status"
            echo
        } >&2
    fi
    return "${_FAILED}"
}

# Gibt die Ports mit Namen aus, nach Port sortiert: "NAME PORT" je Zeile; ein
# Port ohne Namen (nur PORTS=() oder --port) steht als "- PORT".
listPorts() {
    local _PORT _ENTRY _FOUND
    for _PORT in "${PORTS[@]}"; do
        _FOUND=false
        for _ENTRY in "${NAMED_PORTS[@]+"${NAMED_PORTS[@]}"}"; do
            if [[ "${_ENTRY##* }" == "${_PORT}" ]]; then
                printf '%s\n' "${_ENTRY}"
                _FOUND=true
            fi
        done
        [[ "${_FOUND}" == true ]] || printf -- '- %s\n' "${_PORT}"
    done
}

# Gibt den Port eines Namens aus; sonst stdout leer und Exit 1.
#
# Params:
#   $1 - Name (Gross-/Kleinschreibung und _/- egal)
#
# Returns:
#   0 wenn es den Namen gibt, 1 sonst
portOf() {
    local _WANTED _ENTRY
    _WANTED="$(portName "$1")"
    for _ENTRY in "${NAMED_PORTS[@]+"${NAMED_PORTS[@]}"}"; do
        if [[ "${_ENTRY%% *}" == "${_WANTED}" ]]; then
            printf '%s\n' "${_ENTRY##* }"
            return 0
        fi
    done
    {
        echo
        printThemeStatus "✗" "Kein Port namens ${_WANTED}. Die Namen nennt:" ERR
        printThemeHint "${APPNAME} --list"
        echo
    } >&2
    return 1
}

# Bricht mit Fehlermeldung ab, wenn ein Werkzeug fehlt.
requireTools() {
    local _TOOL
    for _TOOL in lsof pgrep ps; do
        if ! command -v "${_TOOL}" >/dev/null 2>&1; then
            {
                echo
                printThemeStatus "✗" "${_TOOL} ist nicht installiert." ERR
                echo
            } >&2
            exit 1
        fi
    done
}

# Laedt die Ports aus Config oder Optionen; bricht bei Fehlern ab.
resolvePorts() {
    if [[ ${#CLI_PORTS[@]} -gt 0 ]]; then
        PORTS=("${CLI_PORTS[@]}")
        return 0
    fi
    local _RC=0
    loadPorts || _RC=$?
    [[ "${_RC}" -eq 0 ]] && return 0
    local -r _CONFIG="${CONFIG_DISPLAY}"
    # Naechster Schritt in eigener Zeile. Eine neue Config empfiehlt keiner:
    # Ports gehoeren an die Stelle, die sie beim Start setzt.
    {
        echo
        case "${_RC}" in
            2)
                printThemeStatus "✗" "${_CONFIG} nicht gefunden in ${PROJECT_DIR}. Pfad pruefen oder --config weglassen." ERR
                ;;
            3)
                printThemeStatus "✗" "Keine Ports gefunden. Den Port in ${PROCFILE} in die Zeile des Prozesses schreiben ($(themeAccent "--port N" "${THEME_COLOR_DANGER}") oder $(themeAccent "PORT=N" "${THEME_COLOR_DANGER}")), bei Vite als server.port in dessen vite.config.ts:" ERR
                printThemeHint "web: npm run dev -- --port 5173"
                ;;
            4)
                printThemeStatus "✗" "${PROCFILE} oder ${_CONFIG} nennt einen ungueltigen Port: ${PORTS[*]}. Den Wert dort korrigieren." ERR
                ;;
            5)
                printThemeStatus "✗" "${PROCFILE} und ${_CONFIG} nennen fuer ${PORTS[*]} verschiedene Ports. Den Port in einer der beiden Dateien angleichen; beide Werte zeigt:" ERR
                printThemeHint "grep -n -i -- '${PORTS[*]//-/.}' ${PROCFILE} ${_CONFIG}"
                ;;
            *)
                printThemeStatus "✗" "${_CONFIG} laesst sich nicht laden (rc=${_RC})." ERR
                ;;
        esac
        echo
    } >&2
    exit 1
}

# Parst die Optionen.
parseArgs() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -s|--status)  ACTION="status" ;;
            -C|--check)   ACTION="check" ;;
            -l|--list)    ACTION="list" ;;
            -A|--all)     ACTION="all" ;;
            -o|--port-of)
                if [[ $# -lt 2 || ! "$2" =~ ^[A-Za-z0-9_-]+$ ]]; then
                    printThemeStatus "✗" "--port-of braucht einen Namen (Buchstaben, Ziffern, _ und -)" ERR >&2
                    exit 1
                fi
                ACTION="port-of"
                PORT_OF="$2"
                shift
                ;;
            -k|--kill)    ACTION="kill" ;;
            -n|--dry-run) DRY_RUN=true ;;
            -a|--any-dir) ANY_DIR=true ;;
            -p|--port)
                if [[ $# -lt 2 ]] || ! isValidPort "$2"; then
                    printThemeStatus "✗" "--port braucht eine Portnummer (1–65535)" ERR >&2
                    exit 1
                fi
                CLI_PORTS+=("$2")
                shift
                ;;
            -t|--timeout)
                if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+$ ]]; then
                    printThemeStatus "✗" "--timeout braucht eine Zahl in Sekunden" ERR >&2
                    exit 1
                fi
                TIMEOUT="$2"
                shift
                ;;
            -c|--config)
                if [[ $# -lt 2 ]]; then
                    printThemeStatus "✗" "--config braucht einen Dateinamen" ERR >&2
                    exit 1
                fi
                CONFIG_NAME="$2"
                CONFIG_DISPLAY="$2"
                CONFIG_EXPLICIT=true
                shift
                ;;
            -h|--help)    usage; exit 0 ;;
            *) printThemeStatus "✗" "Unbekannte Option: $1" ERR >&2; usage; exit 1 ;;
        esac
        shift
    done
}

main() {
    if [[ $# -eq 0 ]]; then
        usage
        exit 0
    fi
    parseArgs "$@"
    if [[ -z "${ACTION}" ]]; then
        printThemeStatus "✗" "Keine Aktion — $(themeAccent --status "${THEME_COLOR_DANGER}"), $(themeAccent --check "${THEME_COLOR_DANGER}"), $(themeAccent --list "${THEME_COLOR_DANGER}"), $(themeAccent --port-of "${THEME_COLOR_DANGER}"), $(themeAccent --all "${THEME_COLOR_DANGER}") oder $(themeAccent --kill "${THEME_COLOR_DANGER}") angeben" ERR >&2
        usage
        exit 1
    fi
    if [[ "${DRY_RUN}" == true && "${ACTION}" != "kill" ]]; then
        printThemeStatus "✗" "--dry-run gilt nur mit --kill" ERR >&2
        exit 1
    fi
    # --list und --port-of schauen keine Prozesse an: ohne lsof, pgrep und ps.
    [[ "${ACTION}" == "list" || "${ACTION}" == "port-of" ]] || requireTools
    # --all braucht keine Ports des Projekts, es zeigt alle der Maschine.
    if [[ "${ACTION}" == "all" ]]; then
        if [[ ${#CLI_PORTS[@]} -gt 0 ]]; then
            printThemeStatus "✗" "--all zeigt alle Ports; fuer einzelne $(themeAccent --status "${THEME_COLOR_DANGER}") mit --port" ERR >&2
            exit 1
        fi
        showAllPorts
        return 0
    fi
    resolvePorts

    case "${ACTION}" in
        list)    listPorts ;;
        port-of) portOf "${PORT_OF}" ;;
        status) showPorts ;;
        check)  checkPorts ;;
        kill)   releaseAll ;;
    esac
}

main "$@"
