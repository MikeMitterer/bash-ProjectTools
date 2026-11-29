#!/usr/bin/env bash
#------------------------------------------------------------------------------
# dev-ports.test.sh — Tests fuer src/bash/dev-ports.sh
#
# Integrationstests: Das Script laeuft als Prozess gegen echte lauschende
# Prozesse (python3 -m http.server auf freien Ports). Kein Mock — nur so zeigt
# sich, ob ein Port danach wirklich frei ist.
#
# Der wichtigste Fall ist `testFremdesVerzeichnisBleibtUnberuehrt`: Ein Prozess
# aus einem anderen Projekt darf ohne --any-dir nie beendet werden.
#
# Jeder Test raeumt nur die Prozesse auf, die er selbst gestartet hat.
#
# Verwendung:
#   ./tests/bash/dev-ports.test.sh --run
#   ./tests/bash/dev-ports.test.sh --help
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

SCRIPT_UNDER_TEST="$(cd "$(dirname "$0")/../../src/bash" && pwd)/dev-ports.sh"
readonly SCRIPT_UNDER_TEST

TESTS_RUN=0
TESTS_FAILED=0
FIXTURE=""
STARTED_PIDS=()
OUTPUT=""
EXIT_CODE=0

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
    TESTS_RUN=$((TESTS_RUN + 1))
    if [[ "$1" -eq 0 ]]; then
        echo -e "  ${GREEN}✓${NC} $2"
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo -e "  ${RED}✗${NC} $2"
        local _LINE
        while IFS= read -r _LINE; do
            echo "        | ${_LINE}"
        done <<<"${OUTPUT}"
    fi
}

# Prueft eine Bedingung (Befehl) und meldet das Ergebnis.
#
# Params:
#   $1    - Beschreibung
#   $2... - Befehl, der bei Erfolg 0 liefert
assertThat() {
    local -r _TEXT="$1"
    shift
    if "$@"; then report 0 "${_TEXT}"; else report 1 "${_TEXT}"; fi
}

# Gibt einen freien TCP-Port auf 127.0.0.1 aus.
freePort() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

# Prueft, ob auf dem Port jemand lauscht.
#
# Params:
#   $1 - Port
isListening() {
    [[ -n "$(lsof -nP -t -iTCP:"$1" -sTCP:LISTEN 2>/dev/null)" ]]
}

isFree() { ! isListening "$1"; }

isAlive() { kill -0 "$1" 2>/dev/null; }

isDead() { ! isAlive "$1"; }

# Startet einen lauschenden Python-Server und wartet, bis der Port offen ist.
# Die PID landet in STARTED_PID.
#
# Params:
#   $1 - Arbeitsverzeichnis
#   $2 - Port
#   $3 - Python-Code vor dem Serverstart (optional)
startListener() {
    local -r _DIR="$1"
    local -r _PORT="$2"
    local -r _PRELUDE="${3:-}"
    (
        cd "${_DIR}" || exit 1
        exec python3 -c "
import http.server, signal, subprocess, sys
${_PRELUDE}
http.server.HTTPServer(('127.0.0.1', ${_PORT}), http.server.SimpleHTTPRequestHandler).serve_forever()
" >/dev/null 2>&1
    ) &
    STARTED_PID=$!
    # Ohne Jobtabelle meldet die Shell beendete Listener nicht als "Killed: 9".
    disown "${STARTED_PID}" 2>/dev/null || true
    STARTED_PIDS+=("${STARTED_PID}")
    local _TRY
    for _TRY in $(seq 1 50); do
        isListening "${_PORT}" && return 0
        sleep 0.1
    done
    echo "Listener auf ${_PORT} startete nicht" >&2
    return 1
}

# Startet das Script im Projektverzeichnis. Ausgabe ohne ANSI-Farben in
# OUTPUT, Exit-Code in EXIT_CODE.
runScript() {
    local _RAW
    _RAW="$(cd "${FIXTURE}/project" && "${SCRIPT_UNDER_TEST}" "$@" 2>&1)"
    EXIT_CODE=$?
    OUTPUT="$(printf '%s' "${_RAW}" | sed $'s/\x1b\\[[0-9;]*m//g')"
}

# Startet das Script im Projektverzeichnis in einem Pseudo-Terminal mit fester
# Breite, wie in einem echten Terminalfenster: stdin, stdout und stderr sind
# das Terminal. Ausgabe ohne ANSI-Farben in OUTPUT, Exit-Code in EXIT_CODE.
#
# Params:
#   $1    - Spalten des Terminals
#   $2... - Optionen fuer das Script
runScriptInTerminal() {
    local -r _COLS="$1"
    shift
    local _RAW
    _RAW="$(cd "${FIXTURE}/project" && python3 - "${_COLS}" "${SCRIPT_UNDER_TEST}" "$@" <<'PTY'
import fcntl, os, pty, struct, sys, termios
pid, fd = pty.fork()
if pid == 0:
    fcntl.ioctl(1, termios.TIOCSWINSZ, struct.pack("HHHH", 40, int(sys.argv[1]), 0, 0))
    os.execvp(sys.argv[2], sys.argv[2:])
out = b""
while True:
    try:
        chunk = os.read(fd, 65536)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
_, status = os.waitpid(pid, 0)
sys.stdout.write(out.decode("utf-8", "replace").replace("\r", ""))
sys.exit(os.waitstatus_to_exitcode(status))
PTY
)"
    EXIT_CODE=$?
    OUTPUT="$(printf '%s' "${_RAW}" | sed $'s/\x1b\\[[0-9;]*m//g')"
}

