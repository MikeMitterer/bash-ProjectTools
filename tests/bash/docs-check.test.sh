#!/usr/bin/env bash
#------------------------------------------------------------------------------
# docs-check.test.sh — Tests fuer src/bash/docs-check.sh
#
# Integrationstests: Das Script laeuft als Prozess in einem kleinen Git-Repo
# im Temp-Ordner, mit echter Config und echter Deno-Pruefung. Die Pruefregeln
# selbst testet tests/deno/docs-check.test.ts; hier geht es um Config,
# Optionen und Exit-Codes.
#
# Verwendung:
#   ./tests/bash/docs-check.test.sh --run
#   ./tests/bash/docs-check.test.sh --help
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

SCRIPT_UNDER_TEST="$(cd "$(dirname "$0")/../../src/bash" && pwd)/docs-check.sh"
readonly SCRIPT_UNDER_TEST

tests_run=0
tests_failed=0
fixture=""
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

# Vergleicht zwei Werte und meldet das Ergebnis.
#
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

# Prueft, ob die letzte Ausgabe einen Text enthaelt.
#
# Params:
#   $1 - Gesuchter Text
#   $2 - Beschreibung
assertOutputContains() {
    if [[ "${output}" == *"$1"* ]]; then report 0 "$2"; else report 1 "$2 ${YELLOW}(fehlt: '$1')${NC}"; fi
}

# Prueft, ob die letzte Ausgabe einen Text nicht enthaelt.
#
# Params:
#   $1 - Text, der fehlen muss
#   $2 - Beschreibung
assertOutputLacks() {
    if [[ "${output}" != *"$1"* ]]; then report 0 "$2"; else report 1 "$2 ${YELLOW}(gefunden: '$1')${NC}"; fi
}

# Startet das Script im Fixture; Ausgabe in ${output}, Exit-Code in ${rc}.
runScript() {
    rc=0
    output="$(cd "${fixture}" && "${SCRIPT_UNDER_TEST}" "$@" 2>&1)" || rc=$?
}

# Kleines Repo: README mit gueltigem Link, docs/ mit einer verbotenen Angabe,
# datierter Entwurf, der ausgeschlossen wird.
setupFixture() {
    fixture="$(mktemp -d "${TMPDIR:-/tmp}/docs-check-test.XXXXXX")"
    mkdir -p "${fixture}/docs/drafts"
    printf '# Demo\n\nSee [the guide](docs/guide.md).\n' > "${fixture}/README.md"
    printf '# Guide\n\nThe container runs as 99:100.\n' > "${fixture}/docs/guide.md"
    printf '# Plan\n\nInternal: 99:100.\n' > "${fixture}/docs/drafts/plan.md"
    git -C "${fixture}" init -q
    git -C "${fixture}" add -A
}

# Committet Pfade im Fixture mit festem Autor- und Commit-Datum, damit alte
# Staende ohne Warten entstehen. Das Dateidatum zaehlt fuer docs-check nicht.
#
# Params:
#   $1    - Datum, z. B. "2020-01-01T00:00:00"
#   $2... - zu committende Pfade
commitAt() {
    local when="$1"
    shift
    git -C "${fixture}" add -- "$@"
    GIT_AUTHOR_DATE="${when}" GIT_COMMITTER_DATE="${when}" \
        git -C "${fixture}" -c user.name=Test -c user.email=t@example.invalid \
        commit -q -m test -- "$@"
}

# Liest die Ausgabe von --example als Config ein.
sourceExample() {
    # shellcheck source=/dev/null
    . <(printf '%s\n' "${output}")
}

teardownFixture() {
    if [[ -n "${fixture}" && -d "${fixture}" ]]; then
        command rm -rf -- "${fixture}"
    fi
}

writeConfig() {
    cat > "${fixture}/.docs-check.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("README.md" "docs")
EXCLUDE=("docs/drafts")
FORBIDDEN=("99:100|interne IDs")
EOF
}

testOhneArgumentKommtHilfe() {
    runScript
    assertEquals "0" "${rc}" "ohne Argument: Exit-Code 0"
    assertOutputContains "--run" "ohne Argument: Hilfe mit --run"
}

testBeispielConfigIstSourcebar() {
    runScript --example
    assertEquals "0" "${rc}" "--example: Exit-Code 0"
    # shellcheck disable=SC2034  # EXCLUDE wird von der Config gesetzt
    local DOCS=() EXCLUDE=() FORBIDDEN=()
    sourceExample
    assertEquals "README.md docs" "${DOCS[*]}" "--example: README und docs/ vorgeschlagen"
    assertEquals "0" "${#FORBIDDEN[@]}" "--example: keine verbotenen Begriffe vorbelegt"
    assertOutputLacks '"docker/README.md|' "--example: ohne docker/README.md kein Vorschlag"
}

testBeispielConfigSchlaegtDockerReadmeVor() {
    mkdir -p "${fixture}/docker"
    printf '# Container\n' > "${fixture}/docker/README.md"
    git -C "${fixture}" add docker/README.md
    runScript --example
    # shellcheck disable=SC2034  # von der Config gesetzt
    local REQUIRED=()
    sourceExample
    assertEquals "README.md|docker/README.md|Container-Anleitung, Quelle der Docker-Hub-Beschreibung" \
        "${REQUIRED[0]}|${REQUIRED[1]}" "--example: docker/README.md als Pflichtdatei vorgeschlagen"
    git -C "${fixture}" rm -q --cached docker/README.md
    command rm -rf -- "${fixture}/docker"
}

