#!/usr/bin/env bash
#------------------------------------------------------------------------------
# make-output.sh — Ausgabe von make help, info und hints
#
# Das Makefile lädt die Datei über BASH_ENV in jede Rezeptzeile dieser Targets.
# Mit BashLib bindet sie make.lib.sh ein (printMakeHeading, printMakeValue,
# showMakeHeader, showMakeTargets). Ohne BashLib, etwa im frischen Klon vor
# make setup, stehen dieselben Namen als schlichte Ausgabe ohne Farben bereit,
# damit die Targets trotzdem laufen. Texte werden nur ausgegeben, nie
# ausgewertet.
#------------------------------------------------------------------------------

# Zählt nur eine BashLib, die alle vier Funktionen hat (ab v0.8.0); eine ältere
# oder eine, deren make.lib.sh scheitert, bekommt die Ersatzfunktionen.
# shellcheck source=/dev/null
if [[ -r "${BASH_LIBS:-}/make.lib.sh" ]] && . "${BASH_LIBS}/make.lib.sh" 2>/dev/null &&
    declare -F printMakeHeading printMakeValue showMakeHeader showMakeTargets >/dev/null; then
    return 0
fi

# Spalte der Werte wie in der Hilfe: sieben Zeichen Einrückung, Beschriftung bis 24.
printMakeHeading() {
    printf '\n  %s\n' "${1}"
}

printMakeValue() {
    printf '       %-23s %s\n' "${1}" "${2-}"
}

showMakeHeader() {
    printf '\nPlease use `make <target>'\'' where <target> is one of\n\n'
    printf 'Project: %s\n' "${1}"
    printf '(ohne BashLib schlicht; make setup installiert sie)\n'
}

# Gruppen und „Target  Beschreibung“ aus den Makefiles; „ — Maintainer“ wird zu
# [Maintainer], {major}, {minor} und {patch} zu „der nächsten Version“.
showMakeTargets() {
    local -r tab=$'\t'
    while [[ ${1-} == --set ]]; do shift 2; done
    sed -n -e '/^##@/{s/^##@ */  /;x;p;x;p;}' \
        -e "s/^\([a-zA-Z0-9_-]*\):.*## \(.*\)/       \1${tab}\2/p" "$@" |
        sed -e 's/ — Maintainer$/ [Maintainer]/' -e 's/{[a-z]*}/der nächsten Version/g' |
        expand -t 31
    echo
}
