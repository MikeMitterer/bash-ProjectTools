#!/usr/bin/env bash
#------------------------------------------------------------------------------
# npm-publish.sh — Veroeffentlicht ein npm-Paket und raeumt die bekannten
# Stolperstellen aus dem Weg
#
# Das Script verantwortet den **ganzen** Vorgang: anmelden, pruefen,
# hochladen, nachsehen. Es ersetzt das blosse `npm publish` im Makefile, weil
# dessen Fehlermeldungen regelmaessig auf die falsche Faehrte fuehren.
#
# Drei Fallen, die es abraeumt:
#
# 1. **Nicht angemeldet.** Bei einem privaten Paket antwortet die Registry mit
#    `404 Not Found` statt `401` — sie verraet dessen Existenz nicht. Die
#    Meldung zeigt dann auf den Paketnamen statt auf den abgelaufenen Token.
# 2. **Version liegt schon oben.** Der haeufigste Grund fuers Scheitern, und
#    einer, der sich vorher beantworten laesst statt hinterher.
# 3. **`409 Conflict — Failed to save packument`.** Registry-seitig und meist
#    voruebergehend. Der beigefuegte Erklaerungstext („vorheriges Paket noch
#    nicht verarbeitet") passt fast nie. Hier wird stattdessen nachgesehen, ob
#    es trotz des Fehlers oben liegt, und andernfalls erneut versucht.
#
# **Die Eigenschaften, die beim Bauen Blut gekostet haben** — jede einzelne
# war eine echte Fehlfunktion, keine Vorsichtsmassnahme:
#
# - **stdout des Uploads bleibt unangetastet.** `npm` bricht seine OTP-Abfrage
#   ab, sobald `stdin` **oder** `stdout` kein TTY ist (npm 11,
#   `lib/utils/auth.js:10`). Ein `output="$(npm publish)"` schaltet damit die
#   Zwei-Faktor-Anmeldung stumm ab. Eingefangen wird deshalb **nur stderr** —
#   dort und ausschliesslich dort stehen npms Fehlerzeilen.
# - **Erkannt wird der exakte Fehlercode `E409`,** nicht die Zeichenfolge
#   `409` irgendwo in der Ausgabe. Ein Paket namens `pkg409` oder eine URL mit
#   dieser Ziffernfolge loeste sonst Wiederholungen fuer einen fremden Fehler
#   aus. Einen eigenen Prozess-Exit-Code je HTTP-Status gibt es nicht: npm
#   endet bei jedem HTTP-Fehler mit 1.
# - **„nicht vorhanden" und „nicht feststellbar" sind zwei Zustaende.** Faellt
#   die Registry-Abfrage aus, darf niemand „ist noch frei" oder „liegt nicht
#   oben" behaupten — das erste ist eine falsche Freigabe, das zweite verkennt
#   einen geglueckten Upload. Dasselbe gilt fuer eine unlesbare Antwort und
#   fuer `E404`: Bei einem privaten Paket bedeutet 404 „gibt es nicht **oder**
#   du darfst nicht" — genau die Verschleierung aus Punkt 1. Beide zaehlen
#   deshalb als *unbekannt*, nicht als *frei*.
# - **Ein Ziel fuer alle Schritte.** Ein `--registry` unter den
#   weitergereichten Argumenten aendert sonst nur den Upload, waehrend
#   Anmeldung, Vor- und Nachpruefung gegen die alte Registry laufen und
#   Fragen ueber ein Paket beantworten, das gar nicht gemeint ist.
# - **Weitergereicht wird nur eine Positivliste.** Alles andere wird
#   abgelehnt, statt still danebenzugreifen. Eine Sperrliste ist bei jedem
#   npm-Update potenziell unvollstaendig, und was durchrutscht, faellt mit
#   einer **falschen Erfolgsmeldung** aus: `npm publish ./anderes-paket` lud
#   ein anderes Paket hoch als das gepruefte, `--dry-run` gar keines — beide
#   Male meldete der Wrapper das gepruefte als veroeffentlicht.
# - **Wiederholt wird nur ohne Lifecycle-Scripte.** Jeder neue Versuch startet
#   `npm publish` komplett neu, samt `prepublishOnly`, `prepack`, `prepare`,
#   `postpack`, `publish` und `postpublish`. Dass die Registry eine Version
#   nicht ueberschreibt, macht diese **lokalen** Hooks nicht idempotent.
#   Erklaert die package.json einen davon, unterbleibt die Wiederholung.
#
# **Wiederholt wird ausschliesslich bei `E409`.** Bei `401`, `402` oder `403`
# bricht das Script sofort ab — dort ist die Ursache Zugang oder Abo, und ein
# zweiter Versuch aendert daran nichts.
#
# Projektunabhaengig: Registry, Name und Version kommen aus der package.json im
# aktuellen Verzeichnis und aus der npm-Konfiguration — nichts ist fest
# verdrahtet.
#
# Verwendung:
#   npm-publish.sh --publish [weitere npm-Argumente]
#   npm-publish.sh [--ensure] [--status] [--help]
#
# Hinter `--publish` sind nur die Argumente der Positivliste erlaubt (siehe
# `rejectUnsupportedArgs`), etwa `--otp=123456` oder `--tag next`.
#
# Optionen:
#   -p | --publish  Anmelden, pruefen, hochladen, nachsehen
#   -e | --ensure   Nur die Anmeldung sicherstellen (private Abhaengigkeiten, CI)
#   -s | --status   Nur berichten, nichts aendern (fuer CI)
#   -h | --help     Diese Hilfe anzeigen
#
# Exit-Codes:
#   0  veroeffentlicht beziehungsweise angemeldet
#   1  Anmeldung fehlt oder schlug fehl, Version liegt bereits oben, der
#      Registry-Zustand ist unbekannt, oder das Hochladen ist endgueltig
#      gescheitert
#------------------------------------------------------------------------------