testRunOhneConfigScheitert() {
    command rm -f "${fixture}/.docs-check.conf.sh"
    runScript --run
    assertEquals "1" "${rc}" "--run ohne Config: Exit-Code 1"
    assertOutputContains "--example" "--run ohne Config: Hinweis auf --example"
}

testRunMitConfigFindetVerbotenenBegriff() {
    writeConfig
    runScript --run
    assertEquals "1" "${rc}" "verbotener Begriff: Exit-Code 1"
    assertOutputContains "docs/guide.md" "verbotener Begriff: Datei genannt"
    assertOutputContains "interne IDs" "verbotener Begriff: Grund genannt"
    assertOutputLacks "docs/drafts/plan.md" "ausgeschlossener Entwurf wird nicht geprueft"
}

testRunMitPfadPrueftNurDiesen() {
    writeConfig
    runScript --run README.md
    assertEquals "0" "${rc}" "nur README.md: ohne Probleme"
    assertOutputContains "1 Dokument geprüft" "nur README.md: genau ein Dokument"
}

testConfigOptionGewinnt() {
    writeConfig
    printf '# shellcheck disable=SC2034\nDOCS=("README.md")\n' > "${fixture}/other.conf.sh"
    runScript --config other.conf.sh --run
    assertEquals "0" "${rc}" "--config: andere Config ohne verbotene Begriffe"
}

# Regulaerer Ausdruck in der Config: Backslashes und "|" kommen unveraendert
# bei der Deno-Pruefung an.
testRunMitRegulaeremAusdruck() {
    cat > "${fixture}/regex.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("docs/guide.md")
FORBIDDEN=("/\b99:\d+\b|nobody/|interne IDs")
EOF
    runScript --config regex.conf.sh --run
    assertEquals "1" "${rc}" "Muster: Exit-Code 1"
    assertOutputContains 'Verbotener Text „99:100“' "Muster: Treffer genannt"
}

# REQUIRED allein genuegt als Config; mit Pfaden bei --run bleiben die
# Pflichtdateien aussen vor.
testRequiredAusConfig() {
    printf '# shellcheck disable=SC2034\nREQUIRED=("./README.md" "docs/missing.md|im README verlinkt")\n' > "${fixture}/req.conf.sh"
    runScript --config req.conf.sh --run
    assertEquals "1" "${rc}" "REQUIRED: fehlende Pflichtdatei ergibt Exit-Code 1"
    assertOutputContains "Grund: im README verlinkt" "REQUIRED: Grund genannt"
    assertOutputContains "2 Pflichtdateien geprüft" "REQUIRED: beide Eintraege geprueft"
    runScript --config req.conf.sh --run README.md
    assertOutputLacks "Pflichtdateien" "--run mit Pfad: keine Pflichtdateien"
}

# Muster in DOCS und EXCLUDE kommen unveraendert an (keine Shell-Expansion).
testMusterInDocsUndExclude() {
    printf '# shellcheck disable=SC2034\nDOCS=("**/*.md")\nEXCLUDE=("docs/dr*")\n' > "${fixture}/glob.conf.sh"
    runScript --config glob.conf.sh --run
    assertEquals "0" "${rc}" "Muster: ohne Probleme"
    assertOutputContains "docs/guide.md" "Muster: docs/guide.md geprueft"
    assertOutputLacks "docs/drafts/plan.md" "Muster-Ausschluss: Entwurf nicht geprueft"
}

# Die Grenze fuer Hinweisboxen kommt nur aus der Config.
testMaxAlertsAusConfig() {
    printf '# Demo\n\n> [!NOTE]\n> a\n\n> [!TIP]\n> b\n' > "${fixture}/boxes.md"
    printf '# shellcheck disable=SC2034\nDOCS=("boxes.md")\n' > "${fixture}/nolimit.conf.sh"
    runScript --config nolimit.conf.sh --run
    assertOutputLacks "Hinweisboxen" "ohne MAX_ALERTS: keine Grenze"
    printf '# shellcheck disable=SC2034\nDOCS=("boxes.md")\nMAX_ALERTS=1\n' > "${fixture}/limit.conf.sh"
    runScript --config limit.conf.sh --run
    assertOutputContains "höchstens 1 (MAX_ALERTS)" "MAX_ALERTS=1: Grenze genannt"
    assertEquals "0" "${rc}" "MAX_ALERTS: zu pruefen, kein Problem"
}

