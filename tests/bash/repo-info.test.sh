#!/usr/bin/env bash
#------------------------------------------------------------------------------
# repo-info.test.sh — Tests fuer src/bash/repo-info.sh
#
# Integrationstests in Wegwerf-Repos: SSH-, HTTPS- und fehlender Remote,
# Zugangsdaten in der Adresse, ein naeherer deploy-Tag neben dem v-Tag und
# boesartige Werte, die in Makefile-Rezepten nichts ausfuehren duerfen.
#
# Verwendung:
#   ./tests/bash/repo-info.test.sh --run
#   ./tests/bash/repo-info.test.sh --help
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

SCRIPT_UNDER_TEST="$(cd "$(dirname "$0")/../../src/bash" && pwd)/repo-info.sh"
readonly SCRIPT_UNDER_TEST

readonly NO_REMOTE="kein Remote origin mit http-Adresse: git remote add origin URL"
# Zeichen, die auch ungequotet in einem Rezept harmlos sind.
readonly SAFE_TEXT='^[A-Za-z0-9._:/+~ -]+$'
readonly NO_TAG="vX.Y.Z"

tests_run=0
tests_failed=0
fixture=""
repo=""
output=""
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

setupRepo() {
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/repo-info-test.XXXXXX")"
    fixture="$(cd "${fixture}" && pwd -P)"
    repo="${fixture}/project"
    git init -q -b master "${repo}"
    git -C "${repo}" config user.name Test
    git -C "${repo}" config user.email test@example.invalid
    git -C "${repo}" config core.hooksPath "${fixture}/no-hooks"
    git -C "${repo}" commit -q --allow-empty -m "chore: Start"
}

teardownRepo() {
    if [[ -n "${fixture}" && -d "${fixture}" ]]; then
        command rm -rf -- "${fixture}"
    fi
    fixture=""
}

# Startet repo-info im Repo mit BashLib; stdout in ${output}, Exit in ${rc}.
runInfo() {
    rc=0
    output="$(cd "${repo}" && BASH_LIBS="${BASH_LIBS}" "${SCRIPT_UNDER_TEST}" "$@" 2>/dev/null)" || rc=$?
}

setRemote() {
    git -C "${repo}" remote remove origin 2>/dev/null || true
    git -C "${repo}" remote add origin "$1"
}

testUrl() {
    setupRepo
    local case_ remote expected
    for case_ in \
        "git@github.com:MikeMitterer/bash-ProjectTools.git|https://github.com/MikeMitterer/bash-ProjectTools" \
        "git@github.com:owner/repo|https://github.com/owner/repo" \
        "https://github.com/owner/repo.git|https://github.com/owner/repo" \
        "https://user:geheim@github.com/owner/repo.git|https://github.com/owner/repo" \
        "ssh://git@git.example.org:2222/team/tool.git|https://git.example.org/team/tool"; do
        remote="${case_%%|*}"
        expected="${case_#*|}"
        setRemote "${remote}"
        runInfo --url
        assertEquals "0|${expected}" "${rc}|${output}" "--url: ${remote}"
    done
    teardownRepo
}

testUrlOhneRemote() {
    setupRepo
    runInfo --url
    assertEquals "1|${NO_REMOTE}" "${rc}|${output}" "--url ohne Remote: Ersatz, Exit 1"
    teardownRepo
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/repo-info-test.XXXXXX")"
    repo="${fixture}"
    runInfo --url
    assertEquals "1|${NO_REMOTE}" "${rc}|${output}" "--url ausserhalb eines Repos: Ersatz, Exit 1"
    teardownRepo
}

testUrlBoesartig() {
    setupRepo
    setRemote "https://github.com/owner/repo\$(touch \"${fixture}/PWNED\").git"
    runInfo --url
    assertEquals "1|${NO_REMOTE}" "${rc}|${output}" "--url mit \$(…): Ersatz, Exit 1"
    local -r makefile="${fixture}/Makefile"
    # shellcheck disable=SC2016  # $(…) ist hier Make-Syntax, nicht Shell
    printf 'URL := $(shell "%s" --url)\nall:\n\t@echo "$(URL)"\n' "${SCRIPT_UNDER_TEST}" > "${makefile}"
    (cd "${repo}" && make -s -f "${makefile}" >/dev/null 2>&1)
    assertEquals "no" "$([[ -e "${fixture}/PWNED" ]] && echo yes || echo no)" \
        "--url im Makefile-Rezept: nichts ausgefuehrt"
    teardownRepo
}

# Nur http(s)-Adressen gelten; lokale und file://-Remotes ergeben den Ersatz.
testUrlNurHttp() {
    setupRepo
    local remote
    for remote in "/srv/git/r.git" "file:///srv/r.git" "../nachbar.git"; do
        setRemote "${remote}"
        runInfo --url
        assertEquals "1|${NO_REMOTE}" "${rc}|${output}" "--url ${remote}: Ersatz, Exit 1"
    done
    setRemote "http://git.example.org/team/tool.git"
    runInfo --url
    assertEquals "0|http://git.example.org/team/tool" "${rc}|${output}" "--url http://: bleibt http"
    teardownRepo
}

