#!/usr/bin/env bash
#------------------------------------------------------------------------------
# docs-check.sh — Nutzerdokumente eines Projekts gegen das Projekt pruefen
#
# Prueft README und weitere Dokumente auf tote Links und Bilder, fehlende
# Anker, nicht existierende Make-Targets, npm-Skripte und Deno-Tasks,
# unbekannte Variablen, falsche Repo-Pfade, Platzhalter und Begriffe, die das
# Projekt aus seiner Doku verbannt hat (z. B. interne IDs). So fallen veraltete
# Angaben beim Commit auf und nicht erst beim naechsten README-Lauf.
#
# Welche Dokumente geprueft werden und welche Begriffe verboten sind, steht in
# einer projektspezifischen Config im aktuellen Verzeichnis. Die Config ist ein
# sourcebares Bash-Snippet (DOCS, LINKS_ONLY, EXCLUDE, FORBIDDEN, KNOWN_VARIABLES,
# KNOWN_MAKE_TARGETS, MAX_ALERTS, REQUIRED, SCREENSHOTS, SCREENSHOTS_EXCLUDE, DEPENDS,
# DEPENDS_HINT, TRANSLATIONS, CODE_VARIABLES, INTERNAL_VARIABLES, SKILLS,
# KNOWN_SKILL_NAMES); der Name wird aus dem
# Script-Namen abgeleitet (docs-check.sh -> .docs-check.conf.sh, .conf wird
# ebenfalls akzeptiert). Die Pruefung selbst macht src/deno/docs-check.ts:
# nur lesend, nur git, kein Netz.
#
# Voraussetzung: Deno 2.
#
# Verwendung:
#   docs-check.sh [--run [DATEI|ORDNER ...]] [--verbose] [--config <datei>]
#   docs-check.sh --run --as README.md <entwurf>   # Entwurf am spaeteren Ort pruefen
#   docs-check.sh --ack [DATEI|ORDNER ...]          # Rueckstaende quittieren
#   docs-check.sh --example > .docs-check.conf.sh   # Starter-Config anlegen
#   make docs-check
#
# Optionen:
#   -r | --run       Dokumente aus der Config pruefen; mit Pfaden nur diese
#        --as PFAD   Genau eine Datei (etwa einen Entwurf ausserhalb des Repos)
#                    pruefen, als laege sie an PFAD im Projekt; nur mit --run
#   -v | --verbose   Auch fehlerfreie Dokumente, Zahlenangaben und URLs zeigen
#   -c | --config    Alternative Config-Datei (Default: ./.docs-check.conf.sh)
#   -a | --ack       Rueckstaende aus SCREENSHOTS, DEPENDS und DEPENDS_HINT
#                    quittieren: angesehen, nichts zu tun. Schreibt
#                    .docs-check.ack; ohne Pfad alle offenen
#   -e | --example   Gueltige Beispiel-Config auf stdout ausgeben (umleitbar)
#   -h | --help      Diese Hilfe anzeigen
#
# FORBIDDEN-Eintraege sind Text ("PUID") oder regulaere Ausdruecke
# ("/\bP(U|G)ID\b/i"), jeweils optional mit "|<grund>".
#
# KNOWN_MAKE_TARGETS nennt Make-Targets, die als vorhanden gelten, obwohl kein
# Makefile im Projekt sie enthaelt ("dev-up|aus MakeLib"); andere fehlende
# Targets meldet die Pruefung weiter.
#
# SKILLS nennt Aufrufe wie ".venv/bin/projecttools --skill|<grund>". Beim Lauf
# ueber das ganze Projekt startet dieses Skript jeden Aufruf im Projekt-Root und
# dazu `<befehl> --help` fuer das Paket und jeden Befehl unter "## Befehle"
# (bei `<paket> <befehl>` dessen `<paket> <befehl> --help`);
# die Deno-Pruefung bekommt nur die Ausgaben und startet selbst nichts ausser
# git und clitheme. KNOWN_SKILL_NAMES nimmt Optionen ("<befehl> --option|<grund>"),
# Namen ("<name>|<grund>") und ganze Bibliotheken ("<datei>|<grund>") mit Grund
# von dieser Pruefung aus.
#
# Exit-Code: 0 ohne Probleme, 1 bei Problemen oder Fehlern, 2 bei einem
# ungueltigen Eintrag (z. B. kaputter regulaerer Ausdruck).
#------------------------------------------------------------------------------

set -euo pipefail

# Ausgabe im Theme von clitheme: cli.lib.sh von CLITheme (printThemeStatus, printThemeValue,
# usageLine, …), ein gesetztes CLI_LIBS geht vor, sonst clilib-path (clitheme per pipx).
# BashLib braucht das Skript nicht. Fehlt CLITheme, Abbruch mit Installationsbefehl.
CLI_LIBS="${CLI_LIBS:-$(clilib-path 2>/dev/null || true)}"
if [[ ! -r "${CLI_LIBS}/cli.lib.sh" ]]; then
    printf '  ✗ CLITheme fehlt: keine cli.lib.sh unter CLI_LIBS oder clilib-path\n       %s\n' \
        "pipx install git+https://github.com/MikeMitterer/python-clitheme.git" >&2
    exit 1
fi
# shellcheck source=/dev/null  # liegt in CLITheme
if [[ "${__CLITHEME_CLI_LIB__:=""}" == "" ]]; then . "${CLI_LIBS}/cli.lib.sh"; fi

# Als pipx-Befehl setzt projecttools.cli den Befehlsnamen; Kinder erben ihn nicht.
# Er gilt nur fuer Hilfe und Tipps, die Config folgt immer dem Script-Namen.
APPNAME="${PROJECTTOOLS_APPNAME:-$(basename "$0")}"
unset PROJECTTOOLS_APPNAME
readonly APPNAME
APPNAME_WITHOUT_EXTENSION="$(basename "$0")"
APPNAME_WITHOUT_EXTENSION="${APPNAME_WITHOUT_EXTENSION%%.*}"
readonly APPNAME_WITHOUT_EXTENSION