# LINKS_ONLY, KNOWN_VARIABLES und SCREENSHOTS kommen aus der Config an;
# Nur-Link-Dokumente und Screenshots nur beim Lauf ueber das ganze Projekt.
# shellcheck disable=SC2016  # Backticks sind Markdown, keine Ersetzung
testNeueConfigEintraege() {
    printf '# Regeln\n\nIntern 99:100, `LIB_VAR`. Siehe [alt](docs/old.md).\n' > "${fixture}/AGENTS.md"
    printf '# Lib\n\n`LIB_VAR` setzen.\n' > "${fixture}/lib.md"
    mkdir -p "${fixture}/shots"
    printf 'png' > "${fixture}/shots/a.png"
    commitAt "2020-01-01T00:00:00" shots/a.png
    mkdir -p "${fixture}/ui"
    printf '<template>Ansicht</template>\n' > "${fixture}/ui/view.vue"
    commitAt "2020-02-01T00:00:00" ui/view.vue
    cat > "${fixture}/new.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("lib.md")
LINKS_ONLY=("AGENTS.md")
FORBIDDEN=("99:100|interne IDs")
KNOWN_VARIABLES=("LIB_VAR|aus einer Bibliothek")
SCREENSHOTS=("ui|shots|Oberflaeche")
EOF
    runScript --config new.conf.sh --run
    assertEquals "1" "${rc}" "LINKS_ONLY: toter Link ergibt Exit-Code 1"
    assertOutputContains "AGENTS.md (nur Links)" "LINKS_ONLY: Pruefart genannt"
    assertOutputLacks "interne IDs" "LINKS_ONLY: keine verbotenen Begriffe"
    assertOutputLacks "LIB_VAR" "KNOWN_VARIABLES: Variable gilt als bekannt"
    assertOutputContains "Code geändert" "SCREENSHOTS: Bild aelter als der UI-Code gemeldet"
    runScript --config new.conf.sh --run lib.md
    assertEquals "0" "${rc}" "--run mit Pfad: ohne Nur-Link-Dokumente und Screenshots"
    assertOutputLacks "Screenshots" "--run mit Pfad: keine Screenshots"
}

# DEPENDS und DEPENDS_HINT kommen aus der Config an, nur beim Lauf ueber das
# ganze Projekt. Basis nach der abhaengigen Datei geaendert und Frist vorbei:
# DEPENDS scheitert, DEPENDS_HINT bleibt ein Hinweis.
testAbhaengigkeitenAusConfig() {
    printf '# Basis\n' > "${fixture}/base.md"
    printf '# Abhaengig\n' > "${fixture}/dependent.md"
    commitAt "2020-01-01T00:00:00" base.md dependent.md
    printf '# Basis neu\n' > "${fixture}/base.md"
    commitAt "2020-02-01T00:00:00" base.md
    cat > "${fixture}/depends.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("README.md")
DEPENDS_HINT=("base.md|dependent.md|3|Uebersetzung")
EOF
    runScript --config depends.conf.sh --run
    assertEquals "0" "${rc}" "DEPENDS_HINT: ueberfaellig, aber kein Problem"
    assertOutputContains "base.md → dependent.md" "DEPENDS_HINT: Paar genannt"
    assertOutputContains "überfällig" "DEPENDS_HINT: Frist genannt"
    printf 'DEPENDS=("base.md|dependent.md|3|Uebersetzung")\nDEPENDS_HINT=()\n' >> "${fixture}/depends.conf.sh"
    runScript --config depends.conf.sh --run
    assertEquals "1" "${rc}" "DEPENDS: ueberfaellig ist ein Problem"
    runScript --config depends.conf.sh --ack dependent.md
    assertEquals "0" "${rc}" "--ack: quittiert"
    assertOutputContains "quittiert für Stand" "--ack: Stand genannt"
    runScript --config depends.conf.sh --run
    assertEquals "0" "${rc}" "--ack: Quittung hebt das Problem auf"
    assertOutputContains "quittiert am" "--ack: Quittung in der Pruefung sichtbar"
    runScript --config depends.conf.sh --run README.md
    assertEquals "0" "${rc}" "--run mit Pfad: ohne Abhaengigkeiten"
    assertOutputLacks "Abhängige Dokumente" "--run mit Pfad: keine Abhaengigkeiten"
}

# SCREENSHOTS_EXCLUDE kommt aus der Config an: Das ausgenommene Bild ist
# aelter als sein UI-Code und bleibt trotzdem ohne Hinweis; fehlt es, scheitert
# die Pruefung.
testScreenshotAusnahmenAusConfig() {
    mkdir -p "${fixture}/brand" "${fixture}/brand-ui"
    printf 'png' > "${fixture}/brand/logo.png"
    commitAt "2020-01-01T00:00:00" brand/logo.png
    printf '<template>Logo</template>\n' > "${fixture}/brand-ui/logo.vue"
    commitAt "2020-02-01T00:00:00" brand-ui/logo.vue
    cat > "${fixture}/shots.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("README.md")
SCREENSHOTS=("brand-ui|brand|Logo")
SCREENSHOTS_EXCLUDE=("brand/logo.png")
EOF
    runScript --config shots.conf.sh --run
    assertEquals "0" "${rc}" "SCREENSHOTS_EXCLUDE: altes Bild ohne Problem"
    assertOutputContains "vorhanden (ohne Altersprüfung)" "SCREENSHOTS_EXCLUDE: ausgenommen ausgewiesen"
    assertOutputLacks "Code geändert" "SCREENSHOTS_EXCLUDE: keine Altersmeldung"
    printf 'SCREENSHOTS_EXCLUDE+=("brand/gone.png")\n' >> "${fixture}/shots.conf.sh"
    runScript --config shots.conf.sh --run
    assertEquals "1" "${rc}" "SCREENSHOTS_EXCLUDE: fehlendes Bild ist ein Problem"
    assertOutputContains "brand/gone.png" "SCREENSHOTS_EXCLUDE: fehlendes Bild genannt"
}

# Das Alter gegen das Tagesdatum gibt es nicht mehr: Ein gesetzter Wert bricht ab.
testMaxScreenshotAgeEntfaellt() {
    printf '# shellcheck disable=SC2034\nDOCS=("README.md")\nMAX_SCREENSHOT_AGE_DAYS=60\n' > "${fixture}/age.conf.sh"
    runScript --config age.conf.sh --run
    assertEquals "2" "${rc}" "MAX_SCREENSHOT_AGE_DAYS: Exit-Code 2"
    assertOutputContains "entfaellt" "MAX_SCREENSHOT_AGE_DAYS: Grund genannt"
}

