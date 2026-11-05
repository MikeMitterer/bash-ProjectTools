#!/usr/bin/env bash
#------------------------------------------------------------------------------
# release.sh — Release auf dem Release-Branch: Version heben, taggen,
# CHANGELOG.md committen und die Stufe davor vorspulen, alles nur lokal
#
# Mit dem agent-lessons-Board laufen Tickets ueber develop (Review) nach master
# (Abnahme, Fast-Forward). Ein Release-Tag muss deshalb auf master liegen: Ein
# Tag auf einem Ticket-Branch liegt neben der First-Parent-Historie, und
# changelog laesst das Release aus. Der Changelog-Commit auf master blockiert
# danach das naechste Fast-Forward von develop; deshalb spult release die
# Stufe auf den Release-Branch vor.
#
# Vor jeder Aenderung wird geprueft: HEAD steht auf dem Release-Branch, die
# Stufe ist nicht weiter, und die BashLib taggt nur lokal (ab v0.3.0). Bump und
# Tag kommen aus semVerBump (BashLib), CHANGELOG.md aus changelog --commit.
#
# Verwendung:
#   release.sh (major|minor|patch) [--message MSG] [--branch NAME] [--stage NAME]
#
# Optionen:
#   -m | --message MSG     Nachricht des annotierten Tags (Kurztext im Changelog)
#   -b | --branch NAME     Release-Branch (Default: master)
#   -s | --stage NAME      Stufe davor, wird vorgespult (Default: develop, wenn vorhanden)
#   -h | --help            Diese Hilfe anzeigen
#
# Umgebung:
#   CHANGELOG_LANGUAGE     Sprache von CHANGELOG.md (Default: en), unabhaengig von LANG
#
# Exit-Codes (eigene; Codes von semVerBump werden nie durchgereicht):
#   0 Release erstellt     3 nicht auf dem Release-Branch   6 semVerBump gescheitert
#   1 Fehler               4 Stufe ist weiter
#   2 Aufruf falsch        5 BashLib pusht beim Taggen
#------------------------------------------------------------------------------

set -euo pipefail

# Logische Pfadaufloesung beibehalten (kein pwd -P) — der Fallback muss auch
# ueber einen .libs/ProjectTools-Symlink funktionieren (.libs/BashLib daneben)
BASH_LIBS="${BASH_LIBS:-$(cd "$(dirname "$0")/../../../BashLib/src" && pwd)}"