set -euo pipefail

# Logische Pfadaufloesung beibehalten (kein pwd -P) — der Fallback muss auch
# ueber einen .libs/ProjectTools-Symlink funktionieren (.libs/BashLib daneben)
BASH_LIBS="${BASH_LIBS:-$(cd "$(dirname "$0")/../../../BashLib/src" && pwd)}"

# BashLib ist Voraussetzung; tools.lib.sh bindet cli.lib.sh mit dem Theme von
# clitheme ein (printThemeStatus, printThemeHint, usageLine, …).
if [[ "${__TOOLS_LIB__:=""}" == "" ]]; then . "${BASH_LIBS}/tools.lib.sh"; fi

# Als pipx-Befehl setzt projecttools.cli den Befehlsnamen; Kinder erben ihn nicht.
APPNAME="${PROJECTTOOLS_APPNAME:-$(basename "$0")}"
unset PROJECTTOOLS_APPNAME
readonly APPNAME

# Hoechstzahl der Hochladeversuche und die Pausen dazwischen (Sekunden).
# Die Pausenliste hat genau einen Eintrag weniger, als Versuche erlaubt sind.
readonly MAX_ATTEMPTS=3
readonly RETRY_DELAYS=(5 15)

# Lifecycle-Scripte, die ein zweiter `npm publish` erneut ausfuehren wuerde.
readonly LIFECYCLE_HOOKS=(prepublishOnly prepack prepare postpack publish postpublish)

# Was hinter `--publish` an `npm publish` weitergereicht werden darf. Die
# Begruendung fuer die Positivliste steht bei `rejectUnsupportedArgs`.
readonly PASSTHROUGH_VALUE_OPTIONS=(--otp --tag --access --registry)
readonly PASSTHROUGH_FLAGS=(--provenance --no-provenance)

# Auffangdatei fuer stderr des Uploads; siehe Kopf, warum nicht stdout.
ERR_FILE=""

# Raeumt die Auffangdatei weg. Gibt immer 0 zurueck, damit ein EXIT-Trap den
# Exit-Code des Scripts nicht ueberschreibt.
cleanup() {
    [[ -n "${ERR_FILE}" && -f "${ERR_FILE}" ]] && rm -f "${ERR_FILE}"
    return 0
}

trap cleanup EXIT

# Zeigt die Verwendungshinweise an.
usage() {
    echo
    echo "Usage: ${APPNAME} [ options ]"
    echo
    usageLine "-p | --publish" "Anmelden, pruefen, hochladen, nachsehen"
    usageLine "-e | --ensure " "Nur die Anmeldung sicherstellen"
    usageLine "-s | --status " "Nur berichten, nichts aendern (fuer CI)"
    usageLine "-h | --help   " "Diese Hilfe anzeigen"
    printThemeHeading "Hints"
    printThemeValue "Veroeffentlichen" "${APPNAME} --publish"
    printThemeValue "Mit OTP" "${APPNAME} --publish --otp=123456"
    printThemeValue "Nur pruefen" "${APPNAME} --status"
    echo
}