# CODE_VARIABLES und INTERNAL_VARIABLES kommen aus der Config an.
testCodeVariablenAusConfig() {
    mkdir -p "${fixture}/svc"
    printf 'const a = process.env.SVC_OPEN\nconst b = process.env.SVC_INNER\n' > "${fixture}/svc/app.js"
    git -C "${fixture}" add svc/app.js
    cat > "${fixture}/code.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("README.md")
CODE_VARIABLES=("svc")
INTERNAL_VARIABLES=("SVC_INNER|nur intern")
EOF
    runScript --config code.conf.sh --run
    assertEquals "1" "${rc}" "CODE_VARIABLES: undokumentierte Variable ergibt Exit-Code 1"
    assertOutputContains "SVC_OPEN" "CODE_VARIABLES: Variable genannt"
    assertOutputContains "intern: nur intern" "INTERNAL_VARIABLES: Grund genannt"
    git -C "${fixture}" rm -q --cached svc/app.js
    command rm -rf -- "${fixture}/svc"
}

# KNOWN_MAKE_TARGETS kommt aus der Config an: das genannte Target gilt als
# vorhanden, ein anderes fehlendes bleibt ein Problem.
# shellcheck disable=SC2016  # Backticks sind Markdown, keine Ersetzung
testBekannteMakeTargetsAusConfig() {
    printf 'test:\n\techo test\n' > "${fixture}/Makefile"
    printf '# Make\n\n```bash\nmake dev-up\nmake gibtsnicht\n```\n' > "${fixture}/make.md"
    git -C "${fixture}" add Makefile make.md
    cat > "${fixture}/make.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("make.md")
KNOWN_MAKE_TARGETS=("dev-up|aus MakeLib")
EOF
    runScript --config make.conf.sh --run
    assertEquals "1" "${rc}" "KNOWN_MAKE_TARGETS: anderes fehlendes Target ergibt Exit-Code 1"
    assertOutputLacks "make dev-up" "KNOWN_MAKE_TARGETS: Target gilt als vorhanden"
    assertOutputContains "make gibtsnicht" "KNOWN_MAKE_TARGETS: anderes Target weiter gemeldet"
    git -C "${fixture}" rm -q --cached Makefile make.md
    command rm -f -- "${fixture}/Makefile" "${fixture}/make.md" "${fixture}/make.conf.sh"
}

# SKILLS: docs-check startet `<paket> --skill` und prueft die Ausgabe gegen das
# Paket. Eine Option hinter einem Befehl des Pakets muss in dessen --help
# stehen, ein Name unter "Bibliotheken … Wichtig:" im Code; Optionen anderer
# Programme (grep) zaehlen nicht. Ein Name zaehlt nur, wenn die genannte
# Bibliothek ihn nach dem Laden definiert; Kommentare und die Beispiele, die
# der versionierte Renderer ausgibt (export GONE_VAR=1), zaehlen nicht.
# Vorangestellte Zuweisungen des Aufrufs gelten auch fuer --help (so prueft
# der pre-commit-Hook den vorgemerkten Stand). KNOWN_SKILL_NAMES nimmt
# Eintraege mit Grund aus, ohne Grund ist das ein Config-Fehler. Ein
# scheiternder Aufruf ist ein Problem. Mit Pfad (--run DATEI) laeuft kein
# Aufruf; SKILLS allein genuegt als Config. Eine Bibliothek, die sich beim
# Laden mit exit schuetzt, bleibt beendet (Name ungeprueft, kein Code danach);
# geladen wird die versionierte Datei, nie eine gleichnamige aus dem PATH und
# nie ein versionierter Link nach aussen und nie eine andere Datei, auf die
# ein verlinktes Elternverzeichnis umleitet. Eine als Ganzes ausgenommene
# Bibliothek wird gar nicht geladen.
# shellcheck disable=SC2016  # Backticks sind Markdown, keine Ersetzung
testSkillAusgabeGegenPaket() {
    mkdir -p "${fixture}/bin"
    cat > "${fixture}/bin/demo" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --skill)
        cat <<'MD'
# demo

Demo-Paket. Alle Optionen eines Befehls: `<befehl> --help`.

## Befehle

- `demo-tool` (liest): Etwas zeigen. Wann: schnell mit `--fast`, alt mit `--gone`, vorgemerkt mit `--staged`.

## Beispiele

```sh
demo-tool --fast                # schnell
demo-tool --gone | grep -v x    # alt
demo --version                  # Version
export GONE_VAR=1               # Beispiel mit einer Variablen, die es nicht mehr gibt
```

## Bibliotheken

- `demo.lib.sh`: Hilfen. Wann: immer. Wichtig: `presentFn`, `goneFn`, `PRESENT_VAR`, `GONE_VAR`
- `guard.lib.sh`: Geschuetzt. Wann: nur mit Freigabe. Wichtig: `guardFn`
- `link.lib.sh`: Verweist nach aussen. Wann: nie. Wichtig: `linkFn`
- `inner.lib.sh`: Liegt in lib/. Wann: nie. Wichtig: `innerFn`
MD
        ;;
    --help) echo "usage: demo [--help] [--version] [--skill]" ;;
    *) echo "unbekannt: ${1:-}" >&2; exit 3 ;;
