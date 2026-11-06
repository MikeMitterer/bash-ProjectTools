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
# Release-Branch und Stufe: Optionen vor .version-bump.conf.sh (RELEASE_BRANCH,
# STAGE_BRANCH) vor der Erkennung. Erkannt wird main oder master, je nachdem,
# welcher Branch existiert; gibt es beide, entscheidet origin/HEAD. Die Stufe
# ist develop, wenn es den Branch gibt; --stage none bzw. STAGE_BRANCH=""
# schaltet sie ab.
#
# Verwendung:
#   version-bump.sh (major|minor|patch) [--message MSG] [--branch NAME] [--stage NAME]
#   version-bump.sh --fast-forward [--branch NAME] [--stage NAME]
#   version-bump.sh --example > .version-bump.conf.sh   # Starter-Config anlegen
#
# Optionen:
#   -m | --message MSG     Nachricht des annotierten Tags (Kurztext im Changelog)
#   -f | --fast-forward    Nur die Stufe auf den Release-Branch vorspulen
#   -b | --branch NAME     Release-Branch (Default: erkannt, main oder master)
#   -s | --stage NAME      Stufe davor, none = keine (Default: develop, wenn vorhanden)
#   -c | --config FILE     Andere Config (Default: ./.version-bump.conf.sh)
#   -e | --example         Gueltige Config mit den erkannten Werten auf stdout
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
# Die Config folgt immer dem Script-Namen, nicht dem Befehlsnamen.
APPNAME_WITHOUT_EXTENSION="$(basename "$0")"
APPNAME_WITHOUT_EXTENSION="${APPNAME_WITHOUT_EXTENSION%%.*}"
readonly APPNAME_WITHOUT_EXTENSION

CONFIG_BASE="./.${APPNAME_WITHOUT_EXTENSION}.conf"
if [[ -f "${CONFIG_BASE}" ]]; then
    CONFIG_NAME="${CONFIG_BASE}"
else
    CONFIG_NAME="${CONFIG_BASE}.sh"
fi
readonly CONFIG_NAME
CONFIG_DISPLAY="${CONFIG_NAME#./}"
readonly CONFIG_DISPLAY

readonly EXIT_ERROR=1 EXIT_USAGE=2 EXIT_BRANCH=3 EXIT_STAGE=4 EXIT_PUSHING_BASHLIB=5 EXIT_BUMP=6

usage() {
    echo
    echo "Usage: ${APPNAME} (major|minor|patch) [ options ]"
    echo "       ${APPNAME} --fast-forward [ --branch NAME ] [ --stage NAME ]"
    echo
    usageLine "major | minor | patch" "Teil der Version, der steigt (SemVer), und lokal taggen"
    usageLine "-m | --message MSG" "Nachricht des annotierten Tags (Kurztext im Changelog)"
    usageLine "-f | --fast-forward" "Nur die Stufe auf den Release-Branch vorspulen"
    usageLine "-b | --branch NAME" "Release-Branch (Default: erkannt, main oder master)"
    usageLine "-s | --stage NAME" "Stufe davor, none = keine (Default: develop, wenn vorhanden)"
    usageLine "-c | --config FILE" "Andere Config (Default: ${CONFIG_DISPLAY})"
    usageLine "-e | --example" "Gueltige Config mit den erkannten Werten auf stdout"
    usageLine "-h | --help" "Diese Hilfe anzeigen"
    echo
    echo "    Prueft vor jeder Aenderung: HEAD auf dem Release-Branch, Stufe nicht weiter,"
    echo "    BashLib ab v0.3.0. Nichts wird gepusht. CHANGELOG.md schreibt ${APPNAME} nicht;"
    echo "    changelog --commit laeuft zwischen Bump und --fast-forward (make tag-*)."
    echo "    Release-Branch und Stufe: Optionen vor ${CONFIG_DISPLAY} (RELEASE_BRANCH,"
    echo "    STAGE_BRANCH) vor der Erkennung; gibt es main und master, entscheidet origin/HEAD."
    echo
    echo -e "${LIGHT_BLUE}Hints:${NC}"
    echo -e "    Config anlegen:   ${GREEN}${APPNAME} --example > ${CONFIG_DISPLAY}${NC}"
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
example=0
branch=""
branch_given=0
stage=""
stage_given=0
config_file="${CONFIG_NAME}"
config_given=0

# Die Hilfe geht immer, auch mit einer alten BashLib.
if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi
for argument in "$@"; do
    case "${argument}" in
        -h|--help) usage; exit 0 ;;
        -f|--fast-forward) fast_forward=1 ;;
        -e|--example) example=1 ;;
    esac
