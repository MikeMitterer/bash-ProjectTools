#!/usr/bin/env bash
#------------------------------------------------------------------------------
# tag-version.test.sh — Tests fuer src/bash/tag-version.sh
#
# Integrationstests in Wegwerf-Repos wie beim agent-lessons-Board: Ticket-Branch
# mit Merge-Commit nach develop, develop per Fast-Forward nach master. Jedes
# Repo hat ein Bare-Remote; nach jedem Lauf darf dort nichts angekommen sein.
#
# Verwendung:
#   ./tests/bash/tag-version.test.sh --run
#   ./tests/bash/tag-version.test.sh --help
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

SCRIPT_UNDER_TEST="$(cd "$(dirname "$0")/../../src/bash" && pwd)/tag-version.sh"
readonly SCRIPT_UNDER_TEST

tests_run=0
tests_failed=0
fixture=""
repo=""
output=""
errors=""
rc=0
BUMP_ENV=()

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

# Params:
#   $1 - Text, der nicht vorkommen darf
#   $2 - Text, in dem gesucht wird
#   $3 - Beschreibung
assertNotContains() {
    if [[ "$2" == *"$1"* ]]; then report 1 "$3 ${YELLOW}(gefunden: '$1')${NC}"; else report 0 "$3"; fi
}

git_in() {
    git -C "${repo}" "$@"
}