esac
EOF
    cat > "${fixture}/bin/demo-tool" <<'EOF'
#!/usr/bin/env bash
# --staged nennt die Hilfe nur mit der Zuweisung DEMO_STAGE=1 aus dem
# SKILLS-Aufruf, genau mit diesem Wert (ohne Anfuehrungszeichen)
staged=""
[[ "${DEMO_STAGE:-}" == 1 ]] && staged="[--staged]"
echo "usage: demo-tool [--fast] ${staged} [-h | --help]"
EOF
    chmod +x "${fixture}/bin/demo" "${fixture}/bin/demo-tool"
    printf '# goneFn gibt es nicht mehr\npresentFn() { :; }\nPRESENT_VAR=1\n' > "${fixture}/demo.lib.sh"
    printf 'touch guard-load.marker\n[[ -n "${GUARD_OK:-}" ]] || exit 12\ntouch guard.marker\nguardFn() { :; }\n' > "${fixture}/guard.lib.sh"
    # Versionierter Link auf eine Datei ausserhalb des Repos: darf nie geladen werden
    printf 'touch link.marker\nlinkFn() { :; }\n' > "${fixture}/../outside-${fixture##*/}.lib.sh"
    ln -s "../outside-${fixture##*/}.lib.sh" "${fixture}/link.lib.sh"
    # lib/inner.lib.sh ist versioniert; danach leitet ein Link lib -> scratch
    # im Arbeitsbaum auf eine unversionierte Datei im Repo um
    mkdir -p "${fixture}/lib" "${fixture}/scratch"
    printf '# definiert innerFn nicht\n' > "${fixture}/lib/inner.lib.sh"
    printf 'touch inner.marker\ninnerFn() { :; }\n' > "${fixture}/scratch/inner.lib.sh"
    # Gleichnamige, nicht versionierte Bibliothek im PATH: darf nie geladen werden
    mkdir -p "${fixture}/fakepath"
    printf 'touch path.marker\ngoneFn() { :; }\nGONE_VAR=1\n' > "${fixture}/fakepath/demo.lib.sh"
    # -f: auch mit einem globalen Ignore fuer bin/ versioniert (der Renderer
    # bin/demo nennt goneFn und darf die Pruefung nicht bestehen lassen)
    git -C "${fixture}" add -f bin demo.lib.sh guard.lib.sh link.lib.sh lib/inner.lib.sh
    command rm -rf -- "${fixture}/lib"
    ln -s scratch "${fixture}/lib"
    assertEquals "bin/demo" "$(git -C "${fixture}" ls-files bin/demo)" "SKILLS: Renderer ist versioniert"
    # Projekt ohne --skill: kein SKILLS-Eintrag, kein Aufruf, kein Abschnitt
    printf '# shellcheck disable=SC2034\nDOCS=("README.md")\n' > "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertOutputLacks "Skill-Ausgabe" "ohne SKILLS: kein Abschnitt und keine Zaehlung"

    cat > "${fixture}/skill.conf.sh" <<'EOF'
# shellcheck disable=SC2034
DOCS=("README.md")
SKILLS=("DEMO_STAGE=\"1\" bin/demo --skill|Beschreibung fuer Agenten")
EOF
    PATH="${fixture}/fakepath:${PATH}" runScript --config skill.conf.sh --run
    assertEquals "1" "${rc}" "SKILLS: veraltete Option und Name ergeben Exit-Code 1"
    assertEquals "no" "$([[ -e "${fixture}/path.marker" ]] && echo yes || echo no)" \
        "SKILLS: gleichnamige Bibliothek aus dem PATH nicht geladen"
    assertOutputContains "guard.lib.sh\` lässt sich nicht laden" "SKILLS: Abbruch beim Laden als ungeprueft gemeldet"
    assertEquals "no" "$([[ -e "${fixture}/guard.marker" ]] && echo yes || echo no)" \
        "SKILLS: Code nach dem exit der Bibliothek laeuft nicht"
    assertEquals "no" "$([[ -e "${fixture}/link.marker" ]] && echo yes || echo no)" \
        "SKILLS: versionierter Link nach aussen nicht geladen"
    assertOutputContains "link.lib.sh\` ist ein Link" "SKILLS: Link als Problem gemeldet"
    assertEquals "no" "$([[ -e "${fixture}/inner.marker" ]] && echo yes || echo no)" \
        "SKILLS: Umleitung ueber verlinktes Elternverzeichnis nicht geladen"
    assertOutputContains "inner.lib.sh\` ist ein Link" "SKILLS: Umleitung als Problem gemeldet"
    assertOutputLacks "demo-tool --staged" "SKILLS: Zuweisungen (auch zitiert) gelten auch fuer --help"
    assertOutputContains "bin/demo --skill" "SKILLS: Ausgabe als eigenes Dokument genannt"
    assertOutputContains "demo-tool --gone" "SKILLS: Option fehlt in --help des Befehls"
    assertOutputContains "goneFn" "SKILLS: Name fehlt im Code"
    assertOutputContains "GONE_VAR" "SKILLS: Beispiel des Renderers gilt nicht als Definition"
    assertOutputLacks "PRESENT_VAR" "SKILLS: Variable der Bibliothek gilt"
    assertOutputLacks "demo-tool --fast" "SKILLS: Option aus --help gilt"
    assertOutputLacks "presentFn" "SKILLS: Name aus dem Code gilt"
    assertOutputLacks "demo --version" "SKILLS: Option des Pakets selbst aus seiner --help"
    assertOutputLacks "grep -v" "SKILLS: Optionen fremder Programme zaehlen nicht"

    cat >> "${fixture}/skill.conf.sh" <<'EOF'