outputContains() { [[ "${OUTPUT}" == *"$1"* ]]; }

outputLacks() { [[ "${OUTPUT}" != *"$1"* ]]; }

# Prueft die zwei Zeilen unter "PORT belegt", die den Prozess dahinter beschreiben.
#
# Params:
#   $1 - Port
#   $2 - erwarteter Text
portBlockContains() { grep -A2 -- "$1 belegt" <<<"${OUTPUT}" | grep -q -- "$2"; }

# Prueft die Tabellenzeile von --all zu Port und PID: Sie steht allein in einer
# Zeile und enthaelt den erwarteten Text (Ort oder Befehl).
#
# Params:
#   $1 - Port
#   $2 - PID
#   $3 - erwarteter Text
portRowContains() {
    grep -E -- "^[[:space:]]*$1[[:space:]]+$2[[:space:]]" <<<"${OUTPUT}" | grep -q -- "$3"
}

# Prueft, dass die Tabellenzeile zu Port und PID genau so breit ist wie das
# Terminal (in Zeichen) und keine Zeile der Tabelle breiter.
#
# Params:
#   $1 - Port
#   $2 - PID
#   $3 - Spalten des Terminals
portRowFillsTerminal() {
    local _ROW _LINE
    _ROW="$(grep -E -- "^[[:space:]]*$1[[:space:]]+$2[[:space:]]" <<<"${OUTPUT}")" || return 1
    [[ ${#_ROW} -eq $3 ]] || return 1
    while IFS= read -r _LINE; do
        [[ ${#_LINE} -le $3 ]] || return 1
    done < <(grep -E '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]' <<<"${OUTPUT}")
}

portRowLacks() {
    grep -E -- "^[[:space:]]*$1[[:space:]]+$2[[:space:]]" <<<"${OUTPUT}" | grep -qv -- "$3"
}

exitCodeIs() { [[ "${EXIT_CODE}" -eq "$1" ]]; }

setupFixture() {
    FIXTURE="$(mktemp -d)"
    mkdir -p "${FIXTURE}/project" "${FIXTURE}/other"
}

# Beendet nur die selbst gestarteten Prozesse und loescht das Temp-Verzeichnis.
teardownFixture() {
    local _PID
    for _PID in "${STARTED_PIDS[@]+"${STARTED_PIDS[@]}"}"; do
        pkill -KILL -P "${_PID}" 2>/dev/null || true
        kill -KILL "${_PID}" 2>/dev/null || true
    done
    STARTED_PIDS=()
    if [[ -n "${FIXTURE}" && -d "${FIXTURE}" ]]; then
        rm -rf "${FIXTURE}"
    fi
    FIXTURE=""
}

testOhneArgumentKommtHilfe() {
    setupFixture
    runScript
    assertThat "ohne Argument: Hilfe, Exit 0" exitCodeIs 0
    assertThat "ohne Argument: Usage-Zeile" outputContains "Usage: dev-ports.sh"
    teardownFixture
}

# Ohne Port nennt der naechste Schritt das Procfile, keine neue Config.
testOhneConfigKommtTipp() {
    setupFixture
    runScript --status
    assertThat "ohne Procfile und Config: Exit 1" exitCodeIs 1
    assertThat "ohne Procfile und Config: Tipp auf Procfile.dev" outputContains "Procfile.dev"
    assertThat "ohne Procfile und Config: Tipp auf PORT=N" outputContains "PORT=N"
    assertThat "ohne Procfile und Config: Tipp auf server.port" outputContains "server.port"
    assertThat "ohne Procfile und Config: keine Config empfohlen" outputLacks "--example"
    teardownFixture
}

# Ohne Config: Ports aus `--port N`, `PORT=N` (auch nach env) und server.port
# der Vite-Konfiguration im Ordner des Prozesses, benannt nach dem Prozess.
# Aufbau wie StockPortfolio; auskommentierte Ports, Proxy-Ziele, hmr- und
# preview-Ports zaehlen nicht, ein --port in der Zeile geht Vite vor.
testPortsOhneConfigAusProcfileUndVite() {
    setupFixture
    local -r _P="${FIXTURE}/project"
    mkdir -p "${_P}/frontend" "${_P}/api" "${_P}/docs" "${_P}/stub"
    # shellcheck disable=SC2016  # Procfile-Text: $STUB_PORT bleibt eine Variable
    printf '%s\n' \
        'frontend: npm run dev --prefix frontend' \
        'api: env STOCKPORTFOLIO_PUBLIC_ORIGIN=http://localhost:5175 PORT=8080 npm run dev --prefix api' \
        'docs: cd docs && npx vite --port 6006' \
        'stub: cd stub && npx vite --port "$STUB_PORT"' >"${_P}/Procfile.dev"
    printf '{ "scripts": { "dev": "vite --config vite.config.ts" } }\n' >"${_P}/frontend/package.json"
    cat >"${_P}/frontend/vite.config.ts" <<'EOF'
import { defineConfig } from 'vite'
export default defineConfig({
  plugins: [{ name: 'x', configureServer(server) { return { port: 1 } } }],
  test: { server: { deps: { inline: ['x'] }, port: 2 } },
  server: {
    // port: 5173,
    /* port: 5174, */
    proxy: { '/api': 'http://127.0.0.1:8080' },
    hmr: { port: 24678 },
    port: 5175,
    strictPort: true,
  },
  preview: { port: 4175 },
})
EOF
    printf '{ "scripts": { "dev": "node src/index.js" } }\n' >"${_P}/api/package.json"
    printf 'export default { server: { port: 5180 } }\n' >"${_P}/docs/vite.config.js"
    printf 'export default { server: { port: 5190 } }\n' >"${_P}/stub/vite.config.mjs"
    runScript --list
    assertThat "ohne Config: Exit 0" exitCodeIs 0
    assertThat "ohne Config: Vite, PORT= nach env und --port vor Vite" \
        [ "${OUTPUT}" == $'frontend 5175\ndocs 6006\napi 8080' ]
    runScript --check
    assertThat "ohne Config: --check prueft dieselben Ports" outputContains "5175 frei"
    assertThat "ohne Config: --check auch PORT=" outputContains "8080 frei"

    rm "${_P}/Procfile.dev"
    printf 'export default { server: { port: 5199 } }\n' >"${_P}/vite.config.ts"
    runScript --list
    assertThat "ohne Procfile: server.port der Vite-Konfiguration im Root als vite" \
        [ "${OUTPUT}" == "vite 5199" ]
    teardownFixture
}

# Vite-Konfiguration ausserhalb des Ordners, die der Aufruf mit --config nennt:
# ohne Procfile.dev aus dem npm-Skript dev (Aufbau wie ux-foundation), mit
# Procfile.dev aus dem gestarteten npm-Skript oder direkt aus der Zeile.
testViteConfigAusDemAufruf() {
    setupFixture
    local -r _P="${FIXTURE}/project"
    mkdir -p "${_P}/showcase"
    printf '{ "scripts": { "dev": "vite --config showcase/vite.config.ts", "build": "vite build" } }\n' \
        >"${_P}/package.json"
    printf 'export default { server: { port: 5177 }, preview: { port: 4177 } }\n' \
        >"${_P}/showcase/vite.config.ts"
    runScript --list
    assertThat "ohne Procfile: server.port der Konfiguration aus dem Skript dev" \
        [ "${OUTPUT}" == "vite 5177" ]
    runScript --port-of vite
    assertThat "ohne Procfile: --port-of vite nennt den Port" [ "${OUTPUT}" == "5177" ]

    printf 'export default { server: { port: 5178 } }\n' >"${_P}/showcase/ui.config.ts"
    printf '%s\n' 'web: npm run dev' 'ui: npx vite --config=showcase/ui.config.ts --host' \
        >"${_P}/Procfile.dev"
    runScript --list
    assertThat "Procfile: --config aus dem npm-Skript und direkt aus der Zeile" \
        [ "${OUTPUT}" == $'web 5177\nui 5178' ]
    teardownFixture
}

# --example gibt es nicht mehr: Die Ports kommen aus Procfile.dev und der
# Vite-Konfiguration, eine Beispiel-Config braucht kein Projekt.
testExampleGibtEsNichtMehr() {
    setupFixture
    printf 'backend: uvicorn app:app --port 8000\n' >"${FIXTURE}/project/Procfile.dev"
    runScript --example
    assertThat "--example: Exit 1" exitCodeIs 1
    assertThat "--example: unbekannte Option" outputContains "Unbekannte Option"
    runScript --help
    assertThat "--help nennt --example nicht mehr" outputLacks "--example"
    teardownFixture
}

# Ohne Config gilt der Port aus Procfile.dev, und eine Aenderung dort gilt
# beim naechsten Aufruf, ohne die Config neu zu erzeugen.
testPortAusProcfileOhneConfig() {
    setupFixture
    local -r _OLD="$(freePort)"
    local -r _NEW="$(freePort)"
    printf 'web: npm run dev -- --port %s\n' "${_OLD}" >"${FIXTURE}/project/Procfile.dev"
    startListener "${FIXTURE}/project" "${_OLD}"
    runScript --kill
    assertThat "Procfile: Exit 0" exitCodeIs 0
    assertThat "Procfile: Port frei" isFree "${_OLD}"

    printf 'web: npm run dev -- --port %s\n' "${_NEW}" >"${FIXTURE}/project/Procfile.dev"
    startListener "${FIXTURE}/project" "${_NEW}"
    runScript --kill
    assertThat "Procfile geaendert: Exit 0" exitCodeIs 0
    assertThat "Procfile geaendert: neuer Port frei" isFree "${_NEW}"
    assertThat "Procfile geaendert: alter Port nicht mehr geprueft" outputLacks "${_OLD}"
    teardownFixture
}

# Ports aus Procfile.dev und Config gelten zusammen, jeder nur einmal. Der
# Kernfall: Die Config nennt nur einen weiteren Port, der Procfile-Port gilt
# trotzdem. Danach eine alte Config, die den Procfile-Port mitzaehlt.
testProcfileUndConfigZusammen() {
    setupFixture
    local -r _WEB="$(freePort)"
    local -r _EXTRA="$(freePort)"
    printf 'web: npm run dev -- --port %s\n' "${_WEB}" >"${FIXTURE}/project/Procfile.dev"
    printf 'PORTS=(%s)\n' "${_EXTRA}" >"${FIXTURE}/project/.dev-ports.conf.sh"
    startListener "${FIXTURE}/project" "${_WEB}"
    runScript --kill
    assertThat "nur weiterer Port in Config: Exit 0" exitCodeIs 0
    assertThat "nur weiterer Port in Config: Procfile-Port beendet" isFree "${_WEB}"
    assertThat "nur weiterer Port in Config: Port aus Config geprueft" outputContains "${_EXTRA} ist frei"

    printf 'PORTS=(%s %s)\n' "${_EXTRA}" "${_WEB}" >"${FIXTURE}/project/.dev-ports.conf.sh"
    runScript --status
    assertThat "alte Config: Exit 0" exitCodeIs 0
    assertThat "alte Config: doppelter Port nur einmal" \
        [ "$(grep -c -- "${_WEB} frei" <<<"${OUTPUT}")" -eq 1 ]
    teardownFixture
}

testShowNenntFreienUndBelegtenPort() {
    setupFixture
    local -r _BUSY="$(freePort)"
    local -r _FREE="$(freePort)"
    startListener "${FIXTURE}/project" "${_BUSY}"
    runScript --status --port "${_BUSY}" --port "${_FREE}"
    assertThat "--status: Exit 0" exitCodeIs 0
    assertThat "--status: freier Port als frei" outputContains "${_FREE} frei"
    assertThat "--status: belegter Port mit PID" outputContains "PID ${STARTED_PID}"
    assertThat "--status: belegter Port mit Benutzer" outputContains "$(id -un)"
    assertThat "--status: beendet nichts" isAlive "${STARTED_PID}"
    teardownFixture
}

testKillBeendetLauscherSamtKind() {
    setupFixture
    local -r _PORT="$(freePort)"
    startListener "${FIXTURE}/project" "${_PORT}" \
        "CHILD = subprocess.Popen(['sleep', '300'])"
    local -r _LISTENER="${STARTED_PID}"
    local _CHILD
    _CHILD="$(pgrep -P "${_LISTENER}" | head -n1)"
    runScript --kill --port "${_PORT}"
    assertThat "--kill: Exit 0" exitCodeIs 0
    assertThat "--kill: Port frei" isFree "${_PORT}"
    assertThat "--kill: Lauscher beendet" isDead "${_LISTENER}"
    assertThat "--kill: Kindprozess beendet" isDead "${_CHILD}"
    assertThat "--kill ohne Procfile.dev: kein overmind-Schritt in der Ausgabe" outputLacks "overmind"
    teardownFixture
}

# --check beendet nichts und meldet einen belegten Port mit Exit 1; mit
# --port N braucht es weder overmind noch Procfile.dev noch Config.
testCheckMeldetBelegtenPort() {
    setupFixture
    local -r _PORT="$(freePort)"
    runScript --check --port "${_PORT}"
    assertThat "--check frei: Exit 0" exitCodeIs 0
    assertThat "--check frei: Port als frei" outputContains "${_PORT} frei"

    startListener "${FIXTURE}/project" "${_PORT}"
    runScript --check --port "${_PORT}"
    assertThat "--check belegt: Exit 1" exitCodeIs 1
    assertThat "--check belegt: nennt den Prozess" outputContains "PID ${STARTED_PID}"
    assertThat "--check belegt: naechster Schritt --kill" outputContains "--kill"
    assertThat "--check belegt: beendet nichts" isAlive "${STARTED_PID}"
    assertThat "--check: kein overmind-Schritt" outputLacks "overmind"
    teardownFixture
}

# Ein Worktree unter dem Projekt ist ein eigener Checkout: Seine Prozesse
# gehoeren nicht zum Hauptcheckout und bleiben bei --kill unberuehrt.
testWorktreeProzessBleibtUnberuehrt() {
    setupFixture
    local -r _PORT="$(freePort)"
    local -r _GIT=(git -c user.name=Test -c user.email=test@example.invalid -C "${FIXTURE}/project")
    "${_GIT[@]}" init -q
    "${_GIT[@]}" commit -q --allow-empty -m init
    "${_GIT[@]}" worktree add -q .worktrees/wt
    startFakeOvermind "${FIXTURE}/project/.worktrees/wt" "tmux -C -L overmind-wt-abc new -s wt"
    local -r _TMUX="${STARTED_PID}"
    startListener "${FIXTURE}/project/.worktrees/wt" "${_PORT}"
    writePortConfig "${_PORT}"
    runScript --kill
    assertThat "Worktree: Exit 1" exitCodeIs 1
    assertThat "Worktree: Prozess lebt" isAlive "${STARTED_PID}"
    assertThat "Worktree: als anderer Checkout gemeldet" outputContains "anderer Checkout"
    assertThat "Worktree: overmind dort lebt" isAlive "${_TMUX}"
    teardownFixture
}

testDryRunBeendetNichts() {
    setupFixture
    local -r _PORT="$(freePort)"
    startListener "${FIXTURE}/project" "${_PORT}"
    runScript --kill --dry-run --port "${_PORT}"
    assertThat "--dry-run: Exit 0" exitCodeIs 0
    assertThat "--dry-run: kuendigt an" outputContains "Dry-Run"
    assertThat "--dry-run: Prozess lebt" isAlive "${STARTED_PID}"
    teardownFixture
}

testFremdesVerzeichnisBleibtUnberuehrt() {
    setupFixture
    local -r _PORT="$(freePort)"
    startListener "${FIXTURE}/other" "${_PORT}"
    runScript --kill --port "${_PORT}"
    assertThat "fremdes Verzeichnis: Exit 1" exitCodeIs 1
    assertThat "fremdes Verzeichnis: Prozess lebt" isAlive "${STARTED_PID}"
    assertThat "fremdes Verzeichnis: Hinweis auf --any-dir" outputContains "--any-dir"

    runScript --kill --any-dir --port "${_PORT}"
    assertThat "--any-dir: Exit 0" exitCodeIs 0
    assertThat "--any-dir: Prozess beendet" isDead "${STARTED_PID}"
    teardownFixture
}

testSigtermIgnoriertFolgtSigkill() {
    setupFixture
    local -r _PORT="$(freePort)"
    startListener "${FIXTURE}/project" "${_PORT}" \
        "signal.signal(signal.SIGTERM, signal.SIG_IGN)"
    runScript --kill --timeout 1 --port "${_PORT}"
    assertThat "SIGTERM ignoriert: Exit 0" exitCodeIs 0
    assertThat "SIGTERM ignoriert: SIGKILL gemeldet" outputContains "SIGKILL"
    assertThat "SIGTERM ignoriert: Prozess beendet" isDead "${STARTED_PID}"
    assertThat "SIGTERM ignoriert: Port frei" isFree "${_PORT}"
    teardownFixture
}

# Startet einen Prozess, dessen Kommandozeile wie overmind bzw. sein
# tmux-Server aussieht (`exec -a` setzt argv[0]); PID in STARTED_PID.
#
# Params:
#   $1 - Arbeitsverzeichnis
#   $2 - vorgetaeuschte Kommandozeile
startFakeOvermind() {
    (
        cd "$1" || exit 1
        exec -a "$2" sleep 300
    ) &
    STARTED_PID=$!
    disown "${STARTED_PID}" 2>/dev/null || true
    STARTED_PIDS+=("${STARTED_PID}")
    sleep 0.3
}

# Nennt den Port als Port des Projekts (Config), damit --kill ohne --port
# den ganzen Ablauf samt overmind-Schritt geht.
#
# Params:
#   $1 - Port
writePortConfig() {
    printf 'PORTS=(%s)\n' "$1" >"${FIXTURE}/project/.dev-ports.conf.sh"
}

# --kill gibt die Ports des Projekts frei und beendet dabei overmind-Reste des
# Projekts. Mit --port N gilt nur dieser Port: overmind bleibt, sonst beendete
# der Aufruf aus --all fuer eine fremde App den eigenen Dev-Stack mit.
testOvermindResteDesProjektsWerdenBeendet() {
    setupFixture
    local -r _PORT="$(freePort)"
    startFakeOvermind "${FIXTURE}/project" "tmux -C -L overmind-project-abc new -s project"
    local -r _TMUX="${STARTED_PID}"
    startFakeOvermind "${FIXTURE}/other" "tmux -C -L overmind-other-xyz new -s other"
    local -r _FOREIGN="${STARTED_PID}"
    runScript --kill --port "${_PORT}" --any-dir
    assertThat "--kill --port: Exit 0" exitCodeIs 0
    assertThat "--kill --port: overmind des Projekts lebt" isAlive "${_TMUX}"
    assertThat "--kill --port: kein overmind-Schritt" outputLacks "overmind"
    writePortConfig "${_PORT}"
    runScript --kill
    assertThat "overmind: Exit 0" exitCodeIs 0
    assertThat "overmind: tmux-Rest des Projekts beendet" isDead "${_TMUX}"
    assertThat "overmind: tmux eines anderen Projekts lebt" isAlive "${_FOREIGN}"
    teardownFixture
}

testVerwaisteOvermindSocketWirdEntfernt() {
    setupFixture
    local -r _PORT="$(freePort)"
    python3 -c "import socket; s=socket.socket(socket.AF_UNIX); s.bind('${FIXTURE}/project/.overmind.sock'); s.close()"
    writePortConfig "${_PORT}"
    runScript --kill --dry-run
    assertThat "Socket: Dry-Run laesst sie liegen" [ -S "${FIXTURE}/project/.overmind.sock" ]
    runScript --kill
    assertThat "Socket: Exit 0" exitCodeIs 0
    assertThat "Socket: verwaiste .overmind.sock entfernt" [ ! -e "${FIXTURE}/project/.overmind.sock" ]
    teardownFixture
}

# Ein lebender Socket bleibt liegen. Wie overmind relativ gebunden: lsof findet
# den Besitzer ueber den absoluten Pfad dann nicht (StockPortfolio T-86).
testLebenderOvermindSocketBleibt() {
    setupFixture
    local -r _PORT="$(freePort)"
    (
        cd "${FIXTURE}/project" || exit 1
        exec python3 -c "
import socket, time
s = socket.socket(socket.AF_UNIX)
s.bind('.overmind.sock')
s.listen(5)
time.sleep(60)
" >/dev/null 2>&1
    ) &
    local -r _OWNER=$!
    disown "${_OWNER}" 2>/dev/null || true
    STARTED_PIDS+=("${_OWNER}")
    local _TRY
    for _TRY in $(seq 1 50); do
        [[ -S "${FIXTURE}/project/.overmind.sock" ]] && break
        sleep 0.1
    done
    runScript --status --port "${_PORT}"
    assertThat "lebender Socket: --status meldet ihn nicht als verwaist" outputLacks "verwaiste"
    writePortConfig "${_PORT}"
    runScript --kill
    assertThat "lebender Socket: --kill Exit 0" exitCodeIs 0
    assertThat "lebender Socket: --kill laesst ihn liegen" [ -S "${FIXTURE}/project/.overmind.sock" ]
    assertThat "lebender Socket: Besitzer lebt" isAlive "${_OWNER}"
    teardownFixture
}

testMehrfachaufrufNacheinander() {
    setupFixture
    local -r _PORT="$(freePort)"
    startListener "${FIXTURE}/project" "${_PORT}"
    runScript --kill --port "${_PORT}"
    assertThat "1. Aufruf: Exit 0" exitCodeIs 0
    runScript --kill --port "${_PORT}"
    assertThat "2. Aufruf ohne Stack: Exit 0" exitCodeIs 0
    assertThat "2. Aufruf ohne Stack: Port frei gemeldet" outputContains "${_PORT} ist frei"
    runScript --kill --port "${_PORT}"
    assertThat "3. Aufruf ohne Stack: Exit 0" exitCodeIs 0
    teardownFixture
}

testMehrfachaufrufGleichzeitig() {
    setupFixture
    local -r _PORT="$(freePort)"
    startListener "${FIXTURE}/project" "${_PORT}" \
        "CHILD = subprocess.Popen(['sleep', '300'])"
    local -r _LISTENER="${STARTED_PID}"
    python3 -c "import socket; s=socket.socket(socket.AF_UNIX); s.bind('${FIXTURE}/project/.overmind.sock'); s.close()"
    writePortConfig "${_PORT}"
    local _RUNNERS=()
    local _RUN
    for _RUN in 1 2 3; do
        (cd "${FIXTURE}/project" && "${SCRIPT_UNDER_TEST}" --kill >"${FIXTURE}/run-${_RUN}.log" 2>&1) &
        _RUNNERS+=("$!")
    done
    local _FAILED=0
    for _RUN in "${_RUNNERS[@]}"; do
        wait "${_RUN}" || _FAILED=1
    done
    OUTPUT="$(cat "${FIXTURE}"/run-*.log)"
    assertThat "3 gleichzeitige Aufrufe: alle Exit 0" [ "${_FAILED}" -eq 0 ]
    assertThat "3 gleichzeitige Aufrufe: Port frei" isFree "${_PORT}"
    assertThat "3 gleichzeitige Aufrufe: Lauscher beendet" isDead "${_LISTENER}"
    assertThat "3 gleichzeitige Aufrufe: Socket entfernt" [ ! -e "${FIXTURE}/project/.overmind.sock" ]
    teardownFixture
}

# Wettlauf aus dem gleichzeitigen Aufruf, deterministisch: lsof meldet einen
# Lauscher, der bei der Besitzerpruefung schon beendet ist (ein Stub vorn im
# PATH nennt die PID eines beendeten Prozesses). Das ist kein fremder Benutzer;
# der Port ist frei, Exit 0.
testBeendeterLauscherIstKeinFremderBenutzer() {
    setupFixture
    local -r _PORT="$(freePort)" _STUBS="${FIXTURE}/stubs"
    local _GONE
    sleep 0 &
    _GONE=$!
    wait "${_GONE}"
    mkdir -p "${_STUBS}"
    # Erster Aufruf mit -t: die beendete PID; danach ist der Port frei. -d cwd: das Projekt.
    cat > "${_STUBS}/lsof" <<EOF
#!/usr/bin/env bash
case " \$* " in
    *" -t "*) [[ -e "${_STUBS}/seen" ]] || { : > "${_STUBS}/seen"; echo ${_GONE}; } ;;
    *" -d cwd "*) echo "n${FIXTURE}/project" ;;
esac
EOF
    chmod +x "${_STUBS}/lsof"
    PATH="${_STUBS}:${PATH}" runScript --kill --port "${_PORT}"
    assertThat "beendeter Lauscher: Exit 0" exitCodeIs 0
    assertThat "beendeter Lauscher: kein fremder Benutzer" outputLacks "anderen Benutzer"
    assertThat "beendeter Lauscher: als beendet gemeldet" outputContains "inzwischen beendet"
    # Gegenprobe: ein lebender Prozess eines anderen Benutzers (PID 1, root)
    # bleibt fremd und unberuehrt, Exit 1. Als root waere PID 1 kein fremder
    # Prozess; dann entfaellt die Gegenprobe. Der Stub nennt fuer PID 1 ein cwd
    # ausserhalb des Projekts, damit auch isInsideProject sie ausschliesst.
    if [[ "$(id -u)" -eq 0 ]]; then
        echo "  - fremder Lauscher: uebersprungen, die Suite laeuft als root"
        teardownFixture
        return
    fi
    command rm -f -- "${_STUBS}/seen"
    sed -i.bak -e "s/echo ${_GONE};/echo 1;/" -e "s|echo \"n${FIXTURE}/project\"|echo \"n/\"|" "${_STUBS}/lsof"
    PATH="${_STUBS}:${PATH}" runScript --kill --port "${_PORT}"
    assertThat "fremder Lauscher: Exit 1" exitCodeIs 1
    assertThat "fremder Lauscher: als fremd gemeldet" outputContains "anderen Benutzer"
    assertThat "fremder Lauscher: nicht als beendet gemeldet" outputLacks "inzwischen beendet"
    # kill -0 scheitert bei fremden Prozessen auch, wenn sie laufen; ps sieht sie.
    assertThat "fremder Lauscher: laeuft weiter" [ -n "$(ps -o pid= -p 1)" ]
    teardownFixture
}

testPortAusConfig() {
    setupFixture
    local -r _PORT="$(freePort)"
    printf 'PORTS=(%s)\n' "${_PORT}" >"${FIXTURE}/project/.dev-ports.conf.sh"
    startListener "${FIXTURE}/project" "${_PORT}"
    runScript --kill
    assertThat "Config: Exit 0" exitCodeIs 0
    assertThat "Config: Port frei" isFree "${_PORT}"
    teardownFixture
}

# --all zeigt alle lauschenden Ports der Maschine mit Anwendung, auch ohne
# Procfile und Config, als Tabelle: eine Zeile je Port und Prozess mit PID,
# Ort und Befehl, keine eigene Zeile "PORT belegt" davor. Ports aus dem Projekt
# sind als solche erkennbar, fremde zeigen ihren Ordner. Es beendet nichts und
# nennt, wie man einen davon freigibt. Das Freigeben selbst (Zustimmung
# ausserhalb des Projekts, Probelauf) belegen testFremdesVerzeichnisBleibtUnberuehrt
# und testDryRunBeendetNichts.
testAllZeigtAlleOffenenPorts() {
    setupFixture
    local -r _OWN="$(freePort)" _FOREIGN="$(freePort)"
    startListener "${FIXTURE}/project" "${_OWN}"
    local -r _OWN_PID="${STARTED_PID}"
    startListener "${FIXTURE}/other" "${_FOREIGN}"
    local -r _FOREIGN_PID="${STARTED_PID}"
    # Ein Home, dessen Name der Anfang des fremden Ordners ist ("oth" vor
    # "other"): Nur das Home selbst und Ordner darin werden zu "~".
    HOME="$(cd "${FIXTURE}" && pwd -P)/oth" runScript --all
    assertThat "--all: Exit 0 ohne Procfile und Config" exitCodeIs 0
    assertThat "--all: Kopfzeile nennt die Spalten" outputContains "PORT"
    assertThat "--all: keine eigene Zeile \"belegt\"" outputLacks "belegt"
    assertThat "--all: Projekt-Port in einer Zeile mit Ort" \
        portRowContains "${_OWN}" "${_OWN_PID}" "im Projekt"
    assertThat "--all: Projekt-Port in einer Zeile mit Befehl" \
        portRowContains "${_OWN}" "${_OWN_PID}" "http.server"
    assertThat "--all: fremder Port in einer Zeile mit seinem Ordner" \
        portRowContains "${_FOREIGN}" "${_FOREIGN_PID}" "/other"
    assertThat "--all: fremder Port nicht als Projekt markiert" \
        portRowLacks "${_FOREIGN}" "${_FOREIGN_PID}" "im Projekt"
    assertThat "--all: nennt, wie man einen Port freigibt" outputContains "--kill --port"
    assertThat "--all: beendet nichts" isAlive "${_OWN_PID}"
    assertThat "--all: beendet nichts (fremd)" isAlive "${_FOREIGN_PID}"
    teardownFixture
}

# --all am Terminal: Jede Tabellenzeile passt ins Fenster, auch wenn es nicht
# 80 Spalten breit ist, und ein langer Befehl nutzt die ganze Breite.
testAllPasstInsTerminal() {
    setupFixture
    local -r _OWN="$(freePort)"
    startListener "${FIXTURE}/project" "${_OWN}"
    local -r _OWN_PID="${STARTED_PID}"
    runScriptInTerminal 60 --all
    assertThat "--all am Terminal: Exit 0" exitCodeIs 0
    assertThat "--all bei 60 Spalten: Zeilen genau so breit wie das Fenster" \
        portRowFillsTerminal "${_OWN}" "${_OWN_PID}" 60
    runScriptInTerminal 120 --all
    assertThat "--all bei 120 Spalten: Zeilen genau so breit wie das Fenster" \
        portRowFillsTerminal "${_OWN}" "${_OWN_PID}" 120
    teardownFixture
}

# --list nennt die Ports mit Namen (stdout, "NAME PORT" je Zeile, nach Port
# sortiert), --port-of NAME genau einen Port fuer ein Makefile. Namen kommen
# aus dem Prozessnamen im Procfile.dev und aus <NAME>_PORT= in der Config;
# Ports nur aus PORTS=() stehen als "-". Ohne Ports oder bei unbekanntem Namen
# bleibt stdout leer, der naechste Schritt steht auf stderr.
testListUndPortOfNennenBenanntePorts() {
    setupFixture
    local -r _ERR="${FIXTURE}/stderr"
    local _STDOUT
    callScript() {
        _STDOUT="$(cd "${FIXTURE}/project" && "${SCRIPT_UNDER_TEST}" "$@" 2>"${_ERR}")"
        EXIT_CODE=$?
        OUTPUT="stdout: ${_STDOUT}"$'\n'"stderr: $(cat "${_ERR}")"
    }
    printf '%s\n' \
        'backend: uvicorn app:app --port 8000 --reload' \
        'dashboard: npm run dev -- --port=5173' >"${FIXTURE}/project/Procfile.dev"
    callScript --list
    assertThat "--list Procfile: Exit 0" exitCodeIs 0
    assertThat "--list Procfile: Prozessname und Port je Zeile" \
        [ "${_STDOUT}" == $'dashboard 5173\nbackend 8000' ]
    assertThat "--list Procfile: stderr leer" [ ! -s "${_ERR}" ]
    callScript --port-of backend
    assertThat "--port-of Procfile: nur der Port" [ "${_STDOUT}" == "8000" ]

    printf '%s\n' 'KONTO_API_PORT=7000' 'PORTS=(9000 8000)' >"${FIXTURE}/project/.dev-ports.conf.sh"
    callScript --list
    assertThat "--list Procfile und Config: benannt, ohne Namen als -, ohne Doppelte" \
        [ "${_STDOUT}" == $'dashboard 5173\nkonto-api 7000\nbackend 8000\n- 9000' ]
    callScript --port-of konto_api
    assertThat "--port-of: Name aus der Config, _ und - gleich" [ "${_STDOUT}" == "7000" ]
    callScript --port-of nope
    assertThat "--port-of unbekannt: Exit 1" exitCodeIs 1
    assertThat "--port-of unbekannt: stdout leer" [ -z "${_STDOUT}" ]
    assertThat "--port-of unbekannt: Tipp auf --list" grep -q -- "--list" "${_ERR}"

    rm "${FIXTURE}/project/Procfile.dev"
    # shellcheck disable=SC2016  # Config-Text: wird erst beim Sourcen expandiert
    printf '%s\n' 'DASHBOARD_PORT=5173' 'BACKEND_PORT=8000' \
        'PORTS=("${DASHBOARD_PORT}" "${BACKEND_PORT}")' >"${FIXTURE}/project/.dev-ports.conf.sh"
    callScript --list
    assertThat "--list Config: Namen aus <NAME>_PORT" \
        [ "${_STDOUT}" == $'dashboard 5173\nbackend 8000' ]
    BACKEND_PORT=1234 DB_PORT=5432 callScript --port-of backend
    assertThat "--port-of Config: Wert aus der Config, nicht aus der Umgebung" \
        [ "${_STDOUT}" == "8000" ]
    DB_PORT=5432 callScript --list
    assertThat "--list: Variablen nur aus der Umgebung zaehlen nicht" \
        [ "${_STDOUT}" == $'dashboard 5173\nbackend 8000' ]

    printf 'backend: uvicorn app:app --port 8001\n' >"${FIXTURE}/project/Procfile.dev"
    callScript --port-of backend
    assertThat "Name mit zwei Ports: Exit 1" exitCodeIs 1
    assertThat "Name mit zwei Ports: gemeldet" grep -q "backend" "${_ERR}"

    rm "${FIXTURE}/project/Procfile.dev" "${FIXTURE}/project/.dev-ports.conf.sh"
    callScript --list
    assertThat "--list ohne Ports: Exit 1" exitCodeIs 1
    assertThat "--list ohne Ports: stdout leer" [ -z "${_STDOUT}" ]
    assertThat "--list ohne Ports: naechster Schritt auf stderr" grep -q -- "Procfile.dev" "${_ERR}"
    unset -f callScript
    teardownFixture
}

runAll() {
    echo
    echo -e "${CYAN}▶ ${APPNAME}${NC}"
    testOhneArgumentKommtHilfe
    testOhneConfigKommtTipp
    testPortsOhneConfigAusProcfileUndVite
    testViteConfigAusDemAufruf
    testExampleGibtEsNichtMehr
    testPortAusProcfileOhneConfig
    testProcfileUndConfigZusammen
    testShowNenntFreienUndBelegtenPort
    testKillBeendetLauscherSamtKind
    testCheckMeldetBelegtenPort
    testWorktreeProzessBleibtUnberuehrt
    testDryRunBeendetNichts
    testFremdesVerzeichnisBleibtUnberuehrt
    testSigtermIgnoriertFolgtSigkill
    testOvermindResteDesProjektsWerdenBeendet
    testVerwaisteOvermindSocketWirdEntfernt
    testLebenderOvermindSocketBleibt
    testMehrfachaufrufNacheinander
    testMehrfachaufrufGleichzeitig
    testBeendeterLauscherIstKeinFremderBenutzer
    testPortAusConfig
    testListUndPortOfNennenBenanntePorts
    testAllZeigtAlleOffenenPorts
    testAllPasstInsTerminal

    echo
    if [[ ${TESTS_FAILED} -eq 0 ]]; then
        echo -e "  ${GREEN}${TESTS_RUN} Tests, alle gruen${NC}"
        echo
        return 0
    fi
    echo -e "  ${RED}${TESTS_FAILED} von ${TESTS_RUN} Tests fehlgeschlagen${NC}"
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
