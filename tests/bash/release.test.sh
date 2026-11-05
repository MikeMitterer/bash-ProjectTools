#!/usr/bin/env bash
#------------------------------------------------------------------------------
# release.test.sh — Tests fuer src/bash/release.sh
#
# Integrationstests in Wegwerf-Repos wie beim agent-lessons-Board: Ticket-Branch
# mit Merge-Commit nach develop, develop per Fast-Forward nach master. Jedes
# Repo hat ein Bare-Remote; nach jedem Lauf darf dort nichts angekommen sein.
#
# Verwendung:
#   ./tests/bash/release.test.sh --run
#   ./tests/bash/release.test.sh --help
#
# Optionen:
#   -r | --run    Alle Tests ausfuehren
#   -h | --help   Diese Hilfe anzeigen
#------------------------------------------------------------------------------

set -uo pipefail

BASH_LIBS="${BASH_LIBS:-$(cd "$(dirname "$0")/../../../BashLib/src" && pwd)}"
if [[ "${__COLORS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/colors.lib.sh"; fi
if [[ "${__TOOLS_LIB__:=""}"  == "" ]]; then . "${BASH_LIBS}/tools.lib.sh";  fi

APPNAME="$(basename "$0")"
readonly APPNAME

SCRIPT_UNDER_TEST="$(cd "$(dirname "$0")/../../src/bash" && pwd)/release.sh"
readonly SCRIPT_UNDER_TEST

tests_run=0
tests_failed=0
fixture=""
repo=""
output=""
errors=""
rc=0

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
    tests_run=$((tests_run + 1))
    if [[ "$1" -eq 0 ]]; then
        echo -e "  ${GREEN}✓${NC} $2"
    else
        tests_failed=$((tests_failed + 1))
        echo -e "  ${RED}✗${NC} $2"
    fi
}

# Params:
#   $1 - Erwartet
#   $2 - Tatsaechlich
#   $3 - Beschreibung
assertEquals() {
    if [[ "$1" == "$2" ]]; then
        report 0 "$3"
    else
        report 1 "$3 ${YELLOW}(erwartet '$1', war '$2')${NC}"
    fi
}

# Params:
#   $1 - Gesuchter Text
#   $2 - Text, in dem gesucht wird
#   $3 - Beschreibung
assertContains() {
    if [[ "$2" == *"$1"* ]]; then report 0 "$3"; else report 1 "$3 ${YELLOW}(fehlt: '$1')${NC}"; fi
}

git_in() {
    git -C "${repo}" "$@"
}

# Repo wie beim Board: v0.1.0 auf master, ein Ticket per Merge-Commit nach
# develop, develop per Fast-Forward nach master; Bare-Remote origin.
setupRepo() {
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/release-test.XXXXXX")"
    fixture="$(cd "${fixture}" && pwd -P)"
    repo="${fixture}/project"
    git init -q --bare "${fixture}/remote.git"
    git init -q -b master "${repo}"
    git_in config user.name Test
    git_in config user.email test@example.invalid
    git_in config core.hooksPath "${fixture}/no-hooks"
    printf '[project]\nname = "demo"\nversion = "0.1.0"\n' > "${repo}/pyproject.toml"
    git_in add pyproject.toml
    git_in commit -q -m "chore: Ausgangsstand"
    git_in tag -a v0.1.0 -m "Erstes Release"
    git_in branch develop
    git_in switch -q -c t-1-neue-funktion develop
    : > "${repo}/feature.txt"
    git_in add feature.txt
    git_in commit -q -m "feat: Neue Funktion (T-1)"
    git_in switch -q develop
    git_in merge -q --no-ff -m "Merge branch 't-1-neue-funktion' into develop" t-1-neue-funktion
    git_in switch -q master
    git_in merge -q --ff-only develop
    git_in remote add origin "${fixture}/remote.git"
    git_in push -q origin master develop v0.1.0
}

teardownRepo() {
    if [[ -n "${fixture}" && -d "${fixture}" ]]; then
        command rm -rf -- "${fixture}"
    fi
    fixture=""
}

remoteRefs() {
    git --git-dir "${fixture}/remote.git" for-each-ref --format='%(refname) %(objectname)'
}

# Startet release im Repo; stdout in ${output}, stderr in ${errors}, Exit in ${rc}.
# RELEASE_LIBS ersetzt BASH_LIBS.
runRelease() {
    local -r err="${fixture}/stderr"
    rc=0
    output="$(cd "${repo}" && NO_COLOR=1 BASH_LIBS="${RELEASE_LIBS:-${BASH_LIBS}}" \
        CHANGELOG_LANGUAGE=en "${SCRIPT_UNDER_TEST}" "$@" 2>"${err}")" || rc=$?
    errors="$(cat "${err}")"
}

# Nach einem Abbruch: weder Version noch Tag noch Commit geaendert.
assertUnchanged() {
    local -r head="$1" what="$2"
    assertEquals "${head}" "$(git_in rev-parse HEAD)" "${what}: kein neuer Commit"
    assertEquals "v0.1.0" "$(git_in tag --list 'v*' | tr '\n' ' ' | sed 's/ $//')" "${what}: kein neuer Tag"
    assertContains 'version = "0.1.0"' "$(cat "${repo}/pyproject.toml")" "${what}: Version unveraendert"
    assertEquals "" "${output}" "${what}: Meldung nur auf stderr"
}

testReleaseAufMaster() {
    setupRepo
    local -r before="$(remoteRefs)"
    runRelease patch --message "Korrektur"
    assertEquals "0" "${rc}" "master: Exit 0 ${errors:+(${errors})}"
    local tag
    tag="$(git_in tag --points-at HEAD~1 | grep '^v0\.1\.1+')"
    assertEquals "1" "$(grep -c . <<< "${tag}")" "master: Tag v0.1.1+… auf dem Bump-Commit"
    assertContains 'version = "0.1.1"' "$(cat "${repo}/pyproject.toml")" "master: Version gehoben"
    assertEquals "CHANGELOG.md" "$(git_in diff-tree --no-commit-id --name-only -r HEAD)" \
        "master: letzter Commit nur CHANGELOG.md"
    assertContains "## ${tag}" "$(git_in show HEAD:CHANGELOG.md)" "master: Changelog-Abschnitt des Tags"
    assertContains "Neue Funktion (T-1)" "$(git_in show HEAD:CHANGELOG.md)" "master: Ticket im Changelog"
    assertEquals "$(git_in rev-parse master)" "$(git_in rev-parse develop)" "master: develop vorgespult"
    assertContains "0.1.0 → 0.1.1" "${output}" "Ausgabe: Version alt → neu"
    assertContains "(nur lokal)" "${output}" "Ausgabe: Tag nur lokal"
    assertContains "CHANGELOG.md committet" "${output}" "Ausgabe: Changelog"
    assertContains "auf master vorgespult" "${output}" "Ausgabe: Stufe"
    assertContains "git push --follow-tags origin master develop" "${output}" "Ausgabe: Befehl zum Veroeffentlichen"
    assertEquals "${before}" "$(remoteRefs)" "master: nichts gepusht"
    teardownRepo
}

testAbbruchAufTicketBranch() {
    setupRepo
    git_in switch -q t-1-neue-funktion
    local -r head="$(git_in rev-parse HEAD)"
    runRelease minor
    assertEquals "3" "${rc}" "Ticket-Branch: Exit 3"
    assertContains "Release nur auf master, nicht auf t-1-neue-funktion" "${errors}" "Ticket-Branch: nennt die Lage"
    assertContains "git switch master && release.sh minor" "${errors}" "Ticket-Branch: naechster Schritt"
    assertUnchanged "${head}" "Ticket-Branch"
    teardownRepo
}

testAbbruchWennStufeWeiter() {
    setupRepo
    git_in switch -q develop
    : > "${repo}/offen.txt"
    git_in add offen.txt
    git_in commit -q -m "fix: Noch nicht abgenommen"
    git_in switch -q master
    local -r head="$(git_in rev-parse HEAD)"
    runRelease patch
    assertEquals "4" "${rc}" "Stufe weiter: Exit 4"
    assertContains "develop ist weiter als master" "${errors}" "Stufe weiter: nennt die Lage"
    assertContains "git log --oneline master..develop" "${errors}" "Stufe weiter: naechster Schritt"
    assertUnchanged "${head}" "Stufe weiter"
    teardownRepo
}

testOhneDevelop() {
    setupRepo
    git_in branch -q -D develop
    runRelease patch
    assertEquals "0" "${rc}" "ohne develop: Exit 0 ${errors:+(${errors})}"
    assertEquals "1" "$(git_in tag --list 'v0.1.1+*' | grep -c .)" "ohne develop: Tag gesetzt"
    if [[ "${output}" == *"vorgespult"* ]]; then
        report 1 "ohne develop: keine Zeile zur Stufe"
    else
        report 0 "ohne develop: keine Zeile zur Stufe"
    fi
    assertContains "git push --follow-tags origin master" "${output}" "ohne develop: Befehl nennt nur master"
    teardownRepo
}

testStufeImWorktree() {
    setupRepo
    git_in worktree add -q "${fixture}/develop-wt" develop
    runRelease patch
    assertEquals "0" "${rc}" "Worktree: Exit 0 ${errors:+(${errors})}"
    assertEquals "$(git_in rev-parse master)" "$(git -C "${fixture}/develop-wt" rev-parse HEAD)" \
        "Worktree: develop im Worktree vorgespult"
    assertEquals "" "$(git -C "${fixture}/develop-wt" status --porcelain)" "Worktree: Arbeitsbaum sauber"
    teardownRepo
}

testStufeAngegeben() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    runRelease patch --stage staging
    assertEquals "1" "${rc}" "--stage unbekannt: Exit 1"
    assertContains "Stufe staging gibt es nicht" "${errors}" "--stage unbekannt: Meldung"
    assertUnchanged "${head}" "--stage unbekannt"
    git_in branch -m develop staging
    runRelease patch --stage staging
    assertEquals "0" "${rc}" "--stage staging: Exit 0 ${errors:+(${errors})}"
    assertEquals "$(git_in rev-parse master)" "$(git_in rev-parse staging)" "--stage staging: vorgespult"
    teardownRepo
}