# Die Deno-Pruefung liegt neben src/bash in src/deno, ebenso clitheme-map.ts: Es baut die
# Import-Map, die @mmit/clitheme auf das Deno-Paket der installierten clitheme-Version lenkt.
DOCS_CHECK_TS="$(cd "$(dirname "$0")/../deno" && pwd)/docs-check.ts"
CLITHEME_MAP_TS="$(dirname "${DOCS_CHECK_TS}")/clitheme-map.ts"
readonly DOCS_CHECK_TS CLITHEME_MAP_TS

# Config-Name aus Script-Namen ableiten (BashTools-Konvention). Beide Endungen
# werden unterstuetzt; Default ist .conf.sh (IDE-Highlighting), ein vorhandenes
# .conf gewinnt.
CONFIG_BASE="./.${APPNAME_WITHOUT_EXTENSION}.conf"
if [[ -f "${CONFIG_BASE}" ]]; then
    CONFIG_NAME="${CONFIG_BASE}"
else
    CONFIG_NAME="${CONFIG_BASE}.sh"
fi
readonly CONFIG_NAME
CONFIG_DISPLAY="${CONFIG_NAME#./}"
readonly CONFIG_DISPLAY

# Defaults — von der gesourcten Config ueberschrieben
DOCS=()
LINKS_ONLY=()
EXCLUDE=()
FORBIDDEN=()
KNOWN_VARIABLES=()
KNOWN_MAKE_TARGETS=()
MAX_ALERTS=""
REQUIRED=()
SCREENSHOTS=()
SCREENSHOTS_EXCLUDE=()
MAX_SCREENSHOT_AGE_DAYS=""
DEPENDS=()
DEPENDS_HINT=()
TRANSLATIONS=()
FOLLOWER_ARGS=()
CODE_VARIABLES=()
INTERNAL_VARIABLES=()
SKILLS=()
KNOWN_SKILL_NAMES=()
SKILL_ARGS=()
SKILL_ASSIGNMENTS=()
SKILL_PROGRAM=""
# Ordner fuer die Ausgaben der SKILLS-Aufrufe; beim Beenden geloescht
SKILL_DIR=""

# Zeigt die Verwendungshinweise an.
#
# Aufbau: Usage-Zeile, Optionen mit usageLine(), Hints-Sektion.
usage() {
    echo
    echo "Usage: ${APPNAME} [ options ]"
    echo
    usageLine "-r | --run [PFAD ...]" "Dokumente aus der Config pruefen; mit $(themeAccent PFAD) nur diese"
    usageLine "-a | --ack [PFAD ...]" "Rueckstaende quittieren (angesehen, nichts zu tun); ohne $(themeAccent PFAD) alle"
    usageLine "     --as PFAD       " "Einen Entwurf pruefen, als laege er schon an $(themeAccent PFAD) im Projekt (mit --run, genau eine Datei)"
    usageLine "-v | --verbose       " "Auch fehlerfreie Dokumente, Zahlenangaben und URLs zeigen"
    usageLine "-c | --config DATEI  " "Alternative Config-Datei (Default: ${CONFIG_DISPLAY})"
    usageLine "-e | --example       " "Gueltige Beispiel-Config auf stdout ausgeben (umleitbar)"
    usageLine "-h | --help          " "Diese Hilfe anzeigen"
    printThemeHeading "Hints"
    printThemeValue "Alles pruefen" "${APPNAME} --run"
    printThemeValue "Eine Datei pruefen" "${APPNAME} --run README.md"
    printThemeValue "Entwurf pruefen" "${APPNAME} --run --as README.md /pfad/zum/entwurf.md"
    printThemeValue "Screenshot quittieren" "${APPNAME} --ack docs/images/dashboard.png"
    printThemeValue "Config anlegen" "${APPNAME} --example > ${CONFIG_DISPLAY}"
    printThemeValue "Target aus Bibliothek" "KNOWN_MAKE_TARGETS=(\"dev-up|aus MakeLib\") in ${CONFIG_DISPLAY}"
    echo
}