# Ermittelt das Registry, das fuer dieses Paket gilt.
#
# Reihenfolge wie bei npm: publishConfig.registry schlaegt die
# Scope-Einstellung, diese die globale. Ohne package.json gilt die globale.
#
# Returns:
#   Registry-URL auf stdout
resolveRegistry() {
    local from_package="" scope="" scoped=""

    if [[ -f package.json ]]; then
        from_package="$(node -p \
            'const p=require("./package.json"); (p.publishConfig&&p.publishConfig.registry)||""' \
            2>/dev/null || true)"
        if [[ -n "${from_package}" ]]; then
            echo "${from_package}"
            return 0
        fi

        # Scope aus dem Paketnamen: "@mmit/ux-foundation" -> "@mmit"
        scope="$(node -p \
            'const n=require("./package.json").name||""; n.startsWith("@")?n.split("/")[0]:""' \
            2>/dev/null || true)"
        if [[ -n "${scope}" ]]; then
            scoped="$(npm config get "${scope}:registry" 2>/dev/null || true)"
            if [[ -n "${scoped}" && "${scoped}" != "undefined" ]]; then
                echo "${scoped}"
                return 0
            fi
        fi
    fi

    npm config get registry 2>/dev/null || echo "https://registry.npmjs.org/"
}

# Liest ein Feld aus der package.json des aktuellen Verzeichnisses.
#
# Params:
#   $1 - Feldname, etwa "name" oder "version"
#
# Returns:
#   0 mit dem Wert auf stdout, 1 ohne package.json oder ohne das Feld
packageField() {
    local value=""

    [[ -f package.json ]] || return 1

    value="$(node -p "require('./package.json').${1} || ''" 2>/dev/null || true)"
    [[ -n "${value}" ]] || return 1

    echo "${value}"
}

# Nennt die Lifecycle-Scripte, die diese package.json erklaert.
#
# Sie sind der Grund, weshalb eine Wiederholung nicht pauschal gefahrlos ist:
# Ein zweiter `npm publish` fuehrt sie alle erneut aus.
#
# Returns:
#   0; die gefundenen Namen kommaseparariert auf stdout, sonst nichts
declaredLifecycleHooks() {
    [[ -f package.json ]] || return 0

    node -e '
        const scripts = require("./package.json").scripts || {}
        const found = process.argv.slice(1)
            .filter((hook) => typeof scripts[hook] === "string" && scripts[hook].trim())
        if (found.length) console.log(found.join(", "))
    ' "${LIFECYCLE_HOOKS[@]}" 2>/dev/null || true
}

# Liest npms Fehlercode aus einer aufgefangenen stderr-Datei.
#
# Gesucht wird die Codezeile, nicht die blosse Ziffernfolge: `409` steht auch
# in einem Paketnamen oder einer URL, und ein Fremdfehler darf keine
# Wiederholung ausloesen.
#
# Params:
#   $1 - Datei mit der stderr-Ausgabe
#
# Returns:
#   0; der Code (etwa `E409`) auf stdout, sonst nichts
npmErrorCode() {
    [[ -f "$1" ]] || return 0

    sed -nE 's/.*npm (error|ERR!) code (E[A-Z0-9]+).*/\2/p' "$1" 2>/dev/null | head -1
}

# Zieht ein `--registry` aus den weitergereichten Argumenten.
#
# Beide Schreibweisen, die npm kennt: `--registry=URL` und `--registry URL`.
# Der letzte Treffer gewinnt — so haelt es npm auch.
#
# Params:
#   $@ - die weitergereichten Argumente
#
# Returns:
#   0; die URL auf stdout, sonst nichts
registryOverride() {
    local found="" arg="" expect_value="no"

    for arg in "$@"; do
        if [[ "${expect_value}" == "yes" ]]; then
            found="${arg}"
            expect_value="no"
            continue
        fi

        case "${arg}" in
            --registry=*) found="${arg#--registry=}" ;;
            --registry)   expect_value="yes" ;;
        esac
    done

    echo "${found}"
}

# Prueft, ob ein Wort in einer Liste steht.
#
# Params:
#   $1 - gesuchtes Wort
#   $@ - die Liste
#
# Returns:
#   0 bei Treffer, sonst 1
containsWord() {
    local needle="$1" item=""
    shift

    for item in "$@"; do
        [[ "${item}" == "${needle}" ]] && return 0
    done

    return 1
}