done

# Taggen braucht BashLib ab v0.3.0: semVerBump taggt nur lokal, und die Ausgabe
# nutzt deren Theme-Helfer. Diese Meldung kommt deshalb nur mit Helfern aus,
# die es schon in v0.1.0 gibt. --fast-forward und --example taggen nicht.
if [[ ${fast_forward} -eq 0 && ${example} -eq 0 ]] &&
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
        -f|--fast-forward|-e|--example)
            ;;
        -m|--message|-b|--branch|-s|--stage|-c|--config)
            [[ $# -ge 2 ]] || fail "${EXIT_USAGE}" "$1 braucht einen Wert" "${APPNAME} --help"
            case "$1" in
                -m|--message) message="$2"; message_given=1 ;;
                -b|--branch)  branch="$2"; branch_given=1 ;;
                -s|--stage)   stage="$2"; stage_given=1 ;;
                *)            config_file="$2"; config_given=1 ;;
            esac
            shift
            ;;
        *)
            fail "${EXIT_USAGE}" "Unbekannte Angabe: $1" "${APPNAME} --help"
            ;;
    esac
    shift
done

if [[ ${example} -eq 1 ]]; then
    [[ -z "${part}" && ${message_given} -eq 0 && ${fast_forward} -eq 0 ]] ||
        fail "${EXIT_USAGE}" "--example gibt nur die Config aus; ohne Bump und --fast-forward" "${APPNAME} --help"
elif [[ ${fast_forward} -eq 1 ]]; then
    [[ -z "${part}" && ${message_given} -eq 0 ]] ||
        fail "${EXIT_USAGE}" "--fast-forward spult nur vor; major, minor, patch und --message gehoeren zum Bump" "${APPNAME} --help"
else
    [[ -n "${part}" ]] || fail "${EXIT_USAGE}" "major, minor oder patch fehlt" "${APPNAME} --help"
fi

# ─── Pruefungen vor jeder Aenderung ─────────────────────────────────────────

git rev-parse --git-dir >/dev/null 2>&1 || fail "${EXIT_ERROR}" "Kein Git-Repository: $(pwd)"

# 0, wenn es den lokalen Branch gibt.
#
# Params:
#   $1 - Branch-Name
branchExists() {
    git rev-parse -q --verify "refs/heads/$1" >/dev/null
}

# Release-Branch ohne Angabe: main oder master, je nachdem, welcher existiert.
# Gibt es beide, entscheidet origin/HEAD, wenn es auf einen davon zeigt, sonst
# master. Gibt es keinen, origin/HEAD oder init.defaultBranch, wenn es den
# Branch lokal gibt, sonst master (die Pruefung danach nennt den Weg).
# origin/HEAD allein entscheidet nie: Im GitFlow zeigt es oft auf develop.
detectReleaseBranch() {
    local remote_head default_branch
    remote_head="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
    remote_head="${remote_head#origin/}"
    default_branch="$(git config --get init.defaultBranch 2>/dev/null || true)"
    if branchExists main && branchExists master; then
        if [[ "${remote_head}" == "main" ]]; then echo main; else echo master; fi
    elif branchExists main; then
        echo main
    elif branchExists master; then
        echo master
    elif [[ -n "${remote_head}" ]] && branchExists "${remote_head}"; then
        echo "${remote_head}"
    elif [[ -n "${default_branch}" ]] && branchExists "${default_branch}"; then
        echo "${default_branch}"
    else
        echo master
    fi
}