KNOWN_SKILL_NAMES=(
    "demo-tool --gone|reicht demo-tool an ein anderes Werkzeug weiter"
    "goneFn|kommt aus einer fremden Bibliothek"
    "GONE_VAR|setzt der Aufrufer selbst"
    "link.lib.sh|Test: Link als ganze Datei ausgenommen, wird nicht geladen"
    "inner.lib.sh|Test: umgeleitete Datei ausgenommen, wird nicht geladen"
)
# GUARD_OK gibt guard.lib.sh die Voraussetzung, die es beim Laden verlangt
SKILLS=("GUARD_OK=1 DEMO_STAGE=\"1\" bin/demo --skill|Beschreibung fuer Agenten")
EOF
    runScript --config skill.conf.sh --run
    assertEquals "0" "${rc}" "KNOWN_SKILL_NAMES: Ausnahmen mit Grund greifen"
    command rm -f -- "${fixture}/guard.marker" "${fixture}/guard-load.marker"

    # Eine Bibliothek, die nur in ihrem Einsatzumfeld laedt, als Ganzes
    # ausnehmen: Sie wird dann gar nicht geladen
    printf 'SKILLS=("DEMO_STAGE=\\"1\\" bin/demo --skill|ohne Freigabe")\nKNOWN_SKILL_NAMES+=("guard.lib.sh|laedt nur mit Freigabe")\n' \
        >> "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertEquals "0" "${rc}" "KNOWN_SKILL_NAMES: Dateiname nimmt alle Namen der Bibliothek aus"
    assertEquals "no" "$([[ -e "${fixture}/guard-load.marker" ]] && echo yes || echo no)" \
        "KNOWN_SKILL_NAMES: ausgenommene Bibliothek wird nicht geladen"

    printf 'KNOWN_SKILL_NAMES=("goneFn")\n' >> "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertEquals "2" "${rc}" "KNOWN_SKILL_NAMES: Eintrag ohne Grund ergibt Exit-Code 2"

    printf 'KNOWN_SKILL_NAMES=()\nSKILLS=("bin/demo --kaputt|scheitert")\n' >> "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertEquals "1" "${rc}" "SKILLS: scheiternder Aufruf ergibt Exit-Code 1"
    assertOutputContains "Exit-Code 3" "SKILLS: scheiternder Aufruf nennt den Exit-Code"

    runScript --config skill.conf.sh --run README.md
    assertOutputLacks "bin/demo" "SKILLS: mit Pfad laeuft kein Aufruf"

    printf '# shellcheck disable=SC2034\nSKILLS=("bin/demo --skill|nur Skill")\n' > "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertOutputContains "bin/demo --skill" "SKILLS allein: Aufruf wird geprueft"
    assertOutputLacks "ohne DOCS" "SKILLS allein: kein Abbruch wegen fehlender DOCS"

    git -C "${fixture}" rm -q -r --cached bin demo.lib.sh guard.lib.sh link.lib.sh lib/inner.lib.sh
    command rm -rf -- "${fixture}/bin" "${fixture}/demo.lib.sh" "${fixture}/guard.lib.sh" \
        "${fixture}/link.lib.sh" "${fixture}/../outside-${fixture##*/}.lib.sh" "${fixture}/fakepath" \
        "${fixture}/lib" "${fixture}/scratch" \
        "${fixture}"/*.marker "${fixture}/skill.conf.sh"
}

# SKILLS mit Unterbefehlen: Eine Zeile "- `<paket> <befehl>`" unter "## Befehle"
# fuehrt zu `<paket> <befehl> --help`; Optionen hinter `<paket> <befehl>` zaehlen
# gegen diese Hilfe, nicht gegen die des Pakets. Das Paket zeigt seine Beispiele
# in der eigenen --help (wie devtools); eine falsche Option darf sich dort nicht
# selbst bestaetigen. Einen Unterbefehl, dessen --help scheitert, gibt es nicht.
# Bei Befehlen aus mehreren Woertern gewinnt der laengste (`sub cfg set` vor
# `sub cfg`). Eine Bibliothek mit "(Python)" wird mit den Zuweisungen des
# Aufrufs importiert; jeder Name hinter "Wichtig:" muss ein Attribut des Moduls sein.
# shellcheck disable=SC2016  # Backticks sind Markdown, keine Ersetzung
testSkillUnterbefehlGegenEigeneHilfe() {
    mkdir -p "${fixture}/bin"
    cat > "${fixture}/bin/sub" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --skill)
        cat <<'MD'
# sub

## Befehle

- `sub run` (schreibt): Etwas tun. Wann: schnell mit `--fast`, alt mit `--slow`.
- `sub gone` (liest): Gibt es nicht mehr.
- `sub cfg` (liest): Einstellungen zeigen.
- `sub cfg set` (schreibt): Einstellung setzen.

## Beispiele

```sh
sub run --fast      # schnell
sub run --bogus     # falsch
sub --version       # Version
sub cfg set --key x # setzen
sub cfg set --wrong # falsch
```

## Bibliotheken

- `subpkg` (Python): Hilfen. Wann: immer. Wichtig: `Present`, `Gone`
- `nopkg` (Python): Fehlt. Wann: nie. Wichtig: `Thing`
MD
        ;;
    --help) printf 'usage: sub [--help] [--version] [--skill] {run,cfg}\n\n  sub run --fast\n  sub run --bogus\n  sub run --slow\n  sub cfg set --wrong\n' ;;
    run) [[ "${2:-}" == --help ]] && echo "usage: sub run [--fast] [-h | --help]" ;;
    cfg)
        case "${2:-}" in
            --help) echo "usage: sub cfg {set} [-h | --help]" ;;
            set) [[ "${3:-}" == --help ]] && echo "usage: sub cfg set [--key KEY] [-h | --help]" ;;
            *) exit 2 ;;
        esac
        ;;
    *) echo "unbekannt: ${1:-}" >&2; exit 2 ;;
esac
EOF
    chmod +x "${fixture}/bin/sub"
    mkdir -p "${fixture}/pylib/subpkg"
    printf 'Present = 1\n' > "${fixture}/pylib/subpkg/__init__.py"
    git -C "${fixture}" add -f bin/sub pylib
    printf '# shellcheck disable=SC2034\nSKILLS=("PYTHONPATH=pylib bin/sub --skill|Unterbefehle")\n' > "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertEquals "1" "${rc}" "Unterbefehl: falsche Option und fehlender Befehl ergeben Exit-Code 1"
    assertOutputContains "sub run --bogus" "Unterbefehl: Option im Beispiel gegen sub run --help"
    assertOutputContains "sub run --slow" "Unterbefehl: Option unter Befehle gegen sub run --help"
    assertOutputContains "sub gone --help" "Unterbefehl: scheiternde Hilfe gemeldet"
    assertOutputLacks "sub run --fast" "Unterbefehl: Option aus sub run --help gilt"
    assertOutputLacks "sub --version" "Unterbefehl: Option des Pakets weiter aus seiner --help"
    assertOutputContains "sub cfg set --wrong" "Unterbefehl: laengster Befehl, Option fehlt in sub cfg set --help"
    assertOutputLacks "--key" "Unterbefehl: laengster Befehl gewinnt, --key aus sub cfg set --help"
    assertOutputContains "\`Gone\` steht unter" "Python: fehlendes Attribut gemeldet"
    assertOutputLacks "\`Present\`" "Python: vorhandenes Attribut gilt (PYTHONPATH aus dem Aufruf)"
    assertOutputContains "\`nopkg\` lässt sich nicht laden" "Python: Modul ohne Import gemeldet"
    assertOutputLacks "liegt aber nicht versioniert" "Python: kein Fehlbefund nofile"

    git -C "${fixture}" rm -q -r --cached bin pylib
    command rm -rf -- "${fixture}/bin" "${fixture}/pylib" "${fixture}/skill.conf.sh"
}

# SKILLS auf Englisch (fehlende oder veraltete Uebersetzung des Pakets): "## Commands",
# "## Libraries" und "Important:" werden geprueft wie "## Befehle", "## Bibliotheken"
# und "Wichtig:". Eine Ausgabe ganz ohne Befehlsabschnitt meldet einen Hinweis,
# nicht stillschweigend „in Ordnung“, aber auch keinen Fehler: Manche Pakete
# haben bewusst keine Befehle fuer Agenten (agent-lessons, R1-F1).
# shellcheck disable=SC2016  # Backticks sind Markdown, keine Ersetzung
testSkillEnglischeAusgabe() {
    mkdir -p "${fixture}/bin" "${fixture}/pylib/engpkg"
    cat > "${fixture}/bin/eng" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --skill)
        cat <<'MD'
# eng

## Commands

- `eng run` (writes): Do something. When: fast with `--fast`.

## Examples

```sh
eng run --bogus     # wrong
```

## Libraries

- `engpkg` (Python): Helpers. When: always. Important: `Present`, `Missing`
MD
        ;;
    --plain) printf '# eng\n\nNo sections here.\n' ;;
    --help) printf 'usage: eng [--help] [--skill] {run}\n\n  eng run --bogus\n' ;;
    run) [[ "${2:-}" == --help ]] && echo "usage: eng run [--fast] [-h | --help]" ;;
    *) exit 2 ;;
esac
EOF
    chmod +x "${fixture}/bin/eng"
    printf 'Present = 1\n' > "${fixture}/pylib/engpkg/__init__.py"
    git -C "${fixture}" add -f bin/eng pylib
    printf '# shellcheck disable=SC2034\nSKILLS=("PYTHONPATH=pylib bin/eng --skill|englisch")\n' > "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertEquals "1" "${rc}" "englisch: Befunde ergeben Exit-Code 1"
    assertOutputContains "eng run --bogus" "englisch: Option gegen eng run --help"
    assertOutputContains "\`Missing\`" "englisch: Name hinter Important: gegen das Modul"
    assertOutputLacks "\`Present\`" "englisch: vorhandener Name gilt"

    printf '# shellcheck disable=SC2034\nSKILLS=("bin/eng --plain|ohne Abschnitte")\n' > "${fixture}/skill.conf.sh"
    runScript --config skill.conf.sh --run
    assertEquals "0" "${rc}" "ohne Befehlsabschnitt: Hinweis, kein Fehler (Exit-Code 0)"
    assertOutputContains "## Befehle" "ohne Befehlsabschnitt: nennt das erwartete Format"
    assertOutputContains "1 Hinweis" "ohne Befehlsabschnitt: als Hinweis gezaehlt"

    git -C "${fixture}" rm -q -r --cached bin pylib
    command rm -rf -- "${fixture:?}/bin" "${fixture:?}/pylib" "${fixture:?}/skill.conf.sh"
}

# Entwurf ausserhalb des Repos am spaeteren Ort pruefen (--as): Der Link stimmt nur
# von README.md aus, nicht vom Ort des Entwurfs. Ohne genau eine Datei bricht --as ab.
testEntwurfMitAsAmSpaeterenOrt() {
    writeConfig
    local draft
    draft="$(mktemp "${TMPDIR:-/tmp}/docs-check-entwurf.XXXXXX")"
    printf '# Demo neu\n\nSee [the guide](docs/guide.md).\n' > "${draft}"
    runScript --run --as README.md "${draft}"
    assertEquals "0" "${rc}" "--as: Entwurf am spaeteren Ort ohne Probleme"
    assertOutputContains "README.md (Entwurf" "--as: Ausgabe nennt Ort und Entwurf"
    assertOutputLacks "Unbekannte Option" "--as: Option bekannt"

    runScript --run --as README.md "${draft}" README.md
    assertEquals "1" "${rc}" "--as mit zwei Dateien: Exit-Code 1"
    assertOutputContains "--as braucht genau eine Datei" "--as mit zwei Dateien: Meldung"
    assertOutputLacks "docs-check.ts" "--as mit zwei Dateien: keine interne Aufrufzeile"

    runScript --run --as
    assertEquals "1" "${rc}" "--as ohne Ort: Exit-Code 1"
    assertOutputContains "--as braucht" "--as ohne Ort: Meldung"

    runScript --run --as "" README.md
    assertEquals "1" "${rc}" "--as mit leerem Ort: Exit-Code 1"
    assertOutputContains "--as braucht" "--as mit leerem Ort: Meldung"

    runScript --as README.md "${draft}"
    assertEquals "1" "${rc}" "--as ohne --run: Exit-Code 1"
    assertOutputContains "--as braucht genau eine Datei hinter --run" "--as ohne --run: Meldung"

    runScript --help
    assertOutputContains "--as" "--help: Option --as"
    assertOutputContains "--as README.md" "--help: Beispiel mit --as unter Hints"
    command rm -f -- "${draft}"
}

testUngueltigerAusdruckBrichtAb() {
    printf '# shellcheck disable=SC2034\nDOCS=("README.md")\nFORBIDDEN=("/[/")\n' > "${fixture}/broken.conf.sh"
    runScript --config broken.conf.sh --run
    assertEquals "2" "${rc}" "ungueltiges Muster: Exit-Code 2"
    assertOutputContains "ungültiger regulärer Ausdruck" "ungueltiges Muster: Meldung"
}

testClithemeOhneExportDenoNenntInstallation() {
    writeConfig
    # clitheme vor 0.14.0 kennt export --deno nicht und endet wie argparse mit Exit 2;
    # alle anderen Aufrufe gehen an das echte clitheme.
    local real
    real="$(command -v clitheme)"
    mkdir -p "${fixture}/oldtheme"
    # shellcheck disable=SC2016  # $2 und $@ gehoeren in den Stub, nicht in diesen Test
    printf '#!/usr/bin/env bash\nif [[ "${2:-}" == --deno ]]; then echo "invalid choice" >&2; exit 2; fi\nexec %q "$@"\n' \
        "${real}" > "${fixture}/oldtheme/clitheme"
    chmod +x "${fixture}/oldtheme/clitheme"
    PATH="${fixture}/oldtheme:${PATH}" runScript --run
    assertEquals "1" "${rc}" "clitheme ohne export --deno: Exit-Code 1"
    assertOutputContains "clitheme ab 0.14.0 fehlt" "clitheme ohne export --deno: Befund"
    assertOutputContains "pipx install git+https://github.com/MikeMitterer/python-clitheme.git" \
        "clitheme ohne export --deno: Installationsbefehl"
    assertOutputContains "pipx upgrade mmit-clitheme" "clitheme ohne export --deno: Aktualisieren"
    command rm -rf -- "${fixture}/oldtheme"
}

runAll() {
    if ! command -v deno >/dev/null 2>&1; then
        echo -e "${RED}Fehler:${NC} Deno nicht gefunden, Tests uebersprungen." >&2
        return 1
    fi
    setupFixture

    echo
    echo -e "${LIGHT_BLUE}docs-check.sh${NC}"
    echo

    testOhneArgumentKommtHilfe
    testBeispielConfigIstSourcebar
    testBeispielConfigSchlaegtDockerReadmeVor
    testRunOhneConfigScheitert
    testRunMitConfigFindetVerbotenenBegriff
    testRunMitPfadPrueftNurDiesen
    testConfigOptionGewinnt
    testRunMitRegulaeremAusdruck
    testUngueltigerAusdruckBrichtAb
    testEntwurfMitAsAmSpaeterenOrt
    testMaxAlertsAusConfig
    testRequiredAusConfig
    testMusterInDocsUndExclude
    testNeueConfigEintraege
    testAbhaengigkeitenAusConfig
    testScreenshotAusnahmenAusConfig
    testMaxScreenshotAgeEntfaellt
    testCodeVariablenAusConfig
    testBekannteMakeTargetsAusConfig
    testSkillAusgabeGegenPaket
    testSkillUnterbefehlGegenEigeneHilfe
    testSkillEnglischeAusgabe
    testClithemeOhneExportDenoNenntInstallation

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