# Laesst nur Argumente durch, deren Wirkung dieses Script abbilden kann.
#
# **Eine Positivliste, keine Sperrliste.** Der Unterschied ist der ganze Punkt:
# Eine Sperrliste ist bei jedem npm-Update potenziell unvollstaendig, und was
# durchrutscht, faellt still aus — mit einer Erfolgsmeldung ueber ein Paket,
# das gar nicht hochgeladen wurde. Zwei Beispiele, die genau das taten:
#
# - **Ein positionaler `<package-spec>`** (`npm publish ./anderes-paket`).
#   Geprueft wurde die package.json im aktuellen Verzeichnis, hochgeladen ein
#   anderes Paket — und gemeldet wurde der Erfolg des geprueften.
# - **`--dry-run`.** npm endet mit 0, ohne etwas zu veroeffentlichen; der
#   Wrapper meldete trotzdem „veroeffentlicht".
#
# Durchgelassen wird nur, was Ziel und Ergebnis unangetastet laesst oder — wie
# `--registry` — hier ausdruecklich mitgefuehrt wird. Alles andere gehoert in
# einen direkten `npm publish`-Aufruf, wo niemand etwas Falsches verspricht.
#
# Params:
#   $@ - die weitergereichten Argumente
#
# Returns:
#   0 wenn alle Argumente unterstuetzt sind, sonst 1 mit Meldung
rejectUnsupportedArgs() {
    local arg="" expect_value="no" pending=""

    for arg in "$@"; do
        if [[ "${expect_value}" == "yes" ]]; then
            expect_value="no"

            # **Ein Wert darf keine Option sein.** Sonst schluckt die
            # Wertoption das verbotene Token und npm liest es als ihren Wert:
            # `--otp --dry-run` ergibt bei npm 11 `otp=--dry-run` und
            # `dry-run=false` — aus dem gewollten Trockenlauf wird ein echter
            # Upload, und die Positivliste haette ihn durchgewinkt.
            if [[ "${arg}" == -* ]]; then
                {
                    printThemeStatus "✗" "$(themeEscape "${pending}") braucht einen Wert, bekam aber die Option $(themeEscape "${arg}")." ERR
                    printThemeHint "npm wuerde $(themeEscape "${arg}") als Wert von $(themeEscape "${pending}") lesen — die Option waere"
                    printThemeHint "wirkungslos. Bei --dry-run hiesse das: ein echter Upload statt eines Trockenlaufs."
                } >&2
                return 1
            fi

            continue
        fi

        if [[ "${arg}" == *=* ]] \
            && containsWord "${arg%%=*}" "${PASSTHROUGH_VALUE_OPTIONS[@]}"; then

            if [[ -z "${arg#*=}" ]]; then
                printThemeStatus "✗" "$(themeEscape "${arg}") hat einen leeren Wert." ERR >&2
                return 1
            fi

            continue
        fi

        if containsWord "${arg}" "${PASSTHROUGH_VALUE_OPTIONS[@]}"; then
            expect_value="yes"
            pending="${arg}"
            continue
        fi

        containsWord "${arg}" "${PASSTHROUGH_FLAGS[@]}" && continue

        {
            printThemeStatus "✗" "$(themeEscape "${arg}") wird nicht durchgereicht." ERR
            printThemeHint "Dieses Script laesst nur durch, was Ziel und Ergebnis unveraendert laesst:"
            printThemeHint "${PASSTHROUGH_VALUE_OPTIONS[*]} ${PASSTHROUGH_FLAGS[*]}"
        } >&2

        # Zusaetzliche Hinweise fuer die drei Faelle, die tatsaechlich jemand
        # tippt. **Nur Text** — die Ablehnung selbst hat die Positivliste
        # oben schon entschieden. Diese Aufzaehlung darf also veralten, ohne
        # dass etwas durchrutscht; sie macht die Meldung nur brauchbarer.
        case "${arg}" in
            --dry-run)
                {
                    printThemeHint "--dry-run veroeffentlicht nichts, endet aber mit 0 — der Wrapper"
                    printThemeHint "wuerde faelschlich Erfolg melden. Nimm direkt:"
                    printThemeHint "npm publish --dry-run"
                } >&2
                ;;
            -w|--workspace|--workspace=*|--workspaces|--workspaces=*)
                {
                    printThemeHint "Mit Workspaces veroeffentlicht npm ein anderes Paket als das hier"
                    printThemeHint "Gepruefte. Ruf das Script im Verzeichnis des gewuenschten Pakets auf."
                } >&2
                ;;
            -*) ;;
            *)
                {
                    printThemeHint "Sieht nach einem <package-spec> aus: Dann laedt npm ein anderes Paket"
                    printThemeHint "hoch als das hier Gepruefte. Ruf das Script im Verzeichnis des gewuenschten"
                    printThemeHint "Pakets auf."
                } >&2
                ;;
        esac

        return 1
    done

    if [[ "${expect_value}" == "yes" ]]; then
        printThemeStatus "✗" "$(themeEscape "${pending}") steht am Ende ohne Wert." ERR >&2
        return 1
    fi

    return 0
}