# Repo wie beim Board: v0.1.0 auf dem Release-Branch, ein Ticket per
# Merge-Commit nach develop, develop per Fast-Forward zurueck; Bare-Remote origin.
#
# Params:
#   $1 - Release-Branch (Standard master)
setupRepo() {
    local -r main="${1:-master}"
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/tag-version-test.XXXXXX")"
    fixture="$(cd "${fixture}" && pwd -P)"
    repo="${fixture}/project"
    git init -q --bare "${fixture}/remote.git"
    git init -q -b "${main}" "${repo}"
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
    git_in switch -q "${main}"
    git_in merge -q --ff-only develop
    git_in remote add origin "${fixture}/remote.git"
    git_in push -q origin "${main}" develop v0.1.0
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

# Commit nach dem Tag auf master, wie ihn changelog --commit in make tag-* macht.
commitChangelog() {
    : > "${repo}/CHANGELOG.md"
    git_in add CHANGELOG.md
    git_in commit -q -m "docs(changelog): update release history"
}

# Startet tag-version im Repo; stdout in ${output}, stderr in ${errors}, Exit in ${rc}.
# BUMP_LIBS ersetzt BASH_LIBS; BUMP_ENV (Array NAME=WERT) setzt weitere Umgebung.
runBump() {
    local -r err="${fixture}/stderr"
    rc=0
    output="$(cd "${repo}" && env ${BUMP_ENV[@]+"${BUMP_ENV[@]}"} NO_COLOR=1 \
        BASH_LIBS="${BUMP_LIBS:-${BASH_LIBS}}" "${SCRIPT_UNDER_TEST}" "$@" 2>"${err}")" || rc=$?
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

# tag-version hebt nur Version und Tag; den Changelog schreibt es nicht, und
# develop spult erst --fast-forward vor (in make tag-* steht changelog --commit
# dazwischen).
testBumpAufMaster() {
    setupRepo
    local -r before="$(remoteRefs)" develop="$(git_in rev-parse develop)"
    runBump patch --message "Korrektur"
    assertEquals "0" "${rc}" "master: Exit 0 ${errors:+(${errors})}"
    local tag
    tag="$(git_in tag --points-at HEAD | grep '^v0\.1\.1+')"
    assertEquals "1" "$(grep -c . <<< "${tag}")" "master: Tag v0.1.1+… auf dem Bump-Commit (HEAD)"
    assertContains 'version = "0.1.1"' "$(cat "${repo}/pyproject.toml")" "master: Version gehoben"
    assertEquals "no" "$([[ -e "${repo}/CHANGELOG.md" ]] && echo yes || echo no)" \
        "master: kein CHANGELOG.md geschrieben"
    assertEquals "${develop}" "$(git_in rev-parse develop)" "master: develop noch nicht vorgespult"
    assertContains "0.1.0 → 0.1.1" "${output}" "Ausgabe: Version alt → neu"
    assertContains "(nur lokal)" "${output}" "Ausgabe: Tag nur lokal"
    assertNotContains "hangelog" "${output}" "Ausgabe: kein Changelog-Schritt"

    # Ein Commit nach dem Tag (changelog --commit) haelt --fast-forward nicht auf.
    commitChangelog
    runBump --fast-forward
    assertEquals "0" "${rc}" "--fast-forward: Exit 0 ${errors:+(${errors})}"
    assertEquals "$(git_in rev-parse master)" "$(git_in rev-parse develop)" "--fast-forward: develop auf master"
    assertContains "auf master vorgespult" "${output}" "--fast-forward: Ausgabe Stufe"
    assertContains "git push --follow-tags origin master develop" "${output}" \
        "--fast-forward: Befehl zum Veroeffentlichen"
    assertEquals "${before}" "$(remoteRefs)" "master: nichts gepusht"
    teardownRepo
}

testAbbruchAufTicketBranch() {
    setupRepo
    git_in switch -q t-1-neue-funktion
    local -r head="$(git_in rev-parse HEAD)"
    runBump minor
    assertEquals "3" "${rc}" "Ticket-Branch: Exit 3"
    assertContains "Release nur auf master, nicht auf t-1-neue-funktion" "${errors}" "Ticket-Branch: nennt die Lage"
    assertContains "git switch master && tag-version.sh minor" "${errors}" "Ticket-Branch: naechster Schritt"
    assertUnchanged "${head}" "Ticket-Branch"
    teardownRepo
}

# Ist die Stufe weiter als der Release-Branch, brechen Bump und --fast-forward
# ab und aendern nichts.
testAbbruchWennStufeWeiter() {
    setupRepo
    git_in switch -q develop
    : > "${repo}/offen.txt"
    git_in add offen.txt
    git_in commit -q -m "fix: Noch nicht abgenommen"
    git_in switch -q master
    local -r head="$(git_in rev-parse HEAD)" develop="$(git_in rev-parse develop)"
    runBump patch
    assertEquals "4" "${rc}" "Stufe weiter: Exit 4"
    assertContains "develop ist weiter als master" "${errors}" "Stufe weiter: nennt die Lage"
    assertContains "git log --oneline master..develop" "${errors}" "Stufe weiter: naechster Schritt"
    assertUnchanged "${head}" "Stufe weiter"
    runBump --fast-forward
    assertEquals "4" "${rc}" "--fast-forward, Stufe weiter: Exit 4"
    assertContains "develop ist weiter als master" "${errors}" "--fast-forward, Stufe weiter: nennt die Lage"
    assertEquals "${develop}" "$(git_in rev-parse develop)" "--fast-forward, Stufe weiter: develop unveraendert"
    teardownRepo
}

testOhneDevelop() {
    setupRepo
    git_in branch -q -D develop
    runBump patch
    assertEquals "0" "${rc}" "ohne develop: Exit 0 ${errors:+(${errors})}"
    assertEquals "1" "$(git_in tag --list 'v0.1.1+*' | grep -c .)" "ohne develop: Tag gesetzt"
    runBump --fast-forward
    assertEquals "0" "${rc}" "ohne develop: --fast-forward Exit 0 ${errors:+(${errors})}"
    assertNotContains "vorgespult" "${output}" "ohne develop: keine Zeile zur Stufe"
    assertContains "keine Stufe" "${output}" "ohne develop: nennt, dass nichts vorzuspulen ist"
    assertContains "git push --follow-tags origin master" "${output}" "ohne develop: Befehl nennt nur master"
    assertNotContains "master develop" "${output}" "ohne develop: Befehl ohne develop"
    teardownRepo
}

testStufeImWorktree() {
    setupRepo
    git_in worktree add -q "${fixture}/develop-wt" develop
    runBump patch
    commitChangelog
    runBump --fast-forward
    assertEquals "0" "${rc}" "Worktree: Exit 0 ${errors:+(${errors})}"
    assertEquals "$(git_in rev-parse master)" "$(git -C "${fixture}/develop-wt" rev-parse HEAD)" \
        "Worktree: develop im Worktree vorgespult"
    assertEquals "" "$(git -C "${fixture}/develop-wt" status --porcelain)" "Worktree: Arbeitsbaum sauber"
    teardownRepo
}

testStufeAngegeben() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    runBump patch --stage staging
    assertEquals "1" "${rc}" "--stage unbekannt: Exit 1"
    assertContains "Stufe staging gibt es nicht" "${errors}" "--stage unbekannt: Meldung"
    assertUnchanged "${head}" "--stage unbekannt"
    git_in branch -m develop staging
    runBump patch --stage staging
    assertEquals "0" "${rc}" "--stage staging: Exit 0 ${errors:+(${errors})}"
    runBump --fast-forward --stage staging
    assertEquals "0" "${rc}" "--fast-forward --stage staging: Exit 0 ${errors:+(${errors})}"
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
    BUMP_LIBS="${lib}" runBump patch
    assertEquals "5" "${rc}" "pushende BashLib: Exit 5"
    assertContains "pusht beim Taggen" "${errors}" "pushende BashLib: nennt den Grund"
    assertContains "BASH_LIBS=/pfad/zu/BashLib/src tag-version.sh patch" "${errors}" "pushende BashLib: naechster Schritt"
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

# Scheitert semVerBump mit einem Code, den tag-version selbst vergibt (3 =
# falscher Branch), endet tag-version mit seinem eigenen Code 6 und nennt den Status.
testSemVerBumpScheitertVorher() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    BUMP_LIBS="$(failingBashLib 'echo "semVerBump: Working tree ist dirty" >&2; return 3')" runBump patch
    assertEquals "6" "${rc}" "semVerBump scheitert vorher: Exit 6, nicht 3"
    assertContains "semVerBump: Working tree ist dirty" "${errors}" "semVerBump scheitert vorher: dessen Meldung bleibt"
    assertContains "semVerBump scheiterte (Status 3)" "${errors}" "semVerBump scheitert vorher: nennt den Status"
    assertUnchanged "${head}" "semVerBump scheitert vorher"
    teardownRepo
}

# Scheitert semVerBump erst nach dem Version-Commit, steht kein Tag; der
# naechste Schritt nimmt den Commit zurueck.
testSemVerBumpScheitertNachCommit() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    BUMP_LIBS="$(failingBashLib 'sed -i.bak "s/0.1.0/0.1.1/" pyproject.toml && rm -f pyproject.toml.bak && git commit -qam "chore: bump version to 0.1.1" && return 7')" runBump patch
    assertEquals "6" "${rc}" "semVerBump scheitert nach Commit: Exit 6"
    assertEquals "${head}" "$(git_in rev-parse HEAD~1)" "semVerBump scheitert nach Commit: nur der Version-Commit"
    assertEquals "v0.1.0" "$(git_in tag --list 'v*' | tr '\n' ' ' | sed 's/ $//')" "semVerBump scheitert nach Commit: kein neuer Tag"
    assertContains "nach dem Version-Commit (Status 7)" "${errors}" "semVerBump scheitert nach Commit: nennt die Lage"
    assertContains "git reset --keep HEAD~1" "${errors}" "semVerBump scheitert nach Commit: naechster Schritt"
    teardownRepo
}