# Bricht ab, wenn ein Name nicht als Branch an git gehen darf.
#
# Params:
#   $1 - Exit-Code
#   $2 - Name
#   $3 - Herkunft fuer die Meldung (Option oder Config-Datei)
requireBranchName() {
    if [[ -z "$2" || "$2" == -* ]] || ! git check-ref-format --branch "$2" >/dev/null 2>&1; then
        fail "$1" "Kein gueltiger Branch-Name aus $3: '$2'" "git branch --list"
    fi
}

# RELEASE_BRANCH und STAGE_BRANCH gelten nur aus der Config, nie aus der
# Umgebung: Ein geerbtes STAGE_BRANCH= schaltete sonst die Pruefung der Stufe ab.
unset RELEASE_BRANCH STAGE_BRANCH
if [[ -f "${config_file}" ]]; then
    # shellcheck source=/dev/null
    . "${config_file}" || fail "${EXIT_ERROR}" "Config ${config_file} laesst sich nicht laden"
elif [[ ${config_given} -eq 1 ]]; then
    fail "${EXIT_ERROR}" "Config ${config_file} gibt es nicht" "${APPNAME} --example > ${config_file}"
fi
config_shown="${config_file#./}"

if [[ ${branch_given} -eq 1 ]]; then
    requireBranchName "${EXIT_USAGE}" "${branch}" "--branch"
elif [[ -n "${RELEASE_BRANCH+set}" ]]; then
    branch="${RELEASE_BRANCH}"
    requireBranchName "${EXIT_ERROR}" "${branch}" "${config_shown} (RELEASE_BRANCH)"
else
    branch="$(detectReleaseBranch)"
fi

if [[ ${stage_given} -eq 1 ]]; then
    if [[ "${stage}" == "none" ]]; then
        stage=""
    else
        requireBranchName "${EXIT_USAGE}" "${stage}" "--stage"
    fi
elif [[ -n "${STAGE_BRANCH+set}" ]]; then
    stage="${STAGE_BRANCH}"
    [[ -z "${stage}" ]] || requireBranchName "${EXIT_ERROR}" "${stage}" "${config_shown} (STAGE_BRANCH)"
elif [[ "${branch}" != "develop" ]] && branchExists develop; then
    stage="develop"
fi
if [[ -n "${stage}" ]]; then
    [[ "${stage}" != "${branch}" ]] ||
        fail "${EXIT_USAGE}" "Stufe und Release-Branch sind beide ${branch}" "${APPNAME} --help"
    branchExists "${stage}" || fail "${EXIT_ERROR}" "Stufe ${stage} gibt es nicht" "git branch --list"
fi

# ─── Config ausgeben ────────────────────────────────────────────────────────

if [[ ${example} -eq 1 ]]; then
    # Namen gequotet: Fuer git gueltige Namen duerfen ", $(…) und Backticks
    # enthalten, und die Ausgabe wird spaeter gesourct.
    release_quoted="$(printf '%q' "${branch}")"
    stage_quoted="$(printf '%q' "${stage}")"
    cat <<EOF
#!/usr/bin/env bash
# Config fuer version-bump.sh (ProjectTools) — wird gesourced, kein Custom-Parser.
# .sh-Endung fuers IDE-Highlighting. Format-Doku: ProjectTools/docs/tools/version-bump.md
# Anlegen/aktualisieren:  ${APPNAME} --example > ${CONFIG_DISPLAY}
# shellcheck disable=SC2034  # von version-bump.sh gesourct

# Release-Branch, auf dem Version und Tag entstehen. Ohne Eintrag erkennt
# version-bump main oder master; gibt es beide, entscheidet origin/HEAD.
RELEASE_BRANCH=${release_quoted}

# Stufe davor, die --fast-forward auf den Release-Branch vorspult.
# Leer: keine Stufe. Ohne Eintrag: develop, wenn es den Branch gibt.
STAGE_BRANCH=${stage_quoted}
EOF
    exit 0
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