# Der Ersatz steht auch ungequotet harmlos in einem Rezept (Folgetickets binden
# die Werte so ein) und besteht nur aus Zeichen der Positivliste.
testErsatzUngequotetImRezept() {
    setupRepo
    local text
    for text in "${NO_REMOTE}" "${NO_TAG}"; do
        if [[ "${text}" =~ ${SAFE_TEXT} ]]; then
            report 0 "Ersatz '${text}': nur harmlose Zeichen"
        else
            report 1 "Ersatz '${text}': nur harmlose Zeichen"
        fi
    done
    local -r makefile="${fixture}/Makefile"
    # shellcheck disable=SC2016  # $(…) ist hier Make-Syntax, nicht Shell
    printf 'URL := $(shell "%s" --url)\nTAG := $(shell "%s" --release-tag)\nall:\n\t@echo Repo: $(URL) Tag: $(TAG)\n' \
        "${SCRIPT_UNDER_TEST}" "${SCRIPT_UNDER_TEST}" > "${makefile}"
    rc=0
    output="$(cd "${repo}" && make -s -f "${makefile}" 2>&1)" || rc=$?
    assertEquals "0|Repo: ${NO_REMOTE} Tag: ${NO_TAG}" "${rc}|${output}" "Ersatz ungequotet im Rezept: make Exit 0"
    teardownRepo
}

testReleaseTag() {
    setupRepo
    git -C "${repo}" tag -a v0.1.0 -m "Erstes Release"
    git -C "${repo}" commit -q --allow-empty -m "feat: Mehr"
    git -C "${repo}" tag -a "v0.2.0+261105.1713.51c76" -m "Zweites Release"
    git -C "${repo}" commit -q --allow-empty -m "chore: Deploy"
    git -C "${repo}" tag deploy-2026-11
    runInfo --release-tag
    assertEquals "0|v0.2.0+261105.1713.51c76" "${rc}|${output}" "--release-tag: v-Tag, nicht der naehere deploy-Tag"
    teardownRepo
}

testReleaseTagOhneTag() {
    setupRepo
    git -C "${repo}" tag deploy-2026-11
    runInfo --release-tag
    assertEquals "1|${NO_TAG}" "${rc}|${output}" "--release-tag ohne v-Tag: Ersatz, Exit 1"
    teardownRepo
}

testReleaseTagBoesartig() {
    setupRepo
    git -C "${repo}" tag "v1\$(touch\${IFS}PWNED)"
    runInfo --release-tag
    assertEquals "1|${NO_TAG}" "${rc}|${output}" "--release-tag mit \$(…): Ersatz, Exit 1"
    assertEquals "no" "$([[ -e "${repo}/PWNED" ]] && echo yes || echo no)" "--release-tag: nichts ausgefuehrt"
    teardownRepo
}

# Beide Werte in einem Aufruf (ein Start statt zwei fuer make hints): erst die
# URL, dann der Tag, je eine Zeile, gleich in welcher Reihenfolge die Optionen
# stehen; fehlt ein Wert, steht dessen Ersatz in seiner Zeile und Exit ist 1.
# Ein Makefile trennt beide wie in docs/tools/repo-info.md: Der Tag ist immer
# ein Wort und steht zuletzt.
testUrlUndTagZusammen() {
    setupRepo
    local -r makefile="${fixture}/Makefile"
    # shellcheck disable=SC2016  # $(…) ist hier Make-Syntax, nicht Shell
    printf 'REPO_INFO := $(shell "%s" --url --release-tag)\nRELEASE_TAG := $(lastword $(REPO_INFO))\nREPO_URL := $(filter-out $(RELEASE_TAG),$(REPO_INFO))\nall:\n\t@echo "[$(REPO_URL)] [$(RELEASE_TAG)]"\n' \
        "${SCRIPT_UNDER_TEST}" > "${makefile}"

    runInfo --url --release-tag
    assertEquals "1|${NO_REMOTE}"$'\n'"${NO_TAG}" "${rc}|${output}" "--url --release-tag ohne Remote und Tag: Ersatz je Zeile, Exit 1"
    assertEquals "[${NO_REMOTE}] [${NO_TAG}]" "$(cd "${repo}" && make -s -f "${makefile}" 2>&1)" \
        "Makefile trennt beide Ersatztexte"

    setRemote "git@github.com:owner/repo.git"
    runInfo --release-tag --url
    assertEquals "1|https://github.com/owner/repo"$'\n'"${NO_TAG}" "${rc}|${output}" "--release-tag --url ohne Tag: erst URL, dann Ersatz, Exit 1"

    git -C "${repo}" tag -a "v0.2.0+261105.1713.51c76" -m "Release"
    runInfo -t -u
    assertEquals "0|https://github.com/owner/repo"$'\n'"v0.2.0+261105.1713.51c76" "${rc}|${output}" "-t -u: erst URL, dann Tag, Exit 0"
    assertEquals "[https://github.com/owner/repo] [v0.2.0+261105.1713.51c76]" "$(cd "${repo}" && make -s -f "${makefile}" 2>&1)" \
        "Makefile trennt URL und Tag"
    teardownRepo
}

testAufruf() {
    setupRepo
    runInfo
    assertEquals "0" "${rc}" "ohne Argument: Exit 0"
    if [[ "${output}" == *"--release-tag"* ]]; then report 0 "ohne Argument: Hilfe"; else report 1 "ohne Argument: Hilfe"; fi
    runInfo --help
    assertEquals "0" "${rc}" "--help: Exit 0"
    runInfo --bogus
    assertEquals "2" "${rc}" "unbekannte Option: Exit 2"
    teardownRepo
}

runAll() {
    echo
    echo -e "${LIGHT_BLUE}repo-info${NC}"
    echo

    testUrl
    testUrlOhneRemote
    testUrlBoesartig
    testUrlNurHttp
    testErsatzUngequotetImRezept
    testReleaseTag
    testReleaseTagOhneTag
    testReleaseTagBoesartig
    testUrlUndTagZusammen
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