if [[ "${__COLORS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/colors.lib.sh"; fi
if [[ "${__TOOLS_LIB__:=""}"  == "" ]]; then . "${BASH_LIBS}/tools.lib.sh";  fi

# Als pipx-Befehl setzt projecttools.cli den Befehlsnamen; Kinder erben ihn nicht.
APPNAME="${PROJECTTOOLS_APPNAME:-$(basename "$0")}"
unset PROJECTTOOLS_APPNAME
readonly APPNAME

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
readonly SCRIPT_DIR

# Als pipx-Befehl reicht projecttools.cli den eigenen Interpreter weiter; sonst
# waehlt py-run.py selbst ein passendes Python.
readonly CHANGELOG_PYTHON="${PROJECTTOOLS_PYTHON:-python3}"
unset PROJECTTOOLS_PYTHON
readonly CHANGELOG_LANGUAGE="${CHANGELOG_LANGUAGE:-en}"

readonly EXIT_ERROR=1 EXIT_USAGE=2 EXIT_BRANCH=3 EXIT_STAGE=4 EXIT_PUSHING_BASHLIB=5 EXIT_BUMP=6

usage() {
    echo
    echo "Usage: ${APPNAME} (major|minor|patch) [ options ]"
    echo
    usageLine "major | minor | patch" "Teil der Version, der steigt (SemVer)"
    usageLine "-m | --message MSG" "Nachricht des annotierten Tags (Kurztext im Changelog)"
    usageLine "-b | --branch NAME" "Release-Branch (Default: master)"
    usageLine "-s | --stage NAME" "Stufe davor, wird vorgespult (Default: develop, wenn vorhanden)"
    usageLine "-h | --help" "Diese Hilfe anzeigen"
    echo
    echo "    Prueft vor jeder Aenderung: HEAD auf dem Release-Branch, Stufe nicht weiter,"
    echo "    BashLib ab v0.3.0. Nichts wird gepusht. CHANGELOG_LANGUAGE (${CHANGELOG_LANGUAGE})"
    echo "    legt die Sprache von CHANGELOG.md fest."
    echo
    echo -e "${LIGHT_BLUE}Hints:${NC}"
    echo -e "    Neue Funktion:    ${GREEN}${APPNAME} minor --message \"Kurztext\"${NC}"
    echo -e "    Korrektur:        ${GREEN}${APPNAME} patch${NC}"
    echo -e "    Veroeffentlichen: ${GREEN}git push --follow-tags origin master develop${NC}"
    echo
}

# Fehlermeldung mit dem naechsten Schritt in eigener Zeile auf stderr, dann Ende.
#
# Params:
#   $1 - Exit-Code
#   $2 - Lage
#   $3 - Befehl fuer den naechsten Schritt (optional)
fail() {
    {
        printThemeStatus "✗" "$2" ERR
        if [[ -n "${3:-}" ]]; then
            printThemeHint "$3"
        fi
    } >&2
    exit "$1"
}

# Statuszeile eines erledigten Schritts.
#
# Params:
#   $1 - Schritt (Version, Tag, Changelog, Stufe)
#   $2 - Ergebnis
step() {
    printThemeValue "$1" "$2"
}

part=""
message=""
branch="master"
stage=""
stage_given=0

# Die Hilfe geht immer, auch mit einer alten BashLib.
if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi
for argument in "$@"; do
    case "${argument}" in
        -h|--help) usage; exit 0 ;;
    esac
done

# Ab hier braucht release BashLib ab v0.3.0: semVerBump taggt nur lokal, und
# die Ausgabe nutzt deren Theme-Helfer. Diese Meldung kommt deshalb nur mit
# Helfern aus, die es schon in v0.1.0 gibt.
if ! { source "${BASH_LIBS}/version.lib.sh" && declare -F _gitLocalTagHint; } >/dev/null 2>&1; then
    {
        printThemeStatus "✗" "Die BashLib in BASH_LIBS pusht beim Taggen (vor v0.3.0); nichts geaendert. BashLib ab v0.3.0:" ERR
        printThemeRow "BASH_LIBS=/pfad/zu/BashLib/src ${APPNAME} $*" ""
    } >&2
    exit "${EXIT_PUSHING_BASHLIB}"
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        major|minor|patch)
            [[ -z "${part}" ]] || fail "${EXIT_USAGE}" "Nur ein Teil der Version: ${part} oder $1" "${APPNAME} --help"
            part="$1"
            ;;
        -m|--message|-b|--branch|-s|--stage)
            [[ $# -ge 2 ]] || fail "${EXIT_USAGE}" "$1 braucht einen Wert" "${APPNAME} --help"
            case "$1" in
                -m|--message) message="$2" ;;
                -b|--branch)  branch="$2" ;;
                *)            stage="$2"; stage_given=1 ;;
            esac
            shift
            ;;
        *)
            fail "${EXIT_USAGE}" "Unbekannte Angabe: $1" "${APPNAME} --help"
            ;;
    esac
    shift
done

[[ -n "${part}" ]] || fail "${EXIT_USAGE}" "major, minor oder patch fehlt" "${APPNAME} --help"

# ─── Pruefungen vor jeder Aenderung ─────────────────────────────────────────

git rev-parse --git-dir >/dev/null 2>&1 || fail "${EXIT_ERROR}" "Kein Git-Repository: $(pwd)"

current="$(git symbolic-ref --short -q HEAD || echo 'detached HEAD')"
if [[ "${current}" != "${branch}" ]]; then
    fail "${EXIT_BRANCH}" "Release nur auf ${branch}, nicht auf ${current}; nach der Abnahme auf ${branch}:" \
        "git switch ${branch} && ${APPNAME} ${part}"