# Stellt fest, ob eine Version in der Registry liegt.
#
# **Drei Zustaende, nicht zwei.** Faellt die Abfrage aus, ist das nicht
# dasselbe wie „nicht vorhanden": Vorher waere es eine falsche Freigabe,
# nachher wuerde es einen geglueckten Upload verkennen.
#
# Gelesen wird **ungecacht** (`--prefer-online`). Ein veraltetes Paket-Dokument
# im npm-Cache beantwortet die Frage sonst mit dem Stand von gestern — und ist
# zugleich ein Verdaechtiger fuer die `409`. Der Aufruf frischt den Cache also
# auf, bevor geschrieben wird.
#
# Params:
#   $1 - Paketname
#   $2 - Version
#   $3 - Registry-URL
#
# Returns:
#   0; `published`, `absent` oder `unknown` auf stdout
versionState() {
    local name="$1" version="$2" registry="$3"
    local versions="" errors="" state="unknown ausfall"
    local -i rc=0 probe=0

    errors="$(mktemp)"

    versions="$(npm view "${name}" versions --json --prefer-online \
        --registry "${registry}" 2>"${errors}")" || rc=$?

    if (( rc == 0 )); then
        # Drei Ausgaenge, nicht zwei: Eine unlesbare Antwort ist **kein**
        # „Version fehlt". `npm view` liefert bei genau einer Version zudem
        # eine Zeichenkette statt einer Liste — beide Formen gehen durch.
        probe=0
        node -e '
            let list
            try { list = JSON.parse(process.argv[1]) } catch { process.exit(2) }
            if (!Array.isArray(list) && typeof list !== "string") process.exit(2)
            if (!Array.isArray(list)) list = [list]
            process.exit(list.includes(process.argv[2]) ? 0 : 1)
        ' "${versions}" "${version}" 2>/dev/null || probe=$?

        case ${probe} in
            0) state="published" ;;
            1) state="absent" ;;
            *) state="unknown unlesbar" ;;
        esac
    elif grep -qE 'npm (error|ERR!) code E404' "${errors}"; then
        # **Kein sicheres „gibt es nicht".** Bei einem privaten Paket antwortet
        # die Registry auch dann mit 404, wenn das Konto keinen Zugriff hat —
        # dieselbe Verschleierung, die oben im Kopf steht. Wer daraus „frei"
        # macht, gibt einem Unberechtigten eine gruene Auskunft.
        state="unknown unbekanntes-paket"
    fi

    rm -f "${errors}"
    echo "${state}"
}

# Gibt den angemeldeten Benutzer aus, falls einer angemeldet ist.
#
# Params:
#   $1 - Registry-URL
#
# Returns:
#   0 mit Benutzername auf stdout, sonst 1
currentUser() {
    npm whoami --registry "$1" 2>/dev/null
}

# Startet die interaktive Anmeldung und prueft danach nach.
#
# Params:
#   $1 - Registry-URL
#
# Returns:
#   0 wenn danach jemand angemeldet ist, sonst 1
runLogin() {
    local registry="$1" user

    printThemeStatus "→" "Anmeldung wird gestartet — Browser und 2FA folgen" ACCENT
    echo

    # Ohne `|| true` wuerde `set -e` hier abbrechen und die Nachkontrolle
    # ueberspringen; die Meldung soll aber aus diesem Script kommen.
    npm login --registry "${registry}" || true
    echo

    if user="$(currentUser "${registry}")"; then
        printThemeStatus "✓" "angemeldet als $(themeEscape "${user}")" OK
        return 0
    fi

    printThemeStatus "✗" "Anmeldung fehlgeschlagen" ERR >&2
    return 1
}

