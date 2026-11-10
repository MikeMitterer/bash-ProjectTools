#!/usr/bin/env bash
#------------------------------------------------------------------------------
# repo-info.sh — https-Adresse des origin und letzten Release-Tag ausgeben
#
# Fuer make hints und aehnliche Hinweise: Ein Makefile setzt die Werte mit
# $(shell repo-info --url) in Rezepte, ohne die Ableitung selbst zu kennen.
# Deshalb enthaelt jede Ausgabe nur erlaubte Zeichen, auch der Ersatz.
#
# --url:         origin als https-Adresse; SSH (git@host:pfad, ssh://) wird
#                umgeschrieben, Zugangsdaten und .git entfallen. Lokale und
#                file://-Remotes gelten nicht, nur http(s).
# --release-tag: letzter Release-Tag v[0-9]*; andere Tags (etwa deploy-*)
#                zaehlen nicht.
# Beide Optionen zusammen: eine Zeile je Wert, immer erst URL, dann Tag; so
# braucht make hints nur einen Start.
# Fehlt ein Wert, steht ein lesbarer Ersatz da, und der Exit-Code ist 1.
#
# BashLib ist Voraussetzung; die Hilfe steht im Theme von clitheme.
#
# Verwendung:
#   repo-info.sh --url | --release-tag | --url --release-tag
#
# Optionen:
#   -u | --url             https-Adresse des Remotes origin
#   -t | --release-tag     Letzter Release-Tag (v[0-9]*)
#   -h | --help            Diese Hilfe anzeigen
#------------------------------------------------------------------------------

set -euo pipefail

# BashLib: ein gesetztes BASH_LIBS geht vor, sonst bashlib-path (BashLib per pipx)
BASH_LIBS="${BASH_LIBS:-$(bashlib-path 2>/dev/null || true)}"

# tools.lib.sh bindet cli.lib.sh mit dem Theme von clitheme ein (usageLine).
if [[ "${__TOOLS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/tools.lib.sh"; fi

# Als pipx-Befehl setzt projecttools.cli den Befehlsnamen; Kinder erben ihn nicht.
APPNAME="${PROJECTTOOLS_APPNAME:-$(basename "$0")}"
unset PROJECTTOOLS_APPNAME
readonly APPNAME

# Erlaubte Zeichen, damit Makefiles die Werte gefahrlos in Rezepte setzen.
readonly URL_CHARACTERS='^https?://[A-Za-z0-9._:/+~-]+$'
readonly TAG_CHARACTERS='^[A-Za-z0-9._+-]+$'
# Der Ersatz steht auch ungequotet harmlos in einem Rezept: nur Buchstaben,
# Ziffern, Leerzeichen und . _ : / + ~ - (keine Klammern, Quotes, $ oder Backslash).
readonly NO_REMOTE="kein Remote origin mit http-Adresse: git remote add origin URL"
readonly NO_TAG="vX.Y.Z"

readonly EXIT_MISSING=1 EXIT_USAGE=2

usage() {
    echo
    echo "Usage: ${APPNAME} --url | --release-tag | --url --release-tag"
    echo
    usageLine "-u | --url" "https-Adresse des Remotes origin (nur http(s), keine lokalen Pfade)"
    usageLine "-t | --release-tag" "Letzter Release-Tag (v[0-9]*), andere Tags zaehlen nicht"
    usageLine "-h | --help" "Diese Hilfe anzeigen"
    echo
    echo "    Fehlt der Wert, gibt ${APPNAME} einen Ersatz aus und endet mit Exit 1:"
    echo "    --url \"${NO_REMOTE}\", --release-tag \"${NO_TAG}\"."
    echo
    echo "    Beide zusammen: eine Zeile je Wert, erst die Adresse, dann der Tag."
    echo
    echo "    Im Makefile: REPO_URL := \$(shell ${APPNAME} --url)"
    echo
}

# https-Adresse des origin, ohne Zugangsdaten und ohne .git.
repoUrl() {
    local url
    url="$(git remote get-url origin 2>/dev/null)" || return 1
    case "${url}" in
        ssh://*)
            url="${url#ssh://}"
            url="${url#*@}"
            # host:port/pfad → host/pfad; der SSH-Port gilt fuer https nicht.
            url="https://$(printf '%s' "${url}" | sed -E 's|^([^/:]+)(:[0-9]+)?/|\1/|')"
            ;;
        *://*)
            # Zugangsdaten (user:token@) nie ausgeben.
            url="$(printf '%s' "${url}" | sed -E 's|^([a-z]+://)[^/@]*@|\1|')"
            ;;
        *@*:*)
            url="https://$(printf '%s' "${url#*@}" | sed -E 's|:|/|')"
            ;;
    esac
    url="${url%.git}"
    [[ "${url}" =~ ${URL_CHARACTERS} ]] || return 1
    printf '%s\n' "${url}"
}

# Naechster erreichbarer Tag v[0-9]*.
releaseTag() {
    local tag
    tag="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null)" || return 1
    [[ "${tag}" =~ ${TAG_CHARACTERS} ]] || return 1
    printf '%s\n' "${tag}"
}

if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi

show_url=0
show_tag=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        -u|--url)         show_url=1 ;;
        -t|--release-tag) show_tag=1 ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "${APPNAME}: unbekannte Option $1; Hilfe: ${APPNAME} --help" >&2
            exit "${EXIT_USAGE}"
            ;;
    esac
    shift
done

# Feste Reihenfolge URL, Tag: Der Tag ist immer ein Wort und steht zuletzt, so
# trennt ein Makefile beide auch nach $(shell …), das Zeilen zu Leerzeichen macht.
status=0
if [[ ${show_url} -eq 1 ]]; then
    repoUrl || { printf '%s\n' "${NO_REMOTE}"; status="${EXIT_MISSING}"; }
fi
if [[ ${show_tag} -eq 1 ]]; then
    releaseTag || { printf '%s\n' "${NO_TAG}"; status="${EXIT_MISSING}"; }
fi
exit "${status}"
