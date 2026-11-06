#!/usr/bin/env bash
#------------------------------------------------------------------------------
# version-bump.sh — Version auf dem Release-Branch heben und lokal taggen;
# mit --fast-forward danach die Stufe davor auf den Release-Branch vorspulen
#
# Mit dem agent-lessons-Board laufen Tickets ueber develop (Review) nach master
# (Abnahme, Fast-Forward). Ein Release-Tag muss deshalb auf master liegen: Ein
# Tag auf einem Ticket-Branch liegt neben der First-Parent-Historie, und
# changelog laesst das Release aus. Jeder Commit auf master nach dem Tag (etwa
# changelog --commit) blockiert das naechste Fast-Forward von develop; deshalb
# ist das Vorspulen ein eigener Aufruf, der zuletzt laeuft. CHANGELOG.md
# schreibt version-bump nicht; das erledigt make tag-* zwischen beiden Aufrufen:
#
#   version-bump minor --message "Kurztext"
#   changelog --commit
#   version-bump --fast-forward
#
# Vor jeder Aenderung wird geprueft: HEAD steht auf dem Release-Branch, die
# Stufe ist nicht weiter, und die BashLib taggt nur lokal (ab v0.3.0). Bump und
# Tag kommen aus semVerBump (BashLib).
#
# Verwendung:
#   version-bump.sh (major|minor|patch) [--message MSG] [--branch NAME] [--stage NAME]
#   version-bump.sh --fast-forward [--branch NAME] [--stage NAME]
#
# Optionen:
#   -m | --message MSG     Nachricht des annotierten Tags (Kurztext im Changelog)
#   -f | --fast-forward    Nur die Stufe auf den Release-Branch vorspulen
#   -b | --branch NAME     Release-Branch (Default: master)
#   -s | --stage NAME      Stufe davor (Default: develop, wenn vorhanden)
#   -h | --help            Diese Hilfe anzeigen
#
# Exit-Codes (eigene; Codes von semVerBump werden nie durchgereicht):
#   0 erledigt             3 nicht auf dem Release-Branch   6 semVerBump gescheitert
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

readonly EXIT_ERROR=1 EXIT_USAGE=2 EXIT_BRANCH=3 EXIT_STAGE=4 EXIT_PUSHING_BASHLIB=5 EXIT_BUMP=6

usage() {
    echo
    echo "Usage: ${APPNAME} (major|minor|patch) [ options ]"
    echo "       ${APPNAME} --fast-forward [ --branch NAME ] [ --stage NAME ]"
    echo
    usageLine "major | minor | patch" "Teil der Version, der steigt (SemVer), und lokal taggen"
    usageLine "-m | --message MSG" "Nachricht des annotierten Tags (Kurztext im Changelog)"
    usageLine "-f | --fast-forward" "Nur die Stufe auf den Release-Branch vorspulen"
    usageLine "-b | --branch NAME" "Release-Branch (Default: master)"
    usageLine "-s | --stage NAME" "Stufe davor (Default: develop, wenn vorhanden)"
    usageLine "-h | --help" "Diese Hilfe anzeigen"
    echo
    echo "    Prueft vor jeder Aenderung: HEAD auf dem Release-Branch, Stufe nicht weiter,"
    echo "    BashLib ab v0.3.0. Nichts wird gepusht. CHANGELOG.md schreibt ${APPNAME} nicht;"
    echo "    changelog --commit laeuft zwischen Bump und --fast-forward (make tag-*)."
    echo
    echo -e "${LIGHT_BLUE}Hints:${NC}"
    echo -e "    Neue Funktion:    ${GREEN}${APPNAME} minor --message \"Kurztext\"${NC}"
    echo -e "    Changelog:        ${GREEN}changelog --commit${NC}"
    echo -e "    Stufe vorspulen:  ${GREEN}${APPNAME} --fast-forward${NC}"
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
#   $1 - Schritt (Version, Tag, Stufe)
#   $2 - Ergebnis
step() {
    printThemeValue "$1" "$2"
}

part=""
message=""
message_given=0
fast_forward=0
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
        -f|--fast-forward) fast_forward=1 ;;
    esac
done