# Prueft die Anmeldung und meldet bei Bedarf an.
#
# Params:
#   $1 - "ensure"/"publish" meldet an, "status" berichtet nur
#   $2 - Registry-URL
#
# Returns:
#   0 wenn angemeldet, sonst 1
checkLogin() {
    local mode="$1" registry="$2" user

    if user="$(currentUser "${registry}")"; then
        printThemeStatus "✓" "angemeldet als $(themeEscape "${user}")" OK
        return 0
    fi

    printThemeStatus "⚠" "niemand angemeldet" WARN

    if [[ "${mode}" == "status" ]]; then
        printThemeHint "Anmelden mit: ${APPNAME} --ensure"
        return 1
    fi

    runLogin "${registry}"
}

# Laedt das Paket hoch und wiederholt ausschliesslich bei einem echten `E409`.
#
# Nach jedem Fehlschlag wird nachgesehen, ob die Version trotzdem oben liegt:
# Bei einer `409` ist genau das die offene Frage, und ein blindes Wiederholen
# wuerde sie mit einer zweiten, ebenso unklaren Meldung beantworten.
#
# Params:
#   $1 - Paketname
#   $2 - Version
#   $3 - Registry-URL
#   $@ - weitere Argumente fuer `npm publish` (etwa `--otp=…`)
#
# Returns:
#   0 wenn die Version danach oben liegt, sonst 1
publishWithRetries() {
    local name="$1" version="$2" registry="$3"
    shift 3
    local code="" delay="" hooks="" state=""
    local -i attempt=0 rc=0

    hooks="$(declaredLifecycleHooks)"

    while (( attempt < MAX_ATTEMPTS )); do
        attempt=$(( attempt + 1 ))

        if (( attempt > 1 )); then
            printThemeStatus "→" "Versuch ${attempt} von ${MAX_ATTEMPTS}" ACCENT
        fi

        : > "${ERR_FILE}"
        rc=0

        # **stdout bleibt unberuehrt.** npm bricht seine OTP-Abfrage ab, sobald
        # stdin oder stdout kein TTY ist; ein Einfangen der Ausgabe schaltet
        # damit die Zwei-Faktor-Anmeldung stumm ab. Fehlerzeilen stehen
        # ohnehin ausschliesslich auf stderr.
        npm publish "$@" 2>"${ERR_FILE}" || rc=$?

        if [[ -s "${ERR_FILE}" ]]; then
            cat "${ERR_FILE}" >&2
        fi

        if (( rc == 0 )); then
            printThemeStatus "✓" "$(themeEscape "${name}@${version}") veroeffentlicht" OK
            return 0
        fi

        state="$(versionState "${name}" "${version}" "${registry}")"

        if [[ "${state}" == "published" ]]; then
            printThemeStatus "✓" "$(themeEscape "${name}@${version}") liegt oben — der Fehlschlag betraf nur die Antwort, nicht den Upload" OK
            return 0
        fi

        if [[ "${state%% *}" == "unknown" ]]; then
            {
                printThemeStatus "✗" "Upload gescheitert **und** der Registry-Zustand ist nicht feststellbar (${state#* })." ERR
                printThemeHint "Ob $(themeEscape "${version}") oben liegt, muss von Hand geklaert werden:"
                printThemeHint "npm view $(themeEscape "${name}") versions --prefer-online --registry $(themeEscape "${registry}")"
            } >&2
            return 1
        fi

        code="$(npmErrorCode "${ERR_FILE}")"

        if [[ "${code}" != "E409" ]]; then
            printThemeStatus "✗" "Abbruch bei ${code:-unbekanntem Fehler} — nur E409 wird wiederholt" ERR >&2
            return 1
        fi

        printThemeStatus "⚠" "E409 — Registry konnte das Paket-Dokument nicht speichern" WARN

        if [[ -n "${hooks}" ]]; then
            {
                printThemeStatus "✗" "keine Wiederholung: Die package.json erklaert $(themeEscape "${hooks}")." ERR
                printThemeHint "Ein zweiter Lauf fuehrt diese Scripte erneut aus; ob das gefahrlos ist,"
                printThemeHint "weiss nur das Paket selbst. Erneut starten bitte von Hand."
            } >&2
            return 1
        fi

        if (( attempt < MAX_ATTEMPTS )); then
            delay="${RETRY_DELAYS[$(( attempt - 1 ))]}"
            printThemeHint "warte ${delay}s und versuche erneut"
            sleep "${delay}"
        fi
    done

    printThemeStatus "✗" "nach ${MAX_ATTEMPTS} Versuchen aufgegeben — $(themeEscape "${version}") liegt nicht oben" ERR >&2
    return 1
}