testAufruf() {
    setupRepo
    runBump
    assertEquals "0" "${rc}" "ohne Argument: Exit 0"
    assertContains "Usage: tag-version.sh (major|minor|patch) [ options ]" "${output}" "ohne Argument: Hilfe"
    assertContains "tag-version.sh --fast-forward" "${output}" "ohne Argument: Hilfe nennt --fast-forward"
    runBump --help
    assertEquals "0" "${rc}" "--help: Exit 0"
    local args
    for args in "bogus" "--message x" "patch minor" "patch --branch" \
        "patch --fast-forward" "--fast-forward --message x"; do
        # shellcheck disable=SC2086  # Woerter sind die Argumente
        runBump ${args}
        assertEquals "2" "${rc}" "Aufruf '${args}': Exit 2"
        assertContains "tag-version.sh --help" "${errors}" "Aufruf '${args}': verweist auf die Hilfe"
    done
    teardownRepo
}

# Ohne Angabe gilt main oder master, je nachdem, welcher Branch existiert: Ein
# Repo nur mit main und ohne develop braucht keine Option.
testMainOhneDevelop() {
    setupRepo main
    git_in branch -q -D develop
    runBump patch
    assertEquals "0" "${rc}" "main: Exit 0 ohne --branch ${errors:+(${errors})}"
    assertEquals "1" "$(git_in tag --points-at HEAD | grep -c '^v0\.1\.1+')" "main: Tag auf main"
    runBump --fast-forward
    assertEquals "0" "${rc}" "main: --fast-forward Exit 0 ${errors:+(${errors})}"
    assertContains "keine Stufe" "${output}" "main: keine Stufe"
    assertContains "git push --follow-tags origin main" "${output}" "main: Befehl nennt main"
    git_in switch -q -c feature
    runBump patch
    assertEquals "3" "${rc}" "main: anderer Branch bricht ab"
    assertContains "Release nur auf main" "${errors}" "main: nennt main als Release-Branch"
    teardownRepo
}

# Gibt es main und master, entscheidet origin/HEAD, wenn es auf einen der beiden zeigt.
testMainUndMasterNachOriginHead() {
    setupRepo main
    git_in branch -q master
    git_in remote set-head origin main
    git_in switch -q master
    runBump patch
    assertEquals "3" "${rc}" "main+master: auf master Abbruch, origin/HEAD nennt main"
    assertContains "Release nur auf main" "${errors}" "main+master: Release-Branch aus origin/HEAD"
    git_in switch -q main
    runBump patch
    assertEquals "0" "${rc}" "main+master: auf main Exit 0 ${errors:+(${errors})}"
    teardownRepo
}