# Taggen braucht BashLib ab v0.3.0: semVerBump taggt nur lokal, und die Ausgabe
# nutzt deren Theme-Helfer. Diese Meldung kommt deshalb nur mit Helfern aus,
# die es schon in v0.1.0 gibt. --fast-forward taggt nicht.
if [[ ${fast_forward} -eq 0 ]] &&
    ! { source "${BASH_LIBS}/version.lib.sh" && declare -F _gitLocalTagHint; } >/dev/null 2>&1; then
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
        -f|--fast-forward)
            ;;
        -m|--message|-b|--branch|-s|--stage)
            [[ $# -ge 2 ]] || fail "${EXIT_USAGE}" "$1 braucht einen Wert" "${APPNAME} --help"
            case "$1" in
                -m|--message) message="$2"; message_given=1 ;;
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

if [[ ${fast_forward} -eq 1 ]]; then
    [[ -z "${part}" && ${message_given} -eq 0 ]] ||
        fail "${EXIT_USAGE}" "--fast-forward spult nur vor; major, minor, patch und --message gehoeren zum Bump" "${APPNAME} --help"
else
    [[ -n "${part}" ]] || fail "${EXIT_USAGE}" "major, minor oder patch fehlt" "${APPNAME} --help"
fi

# ─── Pruefungen vor jeder Aenderung ─────────────────────────────────────────

git rev-parse --git-dir >/dev/null 2>&1 || fail "${EXIT_ERROR}" "Kein Git-Repository: $(pwd)"

if [[ ${stage_given} -eq 1 ]]; then
    git rev-parse -q --verify "refs/heads/${stage}" >/dev/null ||
        fail "${EXIT_ERROR}" "Stufe ${stage} gibt es nicht" "git branch --list"
elif git rev-parse -q --verify refs/heads/develop >/dev/null; then
    stage="develop"
fi

# Die Stufe darf nicht weiter sein als der Release-Branch: Beim Bump bliebe
# Ungeprueftes ausserhalb des Release, beim Vorspulen gaebe es keinen Fast-Forward.
#
# Params:
#   $1 - Ref des Release-Branches (HEAD beim Bump, refs/heads/<branch> beim Vorspulen)
requireStageBehind() {
    if [[ -n "${stage}" ]] && ! git merge-base --is-ancestor "refs/heads/${stage}" "$1"; then
        fail "${EXIT_STAGE}" "${stage} ist weiter als ${branch}; erst die Tickets abnehmen, offen sind:" \
            "git log --oneline ${branch}..${stage}"
    fi
}

# ─── Stufe vorspulen ────────────────────────────────────────────────────────

if [[ ${fast_forward} -eq 1 ]]; then
    git rev-parse -q --verify "refs/heads/${branch}" >/dev/null ||
        fail "${EXIT_ERROR}" "Release-Branch ${branch} gibt es nicht" "git branch --list"
    requireStageBehind "refs/heads/${branch}"
    echo
    if [[ -z "${stage}" ]]; then
        step "Stufe" "keine Stufe, nichts vorzuspulen"
    else
        previous="$(git rev-parse "refs/heads/${stage}")"
        holder="$(git worktree list --porcelain |
            awk -v ref="branch refs/heads/${stage}" '/^worktree /{ w = substr($0, 10) } $0 == ref { print w }')"
        if [[ -n "${holder}" ]]; then
            git -C "${holder}" merge -q --ff-only "${branch}" ||
                fail "${EXIT_ERROR}" "${stage} nicht vorgespult (Worktree ${holder}); Release steht:" \
                    "git -C '${holder}' merge --ff-only ${branch}"
        else
            git update-ref "refs/heads/${stage}" "refs/heads/${branch}" "${previous}" ||
                fail "${EXIT_ERROR}" "${stage} nicht vorgespult; Release steht:" \
                    "git branch -f ${stage} ${branch}"
        fi
        step "${stage}" "auf ${branch} vorgespult"
    fi
    step "Veroeffentlichen" "git push --follow-tags origin ${branch}${stage:+ ${stage}}"
    echo
    exit 0
fi

# ─── Version und Tag ────────────────────────────────────────────────────────

current="$(git symbolic-ref --short -q HEAD || echo 'detached HEAD')"
if [[ "${current}" != "${branch}" ]]; then
    fail "${EXIT_BRANCH}" "Release nur auf ${branch}, nicht auf ${current}; nach der Abnahme auf ${branch}:" \
        "git switch ${branch} && ${APPNAME} ${part}"
fi
requireStageBehind HEAD

echo
errors="$(mktemp)"
trap 'command rm -f -- "${errors}"' EXIT

old="$(readProjectVersion)"
before="$(git rev-parse HEAD)"
tag="$(semVerBump "${part}" auto "" "${message}" 2>"${errors}")" || {
    # Eigener Code: semVerBump nutzt 3–5 selbst, mit anderer Bedeutung als version-bump.
    status=$?
    cat "${errors}" >&2
    if [[ "$(git rev-parse HEAD)" == "${before}" ]]; then
        fail "${EXIT_BUMP}" "semVerBump scheiterte (Status ${status}); nichts geaendert"
    fi
    fail "${EXIT_BUMP}" "semVerBump scheiterte nach dem Version-Commit (Status ${status}); kein Tag. Commit zuruecknehmen:" \
        "git reset --keep HEAD~1"
}
# Den Hinweis „liegt nur lokal“ ersetzt die Zeile Tag.
grep -v '^Hinweis: ' "${errors}" >&2 || true
step "Version" "${old} → $(readProjectVersion)"
step "Tag" "${tag##*$'\n'} (nur lokal)"
echo