testPushendeBashLib() {
    setupRepo
    local -r lib="${fixture}/pushlib"
    mkdir -p "${lib}"
    # Eine ganze BashLib, nur version.lib.sh wie vor v0.3.0 (pusht, ohne _gitLocalTagHint).
    command cp -- "${BASH_LIBS}"/*.lib.sh "${lib}/"
    printf 'readProjectVersion() { echo 0.1.0; }\nsemVerBump() { touch "%s/PUSHED"; }\n' \
        "${fixture}" > "${lib}/version.lib.sh"
    local -r head="$(git_in rev-parse HEAD)"
    RELEASE_LIBS="${lib}" runRelease patch
    assertEquals "5" "${rc}" "pushende BashLib: Exit 5"
    assertContains "pusht beim Taggen" "${errors}" "pushende BashLib: nennt den Grund"
    assertContains "BASH_LIBS=/pfad/zu/BashLib/src release.sh patch" "${errors}" "pushende BashLib: naechster Schritt"
    assertEquals "no" "$([[ -e "${fixture}/PUSHED" ]] && echo yes || echo no)" "pushende BashLib: semVerBump nicht aufgerufen"
    assertUnchanged "${head}" "pushende BashLib"
    teardownRepo
}

# BashLib wie die echte, nur semVerBump ersetzt (Rumpf in $1); die Pruefung
# auf _gitLocalTagHint besteht damit.
failingBashLib() {
    local -r lib="${fixture}/faillib"
    mkdir -p "${lib}"
    command cp -- "${BASH_LIBS}"/*.lib.sh "${lib}/"
    printf '\nsemVerBump() { %s; }\n' "$1" >> "${lib}/version.lib.sh"
    printf '%s' "${lib}"
}

# Scheitert semVerBump mit einem Code, den release selbst vergibt (3 = falscher
# Branch), endet release mit seinem eigenen Code 6 und nennt den Status.
testSemVerBumpScheitertVorher() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    RELEASE_LIBS="$(failingBashLib 'echo "semVerBump: Working tree ist dirty" >&2; return 3')" runRelease patch
    assertEquals "6" "${rc}" "semVerBump scheitert vorher: Exit 6, nicht 3"
    assertContains "semVerBump: Working tree ist dirty" "${errors}" "semVerBump scheitert vorher: dessen Meldung bleibt"
    assertContains "semVerBump scheiterte (Status 3)" "${errors}" "semVerBump scheitert vorher: nennt den Status"
    assertUnchanged "${head}" "semVerBump scheitert vorher"
    teardownRepo
}

# Scheitert semVerBump erst nach dem Version-Commit, steht kein Tag und kein
# Changelog; der naechste Schritt nimmt den Commit zurueck.
testSemVerBumpScheitertNachCommit() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    RELEASE_LIBS="$(failingBashLib 'sed -i.bak "s/0.1.0/0.1.1/" pyproject.toml && rm -f pyproject.toml.bak && git commit -qam "chore: bump version to 0.1.1" && return 7')" runRelease patch
    assertEquals "6" "${rc}" "semVerBump scheitert nach Commit: Exit 6"
    assertEquals "${head}" "$(git_in rev-parse HEAD~1)" "semVerBump scheitert nach Commit: nur der Version-Commit, kein Changelog"
    assertEquals "v0.1.0" "$(git_in tag --list 'v*' | tr '\n' ' ' | sed 's/ $//')" "semVerBump scheitert nach Commit: kein neuer Tag"
    assertContains "nach dem Version-Commit (Status 7)" "${errors}" "semVerBump scheitert nach Commit: nennt die Lage"
    assertContains "git reset --keep HEAD~1" "${errors}" "semVerBump scheitert nach Commit: naechster Schritt"
    teardownRepo
}

testAufruf() {
    setupRepo
    runRelease
    assertEquals "0" "${rc}" "ohne Argument: Exit 0"
    assertContains "Usage: release.sh (major|minor|patch)" "${output}" "ohne Argument: Hilfe"
    runRelease --help
    assertEquals "0" "${rc}" "--help: Exit 0"
    local args
    for args in "bogus" "--message x" "patch minor" "patch --branch"; do
        # shellcheck disable=SC2086  # Woerter sind die Argumente
        runRelease ${args}
        assertEquals "2" "${rc}" "Aufruf '${args}': Exit 2"
        assertContains "release.sh --help" "${errors}" "Aufruf '${args}': verweist auf die Hilfe"
    done
    teardownRepo
}

runAll() {
    echo
    echo -e "${LIGHT_BLUE}release${NC}"
    echo

    testReleaseAufMaster
    testAbbruchAufTicketBranch
    testAbbruchWennStufeWeiter
    testOhneDevelop
    testStufeImWorktree
    testStufeAngegeben
    testPushendeBashLib
    testSemVerBumpScheitertVorher
    testSemVerBumpScheitertNachCommit
    testAufruf

    echo
    if [[ ${tests_failed} -eq 0 ]]; then
        echo -e "  ${GREEN}${tests_run} Tests, alle gruen${NC}"
        echo
        return 0
    fi
    echo -e "  ${RED}${tests_failed} von ${tests_run} Tests fehlgeschlagen${NC}"
    echo
    return 1
}

trap teardownRepo EXIT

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