# Zeigt origin/HEAD auf develop (GitFlow-Standard-Branch auf GitHub), bleibt
# master der Release-Branch und develop die Stufe.
testOriginHeadDevelopBleibtStufe() {
    setupRepo
    git_in remote set-head origin develop
    runBump patch
    assertEquals "0" "${rc}" "origin/HEAD=develop: Release auf master ${errors:+(${errors})}"
    commitChangelog
    runBump --fast-forward
    assertEquals "0" "${rc}" "origin/HEAD=develop: --fast-forward Exit 0 ${errors:+(${errors})}"
    assertEquals "$(git_in rev-parse master)" "$(git_in rev-parse develop)" "origin/HEAD=develop: develop vorgespult"
    teardownRepo
}

# Reihenfolge: Optionen vor .tag-version.conf.sh vor der Erkennung.
testConfigUndOptionen() {
    setupRepo
    git_in branch -q trunk
    git_in branch -q next
    printf 'RELEASE_BRANCH="trunk"\nSTAGE_BRANCH="next"\n' > "${repo}/.tag-version.conf.sh"
    printf '.tag-version.conf.sh\n' >> "${repo}/.git/info/exclude"
    runBump patch
    assertEquals "3" "${rc}" "Config: master ist nicht RELEASE_BRANCH"
    assertContains "Release nur auf trunk" "${errors}" "Config: RELEASE_BRANCH aus der Config"
    git_in switch -q trunk
    runBump patch
    assertEquals "0" "${rc}" "Config: auf trunk Exit 0 ${errors:+(${errors})}"
    runBump --fast-forward
    assertEquals "$(git_in rev-parse trunk)" "$(git_in rev-parse next)" "Config: STAGE_BRANCH next vorgespult"
    git_in switch -q master
    runBump patch --branch master --stage develop
    assertEquals "0" "${rc}" "Optionen gehen vor der Config ${errors:+(${errors})}"
    printf 'RELEASE_BRANCH="master"\nSTAGE_BRANCH=""\n' > "${fixture}/andere.conf"
    runBump patch --config "${fixture}/andere.conf"
    assertEquals "0" "${rc}" "--config: andere Datei ${errors:+(${errors})}"
    runBump --fast-forward --config "${fixture}/andere.conf"
    assertContains "keine Stufe" "${output}" "--config: STAGE_BRANCH leer, keine Stufe"
    runBump patch --config "${fixture}/fehlt.conf"
    assertEquals "1" "${rc}" "--config: fehlende Datei Exit 1"
    assertContains "fehlt.conf" "${errors}" "--config: nennt die Datei"
    teardownRepo
}

# --stage none schaltet die Stufe ab: kein Abbruch, wenn develop weiter ist,
# und --fast-forward laesst develop stehen.
testStufeAbschalten() {
    setupRepo
    git_in switch -q develop
    : > "${repo}/offen.txt"
    git_in add offen.txt
    git_in commit -q -m "fix: Noch nicht abgenommen"
    git_in switch -q master
    local -r develop="$(git_in rev-parse develop)"
    runBump patch --stage none
    assertEquals "0" "${rc}" "--stage none: Bump trotz weiterem develop ${errors:+(${errors})}"
    runBump --fast-forward --stage none
    assertEquals "0" "${rc}" "--stage none: --fast-forward Exit 0"
    assertContains "keine Stufe" "${output}" "--stage none: keine Stufe"
    assertEquals "${develop}" "$(git_in rev-parse develop)" "--stage none: develop unveraendert"
    teardownRepo
}

# Namen aus Optionen und Config gehen an git; ungueltige brechen vorher ab.
testUngueltigerBranchName() {
    setupRepo
    local -r head="$(git_in rev-parse HEAD)"
    runBump patch --branch 'a..b'
    assertEquals "2" "${rc}" "--branch a..b: Exit 2"
    assertContains "a..b" "${errors}" "--branch a..b: nennt den Namen"
    printf 'STAGE_BRANCH="-x"\n' > "${repo}/.tag-version.conf.sh"
    runBump patch
    assertEquals "1" "${rc}" "Config STAGE_BRANCH=-x: Exit 1"
    assertContains ".tag-version.conf.sh" "${errors}" "Config: nennt die Datei"
    command rm -f -- "${repo}/.tag-version.conf.sh"
    assertUnchanged "${head}" "ungueltiger Name"
    teardownRepo
}