# Der ganze Vorgang: anmelden, pruefen, hochladen, nachsehen.
#
# Params:
#   $1 - "publish", "ensure" oder "status"
#   $@ - weitere Argumente fuer `npm publish`
#
# Returns:
#   0 bei Erfolg, sonst 1
run() {
    local mode="$1"
    shift
    local registry name version state override
    local -i rc=0

    if ! rejectUnsupportedArgs "$@"; then
        echo
        return 1
    fi

    registry="$(resolveRegistry)"

    # **Ein Ziel fuer alle Schritte.** Ein `--registry` unter den
    # weitergereichten Argumenten aendert nur den Upload; Anmeldung, Vor- und
    # Nachpruefung liefen sonst gegen eine andere Registry und beantworteten
    # Fragen ueber ein Paket, das gar nicht gemeint ist.
    override="$(registryOverride "$@")"
    if [[ -n "${override}" ]]; then
        registry="${override}"
    fi

    printThemeHeading "▶ npm-Veroeffentlichung"
    echo
    printThemeStatus "ℹ" "Registry: $(themeEscape "${registry}")" ACCENT

    if ! checkLogin "${mode}" "${registry}"; then
        echo
        return 1
    fi

    if [[ "${mode}" == "ensure" ]]; then
        echo
        return 0
    fi

    if ! name="$(packageField name)" || ! version="$(packageField version)"; then
        printThemeStatus "✗" "keine lesbare package.json im aktuellen Verzeichnis" ERR >&2
        echo
        return 1
    fi

    printThemeStatus "ℹ" "Paket:    $(themeEscape "${name}@${version}")" ACCENT

    state="$(versionState "${name}" "${version}" "${registry}")"

    if [[ "${state}" == "published" ]]; then
        printThemeStatus "⚠" "$(themeEscape "${version}") liegt bereits oben — eine Version wird nie ueberschrieben" WARN
        printThemeHint "Version anheben mit: npm version patch|minor|major"
        echo
        # Beim Berichten ist das keine Stoerung, sondern die Auskunft selbst.
        [[ "${mode}" == "status" ]] && return 0
        return 1
    fi

    if [[ "${state%% *}" == "unknown" ]]; then
        case "${state#* }" in
            unbekanntes-paket)
                printThemeStatus "⚠" "Paket nicht gefunden — entweder noch nie veroeffentlicht oder kein Zugriff" WARN
                printThemeHint "Die Registry unterscheidet das nicht; ob $(themeEscape "${version}") frei ist, bleibt damit offen."
                ;;
            unlesbar)
                printThemeStatus "⚠" "Antwort der Registry nicht lesbar — ob $(themeEscape "${version}") frei ist, bleibt offen" WARN
                ;;
            *)
                printThemeStatus "⚠" "Registry nicht erreichbar — ob $(themeEscape "${version}") frei ist, bleibt offen" WARN
                ;;
        esac

        if [[ "${mode}" == "status" ]]; then
            echo
            # Eine Auskunft, die nichts weiss, ist keine gruene Auskunft.
            return 1
        fi

        printThemeHint "Der Upload laeuft trotzdem an; npm lehnt eine bestehende Version selbst ab."
    else
        printThemeStatus "✓" "$(themeEscape "${version}") ist noch frei" OK
    fi

    if [[ "${mode}" == "status" ]]; then
        echo
        return 0
    fi

    ERR_FILE="$(mktemp)"

    echo
    publishWithRetries "${name}" "${version}" "${registry}" "$@" || rc=$?
    echo
    return ${rc}
}

# ─── Einstieg ───────────────────────────────────────────────────────────────

# Kein Argument → Help anzeigen (keine Ausnahmen)
if [[ $# -eq 0 ]]; then
    usage
    exit 0
fi

case "$1" in
    -p|--publish)
        shift
        run "publish" "$@"
        ;;
    -e|--ensure)
        run "ensure"
        ;;
    -s|--status)
        run "status"
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        printThemeStatus "✗" "Unbekannte Option: $(themeEscape "$1")" ERR >&2
        usage
        exit 1
        ;;
esac