# Gibt eine gueltige, sourcebare Beispiel-Config auf stdout aus — direkt umleitbar:
#   docs-check.sh --example > .docs-check.conf.sh
#
# Schlaegt alle versionierten README-Dateien und einen vorhandenen docs/-Ordner
# vor; datierte Entwuerfe unter docs/superpowers werden ausgeschlossen.
printConfigExample() {
    local docs=() excludes=() path

    while IFS= read -r path; do
        [[ -n "${path}" ]] && docs+=("${path}")
    done < <(git ls-files -- 'README.md' '*/README.md' 2>/dev/null \
                 | grep -v -E '(^|/)(node_modules|\.libs)/' || true)
    [[ ${#docs[@]} -eq 0 && -f README.md ]] && docs+=("README.md")
    [[ -d docs ]] && docs+=("docs")
    [[ -d docs/superpowers ]] && excludes+=("docs/superpowers")

    cat <<EOF
#!/usr/bin/env bash
# Config für docs-check.sh (ProjectTools) — wird gesourced, kein Custom-Parser.
# .sh-Endung fürs IDE-Highlighting. Format-Doku: ProjectTools/docs/tools/docs-check.md
# Anlegen/aktualisieren:  ${APPNAME} --example > ${CONFIG_DISPLAY}
# shellcheck disable=SC2034  # von docs-check.sh gesourct

# Pfadangaben in DOCS, LINKS_ONLY, EXCLUDE, REQUIRED, CODE_VARIABLES,
# SCREENSHOTS, SCREENSHOTS_EXCLUDE, DEPENDS und DEPENDS_HINT: relativ zum Projekt-Root, führendes
# "./" erlaubt. Muster wie in .gitignore:
#   *    beliebige Zeichen innerhalb eines Ordners   docs/*.md
#   **   beliebig viele Ordner                       docs/**/*.md, **/README.md
#   ?    genau ein Zeichen                           docs/v?.md
# Ordner und Muster treffen nur Dateien, die git nicht ignoriert.

# ─── Welche Dokumente geprüft werden ───────────────────────────────────────────

# Inhaltlich zu prüfende Dokumente: Datei, Ordner (alle *.md darin) oder
# Muster. Ein Muster ohne Treffer ist ein Problem.
DOCS=(
EOF
    if [[ ${#docs[@]} -gt 0 ]]; then
        printf '    "%s"\n' "${docs[@]}"
    else
        printf '    "README.md"\n'
    fi
    cat <<EOF
)

# Interne Doku, die nur auf tote Links, fehlende Bilder und Anker geprüft
# wird, nicht auf verbotene Begriffe, Befehle oder Variablen. Gedacht für
# Projektregeln und Tickets, die interne Angaben nennen dürfen.
LINKS_ONLY=(
EOF
    local internal
    for internal in AGENTS.md CLAUDE.md; do
        if git ls-files --error-unmatch -- "${internal}" >/dev/null 2>&1; then
            printf '    "%s"\n' "${internal}"
        fi
    done
    cat <<EOF
)

# Aus DOCS und LINKS_ONLY ausgenommen: Datei, Ordner samt Inhalt oder Muster (ein Muster
# darf auch einen Ordner treffen, z. B. "docs/drafts-*"). Gedacht für
# datierte Entwürfe oder Vorlagen, die verbotene Begriffe bewusst nennen.
EXCLUDE=(
EOF
    if [[ ${#excludes[@]} -gt 0 ]]; then
        printf '    "%s"\n' "${excludes[@]}"
    fi
    cat <<EOF
)

# ─── Was in den Dokumenten stehen darf ─────────────────────────────────────────

# Text, der in keinem Dokument aus DOCS stehen darf. Geprüft wird jede
# Zeile, auch in Codeblöcken; jeder Treffer ist ein Problem (Exit-Code 1).
# Die Meldung nennt Zeilen, gefundenen Text und den Grund.
#
# Ein Eintrag ist eine von zwei Formen, jeweils optional mit "|<grund>":
#
#   "<text>"             Genau dieser Text, Groß-/Kleinschreibung zählt.
#                        Trifft auch innerhalb von Wörtern: "UID" trifft
#                        "PUID".
#
#   "/<muster>/<flags>"  Regulärer Ausdruck in JavaScript-Syntax:
#                          \b        Wortgrenze: "/\bUID\b/" trifft nicht "PUID"
#                          (a|b)     Alternative: "/\bP(U|G)ID\b/"
#                          a|b       ganze Alternativen: "/PUID|nobody:users/"
#                          \d+       Ziffern: "/\b99:\d+\b/"
#                        Flags: i = Groß-/Kleinschreibung egal, u = Unicode.
#                        "|" im Muster ist erlaubt: Das Muster endet am
#                        ersten "/", dem nur Flags und dann "|" oder das
#                        Zeilenende folgen. Ein "/" im Muster wird "\/".
#                        Ein ungültiger Ausdruck bricht mit Exit-Code 2 ab.
#
# In Bash-Strings mit doppelten Anführungszeichen bleiben "\b" und "\d"
# erhalten; Dollarzeichen und Backticks brauchen einen Backslash davor.
#
# Ein Eintrag je Zusammenhang, damit jeder seinen eigenen Grund hat:
FORBIDDEN=(
    # Interne Umgebungsvariablen, in jeder Schreibweise
    # "/\bP(U|G)ID\b/i|interne Variablen, nicht in Nutzerdoku"
    # Standardnutzer als Zahl und als Name
    # "/\b99:100\b|\bnobody:users\b/i|Standard-IDs, nicht in Nutzerdoku"
)

# Optional: höchstens so viele farbige Hinweisboxen (> [!WARNING] usw.) je
# Dokument. Leer oder nicht gesetzt: keine Grenze.
MAX_ALERTS=""

# ─── Variablen zwischen Doku und Code ──────────────────────────────────────────

# Variablen, die die Doku nennen darf, obwohl sie in keiner versionierten
# Datei vorkommen, z. B. aus einer eingebundenen, nicht versionierten
# Bibliothek. Je Eintrag optional mit "|<grund>".
KNOWN_VARIABLES=(
    # "NO_COLOR|Standard der Kommandozeile, schaltet Farben ab"
)

# Make-Targets, die die Doku nennen darf, obwohl kein Makefile im Projekt sie
# enthält, z. B. aus einer eingebundenen Bibliothek außerhalb des Repos.
# Je Eintrag "TARGET" optional mit "|<grund>"; gilt in jedem Verzeichnis mit Makefile.
KNOWN_MAKE_TARGETS=(
    # "dev-up|aus MakeLib"
)

# ─── Beschreibung fuer Agenten (--skill) ───────────────────────────────────────

# Aufrufe, deren Ausgabe wie ein Dokument geprueft wird, je Eintrag
# "<aufruf>|<grund>". Der Aufruf laeuft im Projekt-Root und soll den Stand
# dieses Checkouts zeigen, etwa ".venv/bin/<paket> --skill". Dazu laeuft
# "<befehl> --help" fuer das Paket und jeden Befehl unter "## Befehle" (aus dem
# Ordner des Aufrufs, sonst aus dem PATH): Jede Option hinter einem dieser
# Befehle muss in dessen Hilfe stehen, jeder Name hinter "Wichtig:" unter
# "## Bibliotheken" von der geladenen Bibliothek definiert sein. Ein Projekt
# ohne --skill laesst die Liste leer.
SKILLS=(
    # ".venv/bin/<paket> --skill|Beschreibung fuer Agenten"
)

# Optionen und Namen, die die SKILLS-Pruefung nicht findet und die trotzdem
# stimmen; Grund ist Pflicht. "<befehl> --option|<grund>", "<name>|<grund>" oder
# "<datei>|<grund>" fuer alle Namen einer Bibliothek, die nur in ihrem
# Einsatzumfeld laedt.
KNOWN_SKILL_NAMES=(
    # "<befehl> --verbose|reicht der Befehl an ein anderes Werkzeug weiter"
)

# Optional: Code (Datei, Ordner oder Muster), dessen Umgebungsvariablen
# dokumentiert sein müssen. Jede Variable, die der Code dort ausdrücklich
# liest (process.env.X, os.environ["X"], getenv("X") u. a.), muss in einem
# Dokument aus DOCS stehen; sonst ist das ein Problem. Tests zählen nicht.
CODE_VARIABLES=(
EOF
    local code
    for code in src api backend frontend/src server; do
        if [[ -d "${code}" ]]; then
            printf '    # "%s"\n' "${code}"
        fi
    done
    cat <<EOF
)

# Vom Code gelesen, aber bewusst nicht dokumentiert, je mit "|<grund>".
INTERNAL_VARIABLES=(
)

# ─── Dateien, die es geben muss ────────────────────────────────────────────────

# Dateien, die es geben muss, je optional mit "|<grund>". Sie zählen nur,
# wenn sie versioniert und nicht leer sind; .md-Dateien brauchen mindestens
# eine Überschrift ("# Titel").
#   "LICENSE"             ohne "/": irgendwo im Projekt
#   "./README.md"         mit "/": genau dort, "./" heißt Projekt-Root
#   "./docs/**/*.md"      Muster: mindestens ein Treffer
REQUIRED=(
EOF
    # Vorgeschlagen wird nur, was versioniert ist; der Grund steht hinter "|".
    local required
    for required in \
        "README.md" \
        "docker/README.md|Container-Anleitung, Quelle der Docker-Hub-Beschreibung" \
        "LICENSE" \
        "LICENSE.md" \
        "CHANGELOG.md"; do
        if git ls-files --error-unmatch -- "${required%%|*}" >/dev/null 2>&1; then
            printf '    "%s"\n' "${required}"
        fi
    done
    cat <<EOF
)

# ─── Abhängige Dateien und Screenshots ─────────────────────────────────────────

# Abhängige Dateien müssen ihrer Basis folgen: Screenshots dem UI-Code,
# Übersetzungen und Kurzfassungen ihrem Original, erzeugte Dateien ihrer
# Quelle. Ändert sich die Basis nach der abhängigen Datei, meldet die Prüfung
# das. Maßgeblich ist der letzte Commit laut git, uncommittete Änderungen
# zählen als jetzt; Dateidatum und Tagesdatum zählen nicht.
#
# Quittieren statt sinnlos anfassen: Verlangt eine Änderung der Basis nichts
# (Tippfehler im README, Codeänderung ohne sichtbare Folge), die Meldung aus
# SCREENSHOTS, DEPENDS oder DEPENDS_HINT nach dem Prüfen quittieren:
#
#   ${APPNAME} --ack docs/images/dashboard.png
#   ${APPNAME} --ack docs/images   # ganzer Ordner
#   ${APPNAME} --ack               # alle offenen
#
# Das schreibt je Paar den letzten Commit der Basis nach .docs-check.ack; die
# Datei mitcommitten. Die Quittung gilt, bis die Basis einen neueren Commit
# hat, dann kommt die Meldung zurück. Nicht quittieren lassen sich Einträge mit
# Frist 0 (neu erzeugen) und uncommittete Basen (erst committen).

# Optional: Screenshots und der UI-Code, den sie zeigen, je
# "<ui-code>|<bilder>|<grund>". UI-Code: Datei, Ordner oder Muster, mehrere
# mit Komma; Bilder: Datei, Ordner oder Muster (ohne von git ignorierte).
# Hat sich der UI-Code nach einem Bild geändert, erscheint ein Hinweis; die
# Prüfung scheitert daran nicht.
SCREENSHOTS=(
EOF
    if [[ -d docs/images ]]; then
        local ui
        for ui in src frontend/src dashboard/src web app/templates; do
            if [[ -d "${ui}" ]]; then
                printf '    # "%s|docs/images|Oberfläche"\n' "${ui}"
            fi
        done
    fi
    cat <<EOF
)

# Optional: Bilder aus SCREENSHOTS, deren Alter keine Rolle spielt, etwa
# Logos, Diagramme oder Aufnahmen fremder Oberflächen: Datei, Ordner oder
# Muster wie in EXCLUDE. Sie müssen vorhanden sein, mit dem UI-Code verglichen
# werden sie nicht. Eine Ausnahme ohne Bild ist ein Problem.
SCREENSHOTS_EXCLUDE=(
    # "docs/images/logo.png"
)

# Optional: Dateien, die einer anderen bald nach deren Änderung folgen müssen,
# je "<basis>|<abhängig>|<tage>|<grund>" (z. B. Übersetzung oder erzeugte
# Vorschau). Ändert sich die Basis nach der abhängigen Datei, ist das ein
# Hinweis, nach <tage> Tagen ein Problem; 0 heißt: im selben Commit. Die Basis
# darf ein Ordner, ein Muster oder eine Liste mit Komma sein.
DEPENDS=(
    # "README.md|README.de.md|3|deutsche Fassung"
)

# Gleiches Format, auch überfällig nur ein Hinweis: für Basen, die sich oft
# ändern, ohne dass die abhängige Datei etwas nachziehen muss.
DEPENDS_HINT=(
)

# Optional: Sprachfassungen mit derselben Gliederung, je
# "<original>|<übersetzung>|<grund>". Verglichen werden die Überschriften und
# je Abschnitt Linkziele, Bilder, Inline-Code, Codeblöcke (Mermaid nur als
# Anzahl), Hinweisboxen und Absätze. Fehlt in einer Fassung ein Teil, ist das
# ein Problem. Den übersetzten Text selbst prüft das nicht.
TRANSLATIONS=(
EOF
    if [[ -f README.de.md ]]; then
        printf '    "README.md|README.de.md|deutsche Fassung"\n'
    fi
    cat <<EOF
)
EOF
}

# Laedt die Config, falls vorhanden.
#
# Returns:
#   0 - Config geladen, DOCS, LINKS_ONLY oder REQUIRED gesetzt
#   1 - Config fehlt
#   2 - Config ohne DOCS-, LINKS_ONLY-, REQUIRED- und SKILLS-Eintraege
loadConfig() {
    local config_file="$1"

    [[ -f "${config_file}" ]] || return 1

    # shellcheck source=/dev/null
    . "${config_file}"

    [[ ${#DOCS[@]} -gt 0 || ${#LINKS_ONLY[@]} -gt 0 || ${#REQUIRED[@]} -gt 0 || ${#SKILLS[@]} -gt 0 ]] ||
        return 2
}

# Sammelt SCREENSHOTS, SCREENSHOTS_EXCLUDE, DEPENDS und DEPENDS_HINT als
# Argumente fuer die Deno-Pruefung in FOLLOWER_ARGS: die Dateien, die einer
# Basis folgen muessen, und die Bilder ohne Alterspruefung.
collectFollowerArgs() {
    local entry
    FOLLOWER_ARGS=()
    for entry in "${SCREENSHOTS[@]+"${SCREENSHOTS[@]}"}"; do
        FOLLOWER_ARGS+=(--screenshot "${entry}")
    done
    for entry in "${SCREENSHOTS_EXCLUDE[@]+"${SCREENSHOTS_EXCLUDE[@]}"}"; do
        FOLLOWER_ARGS+=(--screenshot-exclude "${entry}")
    done
    for entry in "${DEPENDS[@]+"${DEPENDS[@]}"}"; do
        FOLLOWER_ARGS+=(--depends "${entry}")
    done
    for entry in "${DEPENDS_HINT[@]+"${DEPENDS_HINT[@]}"}"; do
        FOLLOWER_ARGS+=(--depends-hint "${entry}")
    done
}

# Zerlegt einen SKILLS-Aufruf in vorangestellte Zuweisungen (PYTHONPATH=src)
# und das Programm: SKILL_ASSIGNMENTS und SKILL_PROGRAM. Die Zuweisungen gelten
# auch fuer die --help-Aufrufe und das Laden der Bibliotheken, damit alle
# denselben Stand zeigen wie --skill. Ein Aufruf ist ein einfacher Befehl in
# Bash-Schreibweise; Bash zerlegt ihn in einer Subshell selbst, so gelten
# Anfuehrungszeichen und Variablen wie beim Aufruf mit bash -c.
#
# Params:
#   $1 - Aufruf aus SKILLS
splitSkillCall() {
    local words=() word
    # Gleiche Auswertung wie bash -c "<aufruf>"; die Config ist ohnehin Bash-Code.
    mapfile -d '' -t words < <(eval "printf '%s\\0' $1")
    SKILL_ASSIGNMENTS=()
    SKILL_PROGRAM=""
    for word in "${words[@]+"${words[@]}"}"; do
        if [[ -z "${SKILL_PROGRAM}" && "${word}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
            SKILL_ASSIGNMENTS+=("${word}")
            continue
        fi
        SKILL_PROGRAM="${word}"
        break
    done
}

# Gibt den Pfad aus, unter dem ein Befehl eines SKILLS-Aufrufs laeuft: neben
# dem Programm des Aufrufs (SKILL_PROGRAM), wenn es dort liegt (Stand des
# Checkouts), sonst den Namen fuer den PATH.
#
# Params:
#   $1 - Befehl
skillCommand() {
    local -r name="$1"
    if [[ "${SKILL_PROGRAM}" == */* && -x "${SKILL_PROGRAM%/*}/${name}" ]]; then
        printf '%s\n' "${SKILL_PROGRAM%/*}/${name}"
    else
        printf '%s\n' "${name}"
    fi
}

# Prueft, ob KNOWN_SKILL_NAMES eine Bibliothek als Ganzes ausnimmt
# ("<datei>|<grund>", Grund nicht leer). Eine solche Bibliothek laedt
# checkSkillLibraries gar nicht.
#
# Params:
#   $1 - Dateiname der Bibliothek
skillLibraryExempt() {
    local entry key reason
    for entry in "${KNOWN_SKILL_NAMES[@]+"${KNOWN_SKILL_NAMES[@]}"}"; do
        [[ "${entry}" == *"|"* ]] || continue
        key="${entry%%|*}"
        reason="${entry#*|}"
        [[ "${key//[[:space:]]/}" == "$1" && -n "${reason//[[:space:]]/}" ]] && return 0
    done
    return 1
}

# Prueft die Namen einer Python-Bibliothek ("- `<modul>` (Python): …"): importiert
# das Modul mit dem Python des Aufrufs (neben SKILL_PROGRAM, sonst python3 aus
# dem PATH) und den Zuweisungen aus SKILLS (etwa PYTHONPATH), im Projekt-Root.
# Ausgabe je Name: Name und ok|missing; scheitert der Import, nichts (noload).
#
# Params:
#   $1 - Modul
#   $@ - Namen hinter "Wichtig:"
checkPythonNames() {
    local -r module="$1"
    shift
    local python="python3"
    [[ "${SKILL_PROGRAM}" == */* && -x "${SKILL_PROGRAM%/*}/python" ]] && python="${SKILL_PROGRAM%/*}/python"
    [[ "${module}" =~ ^[A-Za-z_][A-Za-z0-9_.]*$ ]] || return 0
    env -u BASH_ENV -u ENV ${SKILL_ASSIGNMENTS[@]+"${SKILL_ASSIGNMENTS[@]}"} "${python}" -c '
import importlib, sys
try:
    module = importlib.import_module(sys.argv[1])
except BaseException:
    sys.exit(0)
for name in sys.argv[2:]:
    print(name, "ok" if hasattr(module, name.removesuffix("()")) else "missing", sep="\t")
' "${module}" "$@" </dev/null 2>/dev/null || true
}

# Prueft die Namen unter "## Bibliotheken" einer --skill-Ausgabe an der
# Implementierung: Je Zeile "- `<datei>`: … Wichtig: `<name>`, …" wird die
# Datei (versioniert im geprueften Stand gesucht, ueber ihren absoluten Pfad,
# nie ueber den PATH) in einer eigenen Bash ohne BASH_ENV/ENV geladen, dann
# fragt declare -F/-p, ob Funktion oder Variable danach existieren. Text in
# Kommentaren oder in Beispielen des Programms, das die Ausgabe erzeugt,
# zaehlt so nicht. Beendet sich die Bibliothek beim Laden (exit, etwa weil
# eine Voraussetzung fehlt), bleibt sie beendet: Ihre Namen sind ungeprueft
# (noload); Voraussetzungen gibt das Projekt als Zuweisung im SKILLS-Aufruf mit.
# Nicht geladen werden: eine Bibliothek, die KNOWN_SKILL_NAMES als Ganzes
# ausnimmt (known), und eine Datei, die als Link versioniert ist oder deren
# physischer Pfad nicht genau der versionierte ist (link). Eine Zeile
# "- `<modul>` (Python): …" prueft checkPythonNames ueber den Import des Moduls.
# Englische Ausgaben (Paket ohne passende Uebersetzung) zaehlen gleich:
# "## Libraries" und "Important:".
# Ausgabe je Name: Zeile, Datei, Name und ok|missing|nofile|noload|known|link.
#
# Params:
#   $1 - Ausgabe (output.md)
checkSkillLibraries() {
    local -r output="$1"
    local line_no=0 section="" line lib file lib_dir names=() name state result root abs mode marker
    while IFS= read -r line; do
        line_no=$((line_no + 1))
        if [[ "${line}" == "## "* ]]; then
            section="${line#\#\# }"
            continue
        fi
        [[ "${section}" == "Bibliotheken" || "${section}" == "Libraries" ]] || continue
        if [[ "${line}" == "- \`"*"Wichtig:"* ]]; then
            marker="Wichtig:"
        elif [[ "${line}" == "- \`"*"Important:"* ]]; then
            marker="Important:"
        else
            continue
        fi
        lib="${line#- \`}"
        lib="${lib%%\`*}"
        # shellcheck disable=SC2016  # Backticks sind Markdown im Muster
        mapfile -t names < <(grep -oE '`[^`]+`' <<<"${line#*"${marker}"}" | tr -d '`')
        state=""
        file=""
        root="$(pwd -P)"
        if skillLibraryExempt "${lib}"; then
            state="known"
        elif [[ "${line}" == "- \`${lib}\` (Python)"* ]]; then
            result="$(checkPythonNames "${lib}" "${names[@]+"${names[@]}"}")"
            for name in "${names[@]+"${names[@]}"}"; do
                state="$(awk -F '\t' -v n="${name}" '$1 == n { print $2; exit }' <<<"${result}")"
                printf '%s\t%s\t%s\t%s\n' "${line_no}" "${lib}" "${name}" "${state:-noload}"
            done
            continue
        else
            file="$(git ls-files -- "${lib}" "*/${lib}" 2>/dev/null | head -n 1)"
            [[ -n "${file}" ]] || state="nofile"
        fi
        if [[ -z "${state}" ]]; then
            # Nur genau die versionierte Datei: kein versionierter Link (Modus
            # 120000), kein Link im Arbeitsbaum, und ihr physischer Pfad ist genau
            # der versionierte (kein verlinktes Elternverzeichnis, das auf eine
            # andere Datei innerhalb oder ausserhalb des Repos umleitet)
            abs="${root}/${file}"
            mode="$(git ls-files -s -- "${file}" 2>/dev/null | awk '{ print $1; exit }')"
            if [[ "${mode}" == 120000 || -L "${abs}" || ! -f "${abs}" ||
                "$(cd "${abs%/*}" 2>/dev/null && pwd -P)/${abs##*/}" != "${abs}" ]]; then
                state="link"
            fi
        fi
        if [[ -n "${state}" ]]; then
            for name in "${names[@]+"${names[@]}"}"; do
                printf '%s\t%s\t%s\t%s\n' "${line_no}" "${lib}" "${name}" "${state}"
            done
            continue
        fi
        # Eine Bibliothek bindet ihre Nachbarn ueber BASH_LIBS ein (BashLib).
        lib_dir="."
        [[ "${file}" == */* ]] && lib_dir="${file%/*}"
        # Endet die innere Bash beim Laden, fehlt fuer ihre Namen ein Ergebnis:
        # Sie gelten als nicht ladbar (noload).
        # shellcheck disable=SC2016  # $1/$n wertet die innere Bash aus
        result="$(env -u BASH_ENV -u ENV ${SKILL_ASSIGNMENTS[@]+"${SKILL_ASSIGNMENTS[@]}"} \
            BASH_LIBS="$(cd "${lib_dir}" && pwd -P)" \
            bash -c 'set +eu; . "$1" >/dev/null 2>&1 </dev/null; shift
                for n in "$@"; do
                    if declare -F "${n%()}" >/dev/null || declare -p "${n%()}" >/dev/null 2>&1; then
                        printf "%s\tok\n" "${n}"
                    else
                        printf "%s\tmissing\n" "${n}"
                    fi
                done' _ "${abs}" "${names[@]+"${names[@]}"}" </dev/null 2>/dev/null)" || true
        for name in "${names[@]+"${names[@]}"}"; do
            state="$(awk -F '\t' -v n="${name}" '$1 == n { print $2; exit }' <<<"${result}")"
            printf '%s\t%s\t%s\t%s\n' "${line_no}" "${lib}" "${name}" "${state:-noload}"
        done
    done < "${output}"
}

# Startet jeden Aufruf aus SKILLS im Projekt-Root und legt je Aufruf einen
# Ordner fuer die Deno-Pruefung an: call, reason, exit und output.md (stdout),
# dazu help/<befehl>.txt und help/<befehl>.exit fuer `<befehl> --help` des
# Pakets (Ueberschrift "# <paket>") und jedes Befehls unter "## Befehle", bei
# `<paket> <befehl>` unter diesem Namen mit Leerzeichen, und names.tsv mit dem
# Ergebnis von checkSkillLibraries.
# Die Ordner landen als --skill-dir in SKILL_ARGS.
collectSkillArgs() {
    SKILL_ARGS=()
    [[ ${#SKILLS[@]} -gt 0 ]] || return 0
    SKILL_DIR="$(mktemp -d "${TMPDIR:-/tmp}/docs-check-skills.XXXXXX")"
    local entry call index=0 dir name rc package words=()
    for entry in "${SKILLS[@]}"; do
        index=$((index + 1))
        dir="${SKILL_DIR}/${index}"
        mkdir -p "${dir}/help"
        call="${entry%%|*}"
        printf '%s' "${call}" > "${dir}/call"
        [[ "${entry}" == *"|"* ]] && printf '%s' "${entry#*|}" > "${dir}/reason"
        rc=0
        bash -c "${call}" > "${dir}/output.md" 2>/dev/null </dev/null || rc=$?
        printf '%s' "${rc}" > "${dir}/exit"
        [[ ${rc} -eq 0 ]] || { SKILL_ARGS+=(--skill-dir "${dir}"); continue; }
        splitSkillCall "${call}"
        # Paketname aus der ersten Ueberschrift, Befehle als `name` am Anfang
        # der Listenzeilen unter "## Befehle" (englisch "## Commands", Format im
        # tools-Skill): ein Wort
        # (eigener Befehl) oder `<paket> <befehl> …` (Unterbefehl des Pakets, etwa
        # `devtools status` oder `sub cfg set`), dann `<paket> <befehl> … --help`.
        package="$(sed -nE '/^# /{s/^# +([^[:space:]]+).*/\1/p;q;}' "${dir}/output.md")"
        while IFS= read -r name; do
            [[ -n "${name}" && ! -e "${dir}/help/${name}.exit" ]] || continue
            if [[ "${name}" =~ ^[A-Za-z0-9._-]+$ ]]; then
                words=("$(skillCommand "${name}")")
            elif [[ "${name}" =~ ^[A-Za-z0-9._-]+(\ [A-Za-z0-9._-]+)+$ && "${name%% *}" == "${package}" ]]; then
                read -ra words <<<"${name}"
                words=("$(skillCommand "${package}")" "${words[@]:1}")
            else
                continue
            fi
            rc=0
            env ${SKILL_ASSIGNMENTS[@]+"${SKILL_ASSIGNMENTS[@]}"} "${words[@]}" --help \
                > "${dir}/help/${name}.txt" 2>&1 </dev/null || rc=$?
            printf '%s' "${rc}" > "${dir}/help/${name}.exit"
        done < <(
            printf '%s\n' "${package}"
            # shellcheck disable=SC2016  # Backticks sind Markdown im Muster
            sed -nE '/^## (Befehle|Commands)/,/^## /s/^- `([^`]+)`.*/\1/p' "${dir}/output.md"
        )
        checkSkillLibraries "${dir}/output.md" > "${dir}/names.tsv"
        SKILL_ARGS+=(--skill-dir "${dir}")
    done
}

# Quittiert Rueckstaende aus SCREENSHOTS, DEPENDS und DEPENDS_HINT. Die
# Deno-Pruefung darf dafuer nur .docs-check.ack im Projekt-Root schreiben.
#
# Params:
#   $@ - abhaengige Dateien oder Ordner; ohne Angabe alle offenen
runAck() {
    collectFollowerArgs
    local args=(--root . "${FOLLOWER_ARGS[@]+"${FOLLOWER_ARGS[@]}"}") path
    if [[ $# -eq 0 ]]; then
        args+=(--ack-all)
    fi
    for path in "$@"; do
        args+=(--ack "${path}")
    done
    # Aufgeloester Pfad: Die Pruefung arbeitet mit dem echten Projekt-Root.
    deno run --quiet --import-map="${CLITHEME_MAP}" --allow-read --allow-run=git,clitheme --allow-env=TERM \
        --allow-write="$(pwd -P)/.docs-check.ack" "${DOCS_CHECK_TS}" "${args[@]}"
}

# Startet die Deno-Pruefung mit EXCLUDE, FORBIDDEN, KNOWN_VARIABLES,
# KNOWN_MAKE_TARGETS, KNOWN_SKILL_NAMES und MAX_ALERTS aus der Config; beim Lauf ueber das
# ganze Projekt auch mit REQUIRED, LINKS_ONLY, SCREENSHOTS, DEPENDS, TRANSLATIONS,
# CODE_VARIABLES und den Ausgaben der SKILLS-Aufrufe.
#
# Params:
#   $1    - "true" fuer ausfuehrliche Ausgabe
#   $2    - Name der geladenen Config fuer die Kopfzeile, leer ohne Config
#   $3    - "true", um REQUIRED, LINKS_ONLY, SCREENSHOTS, DEPENDS, TRANSLATIONS und
#           CODE_VARIABLES zu pruefen
#   $4    - spaeterer Ort im Projekt fuer genau eine Datei (--as), sonst leer
#   $5... - zu pruefende Dateien oder Ordner
runCheck() {
    local verbose="$1"
    local config_name="$2"
    local with_required="$3"
    local placement="$4"
    shift 4

    local args=(--root .) entry
    [[ -n "${config_name}" ]] && args+=(--config-name "${config_name}")
    for entry in "${EXCLUDE[@]+"${EXCLUDE[@]}"}"; do
        args+=(--exclude "${entry}")
    done
    for entry in "${FORBIDDEN[@]+"${FORBIDDEN[@]}"}"; do
        args+=(--forbid "${entry}")
    done
    for entry in "${KNOWN_VARIABLES[@]+"${KNOWN_VARIABLES[@]}"}"; do
        args+=(--known-variable "${entry}")
    done
    for entry in "${KNOWN_MAKE_TARGETS[@]+"${KNOWN_MAKE_TARGETS[@]}"}"; do
        args+=(--known-make-target "${entry}")
    done
    for entry in "${KNOWN_SKILL_NAMES[@]+"${KNOWN_SKILL_NAMES[@]}"}"; do
        args+=(--known-skill-name "${entry}")
    done
    [[ -n "${MAX_ALERTS}" ]] && args+=(--max-alerts "${MAX_ALERTS}")
    if [[ "${with_required}" == "true" ]]; then
        for entry in "${REQUIRED[@]+"${REQUIRED[@]}"}"; do
            args+=(--require "${entry}")
        done
        for entry in "${LINKS_ONLY[@]+"${LINKS_ONLY[@]}"}"; do
            args+=(--links-only "${entry}")
        done
        collectFollowerArgs
        args+=("${FOLLOWER_ARGS[@]+"${FOLLOWER_ARGS[@]}"}")
        for entry in "${TRANSLATIONS[@]+"${TRANSLATIONS[@]}"}"; do
            args+=(--translation "${entry}")
        done
        for entry in "${CODE_VARIABLES[@]+"${CODE_VARIABLES[@]}"}"; do
            args+=(--code-variables "${entry}")
        done
        for entry in "${INTERNAL_VARIABLES[@]+"${INTERNAL_VARIABLES[@]}"}"; do
            args+=(--internal-variable "${entry}")
        done
        collectSkillArgs
        args+=("${SKILL_ARGS[@]+"${SKILL_ARGS[@]}"}")
    fi
    [[ "${verbose}" == "true" ]] && args+=(--verbose)
    [[ -n "${placement}" ]] && args+=(--as "${placement}")

    deno run --quiet --import-map="${CLITHEME_MAP}" --allow-read --allow-run=git,clitheme --allow-env=TERM \
        "${DOCS_CHECK_TS}" "${args[@]}" "$@"
}

# ─── Entry Point ──────────────────────────────────────────────────────────────

trap '[[ -n "${SKILL_DIR}" ]] && command rm -rf -- "${SKILL_DIR}"' EXIT

# Kein Argument → Help anzeigen
if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi

config_file="${CONFIG_NAME}"
action=""
verbose="false"
placement=""
paths=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -r|--run)
            action="run"
            # Folgende Argumente ohne fuehrenden Bindestrich sind Pfade.
            while [[ $# -gt 1 && "$2" != -* ]]; do
                paths+=("$2")
                shift
            done
            ;;
        -a|--ack)
            action="ack"
            while [[ $# -gt 1 && "$2" != -* ]]; do
                paths+=("$2")
                shift
            done
            ;;
        --as)
            if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
                printThemeStatus "✗" "--as braucht den Ort im Projekt, etwa --as README.md" ERR >&2
                exit 1
            fi
            placement="$2"
            shift
            ;;
        -v|--verbose)
            verbose="true"
            ;;
        -c|--config)
            if [[ $# -lt 2 ]]; then
                printThemeStatus "✗" "--config braucht einen Dateinamen" ERR >&2
                exit 1
            fi
            config_file="$2"
            shift
            ;;
        -e|--example)
            printConfigExample
            exit 0
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*|"")
            printThemeStatus "✗" "Unbekannte Option: $1" ERR >&2
            usage
            exit 1
            ;;
        *)
            # Pfad hinter einer weiteren Option, etwa --run --as README.md entwurf.md;
            # mit --as prueft erst die Bedingung nach der Schleife, ob --run fehlt.
            if [[ "${action}" != "run" && "${action}" != "ack" && -z "${placement}" ]]; then
                printThemeStatus "✗" "Unbekannte Option: $1" ERR >&2
                usage
                exit 1
            fi
            paths+=("$1")
            ;;
    esac
    shift
done

# --as prueft genau eine Datei am spaeteren Ort; die Deno-Pruefung verlangt das ebenso,
# hier mit einer Meldung ohne ihre interne Aufrufzeile.
if [[ -n "${placement}" && ( "${action}" != "run" || ${#paths[@]} -ne 1 ) ]]; then
    printThemeStatus "✗" "--as braucht genau eine Datei hinter --run, etwa: ${APPNAME} --run --as README.md entwurf.md" ERR >&2
    exit 1
fi

if [[ "${action}" != "run" && "${action}" != "ack" ]]; then
    usage
    exit 0
fi


if ! command -v deno >/dev/null 2>&1; then
    {
        printThemeStatus "✗" "Deno nicht gefunden; ProjectTools mit pipx bringt deno mit:" ERR
        printThemeHint "pipx reinstall mmit-projecttools"
        printThemeHint "Sonst Deno 2 installieren: https://docs.deno.com/runtime/"
    } >&2
    exit 1
fi

# Ausgabe ueber das Deno-Paket von clitheme; export --deno gibt es ab clitheme 0.14.0.
# Den Installationsbefehl nennt cli.lib.sh (THEME_CLITHEME_INSTALL).
if ! CLITHEME_MAP="$(deno run --quiet --allow-run=clitheme "${CLITHEME_MAP_TS}")"; then
    {
        printThemeStatus "✗" "clitheme ab 0.14.0 fehlt (clitheme export --deno); installieren oder aktualisieren:" ERR
        printThemeHint "${THEME_CLITHEME_INSTALL}"
        printThemeHint "pipx upgrade mmit-clitheme"
    } >&2
    exit 1
fi
readonly CLITHEME_MAP

_RC=0
loadConfig "${config_file}" || _RC=$?

# Das Alter der Screenshots gegen das Tagesdatum gibt es nicht mehr.
if [[ -n "${MAX_SCREENSHOT_AGE_DAYS}" ]]; then
    {
        printThemeStatus "✗" "MAX_SCREENSHOT_AGE_DAYS entfaellt; Screenshots werden mit dem UI-Code verglichen, den sie zeigen:" ERR
        printThemeHint "SCREENSHOTS=(\"<ui-code>|<bilder>|<grund>\")"
    } >&2
    exit 2
fi

if [[ "${action}" == "ack" ]]; then
    if [[ ${_RC} -eq 1 ]]; then
        printThemeStatus "✗" "Config '${config_file}' nicht gefunden." ERR >&2
        exit 1
    fi
    runAck "${paths[@]+"${paths[@]}"}"
    exit $?
fi

# Mit Pfaden genuegt eine fehlende Config: Dann gibt es nur keine verbotenen
# Begriffe und Ausnahmen. Pflichtdateien, Nur-Link-Dokumente, Screenshots und
# Code-Variablen gehoeren zum ganzen Projekt und werden nur ohne Pfade geprueft.
with_required="false"
if [[ ${#paths[@]} -eq 0 ]]; then
    if [[ ${_RC} -ne 0 ]]; then
        {
            if [[ ${_RC} -eq 1 ]]; then
                printThemeStatus "✗" "Config '${config_file}' nicht gefunden; Vorlage anlegen:" ERR
            else
                printThemeStatus "✗" "Config '${config_file}' ohne DOCS-, LINKS_ONLY-, REQUIRED- und SKILLS-Eintraege; Vorlage anlegen:" ERR
            fi
            printThemeHint "${APPNAME} --example > ${CONFIG_DISPLAY}"
        } >&2
        exit 1
    fi
    paths=("${DOCS[@]+"${DOCS[@]}"}")
    with_required="true"
fi

# Die Kopfzeile nennt die Config nur, wenn sie gelesen wurde.
loaded_config=""
[[ ${_RC} -ne 1 ]] && loaded_config="${config_file#./}"

runCheck "${verbose}" "${loaded_config}" "${with_required}" "${placement}" "${paths[@]+"${paths[@]}"}"