# --example schreibt eine gueltige Config mit den erkannten Werten.
testExample() {
    setupRepo
    runBump --example
    assertEquals "0" "${rc}" "--example: Exit 0"
    assertContains 'RELEASE_BRANCH=master' "${output}" "--example: erkannter Release-Branch"
    assertContains 'STAGE_BRANCH=develop' "${output}" "--example: erkannte Stufe"
    printf '%s\n' "${output}" > "${repo}/.tag-version.conf.sh"
    assertEquals "0" "$(bash -n "${repo}/.tag-version.conf.sh" && echo 0)" "--example: gueltiges Bash"
    runBump patch
    assertEquals "0" "${rc}" "--example: Config laeuft ${errors:+(${errors})}"
    teardownRepo
}

# Die Config vor der Umbenennung (T-50) liest tag-version nicht mehr; es
# erkennt dann selbst und taggt auf master statt auf dem dort genannten trunk.
testAlteConfigNichtGelesen() {
    setupRepo
    git_in branch -q trunk
    printf 'RELEASE_BRANCH="trunk"\n' > "${repo}/.version-bump.conf.sh"
    printf '.version-bump.conf.sh\n' >> "${repo}/.git/info/exclude"
    runBump patch
    assertEquals "0" "${rc}" "alte Config: nicht gelesen, Bump auf master ${errors:+(${errors})}"
    assertNotContains "trunk" "${errors}" "alte Config: RELEASE_BRANCH trunk zaehlt nicht"
    teardownRepo
}

# Ohne Config-Datei zaehlen RELEASE_BRANCH und STAGE_BRANCH aus der Umgebung
# nicht: Ein leeres STAGE_BRANCH darf die Pruefung der Stufe nicht abschalten.
testUmgebungIstKeineConfig() {
    setupRepo
    git_in switch -q develop
    : > "${repo}/offen.txt"
    git_in add offen.txt
    git_in commit -q -m "fix: Noch nicht abgenommen"
    git_in switch -q master
    local -r head="$(git_in rev-parse HEAD)"
    BUMP_ENV=(STAGE_BRANCH= RELEASE_BRANCH=foo)
    runBump patch
    BUMP_ENV=()
    assertEquals "4" "${rc}" "Umgebung: STAGE_BRANCH= schaltet die Stufe nicht ab (Exit 4)"
    assertContains "develop ist weiter als master" "${errors}" "Umgebung: RELEASE_BRANCH=foo zaehlt nicht"
    assertNotContains ".tag-version.conf.sh" "${errors}" "Umgebung: keine Config-Datei genannt"
    assertUnchanged "${head}" "Umgebung"
    teardownRepo
}

# --example schreibt Namen so, dass die gesourcte Config sie unveraendert
# zurueckgibt und nichts ausfuehrt, auch mit ", $(…) und Backticks.
testExampleQuotetNamen() {
    setupRepo
    # shellcheck disable=SC2016  # Der Name soll gerade nicht expandiert werden
    local -r name='rel"$(touch${IFS}PWNED)`touch${IFS}PWNED2`'
    git_in branch "${name}"
    runBump --example --branch "${name}"
    assertEquals "0" "${rc}" "--example mit Sondernamen: Exit 0 ${errors:+(${errors})}"
    printf '%s\n' "${output}" > "${fixture}/example.conf"
    local loaded
    loaded="$(cd "${fixture}" && bash -c '. ./example.conf && printf "%s" "${RELEASE_BRANCH}"')"
    assertEquals "${name}" "${loaded}" "--example mit Sondernamen: gesourct unveraendert"
    assertEquals "no" "$([[ -e "${fixture}/PWNED" || -e "${fixture}/PWNED2" ]] && echo yes || echo no)" \
        "--example mit Sondernamen: nichts ausgefuehrt"
    teardownRepo
}

runAll() {
    echo
    echo -e "${LIGHT_BLUE}tag-version${NC}"
    echo

    testBumpAufMaster
    testAbbruchAufTicketBranch
    testAbbruchWennStufeWeiter
    testOhneDevelop
    testStufeImWorktree
    testStufeAngegeben
    testPushendeBashLib
    testSemVerBumpScheitertVorher
    testSemVerBumpScheitertNachCommit
    testAufruf
    testMainOhneDevelop
    testMainUndMasterNachOriginHead
    testOriginHeadDevelopBleibtStufe
    testConfigUndOptionen
    testStufeAbschalten
    testUngueltigerBranchName
    testExample
    testAlteConfigNichtGelesen
    testUmgebungIstKeineConfig
    testExampleQuotetNamen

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