fi

if [[ ${stage_given} -eq 1 ]]; then
    git rev-parse -q --verify "refs/heads/${stage}" >/dev/null ||
        fail "${EXIT_ERROR}" "Stufe ${stage} gibt es nicht" "git branch --list"
elif git rev-parse -q --verify refs/heads/develop >/dev/null; then
    stage="develop"
fi
if [[ -n "${stage}" ]] && ! git merge-base --is-ancestor "refs/heads/${stage}" HEAD; then
    fail "${EXIT_STAGE}" "${stage} ist weiter als ${branch}; erst die Tickets abnehmen, offen sind:" \
        "git log --oneline ${branch}..${stage}"
fi

changelog=("${CHANGELOG_PYTHON}" "${SCRIPT_DIR}/../python/py-run.py" --run changelog)
[[ -r "${SCRIPT_DIR}/../python/py-run.py" ]] ||
    fail "${EXIT_ERROR}" "changelog nicht gefunden neben ${SCRIPT_DIR}"

# ─── Version, Tag, Changelog, Stufe ─────────────────────────────────────────

echo
errors="$(mktemp)"
trap 'command rm -f -- "${errors}"' EXIT

old="$(readProjectVersion)"
before="$(git rev-parse HEAD)"
tag="$(semVerBump "${part}" auto "" "${message}" 2>"${errors}")" || {
    # Eigener Code: semVerBump nutzt 3–5 selbst, mit anderer Bedeutung als release.
    status=$?
    cat "${errors}" >&2
    if [[ "$(git rev-parse HEAD)" == "${before}" ]]; then
        fail "${EXIT_BUMP}" "semVerBump scheiterte (Status ${status}); nichts geaendert"
    fi
    fail "${EXIT_BUMP}" "semVerBump scheiterte nach dem Version-Commit (Status ${status}); kein Tag, kein Changelog. Commit zuruecknehmen:" \
        "git reset --keep HEAD~1"
}
# Den Hinweis „liegt nur lokal“ ersetzt die Zeile Tag.
grep -v '^Hinweis: ' "${errors}" >&2 || true
step "Version" "${old} → $(readProjectVersion)"
step "Tag" "${tag##*$'\n'} (nur lokal)"

head="$(git rev-parse HEAD)"
if ! LANGUAGE="${CHANGELOG_LANGUAGE}" "${changelog[@]}" --commit >/dev/null; then
    fail "${EXIT_ERROR}" "Changelog nicht committet; das Release bleibt, nicht erneut heben:" \
        "LANGUAGE=${CHANGELOG_LANGUAGE} changelog --commit"
fi
if [[ "$(git rev-parse HEAD)" == "${head}" ]]; then
    step "Changelog" "CHANGELOG.md unveraendert"
else
    step "Changelog" "CHANGELOG.md committet"
fi

if [[ -n "${stage}" ]]; then
    previous="$(git rev-parse "refs/heads/${stage}")"
    holder="$(git worktree list --porcelain |
        awk -v ref="branch refs/heads/${stage}" '/^worktree /{ w = substr($0, 10) } $0 == ref { print w }')"
    if [[ -n "${holder}" ]]; then
        git -C "${holder}" merge -q --ff-only "${branch}" ||
            fail "${EXIT_ERROR}" "${stage} nicht vorgespult (Worktree ${holder}); Release steht:" \
                "git -C '${holder}' merge --ff-only ${branch}"
    else
        git update-ref "refs/heads/${stage}" HEAD "${previous}" ||
            fail "${EXIT_ERROR}" "${stage} nicht vorgespult; Release steht:" \
                "git branch -f ${stage} ${branch}"
    fi
    step "${stage}" "auf ${branch} vorgespult"
fi

step "Veroeffentlichen" "git push --follow-tags origin ${branch}${stage:+ ${stage}}"
echo
