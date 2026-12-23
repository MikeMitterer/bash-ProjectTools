# Changelog

Generated from release tags and Conventional Commits.

## v0.22.0+261223.2313.a4797 — 2026-12-23

ai-models --list ohne Schlüssel-Hinweis, --provider erkennt Teile des Anbieternamens

### Features

- --list ohne Schlüssel-Hinweis, --provider mit Teilen des Namens (T-119) (`e20ae8f`)

### Fixes

- --provider zieht Anfang und Namensteil einer losen Buchstabenfolge vor (T-119) (`3471d71`)

## v0.21.0+261223.1538.a0195 — 2026-12-23

ai-models listet und prüft Modelle ohne API-Schlüssel über den Katalog models.dev

### Features

- Modelle ohne API-Schlüssel aus dem Katalog models.dev (T-118) (`c2d2e32`)

## v0.20.0+261222.1735.5ae1a — 2026-12-22

ai-models zeigt verfügbare KI-Modelle und prüft die Modelle in der Projekt-Konfiguration

### Features

- KI-Modelle der Anbieter anzeigen und Modell-Einstellungen eines Projekts prüfen (T-117) (`43eb392`)

### Fixes

- Antworten der Anbieter und Schlüsselnamen absichern (T-117) (`e741cae`)
- Befunde der Runde 1 beheben (T-117) (`49bb0c9`)
- gelistete IDs ohne übliche Form und offene Anführungszeichen (T-117) (`b185443`)

### Documentation

- Test von ai-models nennen (T-117) (`f77e0c7`)
- Hilfe nennt, dass die OpenRouter-Erkennung für --list gilt (T-117) (`1afb756`)

## v0.19.0+261129.2205.8b376 — 2026-11-29

screenshots lässt erwartete Fehlerantworten einer App zu (expectedErrors)

### Features

- erwartete Fehlerantworten mit expectedErrors zulassen (T-115) (`63f3db4`)

## v0.18.0+261129.1944.1c4ee — 2026-11-29

dev-ports liest die Vite-Konfiguration aus --config des Aufrufs

### Features

- Vite-Konfiguration aus --config des Aufrufs lesen (T-114) (`ec29b5c`)

### Documentation

- python-package.md und development.md quittiert, ohne Versions- oder Befehlsänderung (T-114) (`3133b13`)

## v0.17.0+261129.1932.0df94 — 2026-11-29

Screenshot-Werkzeug screenshots samt Anmeldung, changelog über cli\_theme

### Breaking changes

- Ausgabe über die Bash-Libs von CLITheme, make.lib.sh aus BashLib entfällt (T-108, T-109) (`7498580`)
- Hilfe und Ausgabe aus cli\_theme von clitheme (T-111) (`bdda484`)

### Features

- Befehle als Bash-Starter statt Python-Starter (T-101) (`557de51`)
- --as prüft einen Entwurf am späteren Ort (T-105) (`64b0298`)
- Anleitungsbilder nach Projekt-Config aufnehmen (T-112) (`b91b6e9`)
- Anmeldung mit erzwungenem Passwortwechsel (T-113) (`7e29387`)

### Fixes

- Starter isoliert, Werkzeug-venv nach Python-Wechsel neu (T-101, R1-F1, R1-F2) (`2aa4f0b`)
- Hilfsaufrufe von Python isoliert, Cache bleibt bei Schattenmodul (T-101, R2-F1) (`47c2f8e`)
- alte Python-Starter laufen bis make install weiter (T-101) (`b023878`)
- --as prüft nur eine lesbare Datei ohne Zugangsdaten (T-105, R1-F1, R1-F2) (`bf470c1`)
- venv mit python3 aus dem PATH, tote venv neu bauen, zu altes Python klar melden (T-102) (`a67dab5`)
- --as prüft das Ziel eines Links auf Zugangsdaten und liest nur den geprüften Pfad (T-105, R2-F1) (`ed07d7d`)
- venv mit nicht startendem Python gilt als veraltet, auch bei vorhandener Datei (T-102, R1-F1) (`50f3227`)
- tote oder verlinkte .venv mit rm -rf und venv neu bauen statt venv --clear (T-107) (`e0a7175`)
- install und uninstall rufen pipx mit --quiet auf (T-110) (`5d5956b`)
- Befunde aus Runde 1 (T-112) (`9798552`)
- Beispiele der Hilfe mit dem Aufrufnamen, mmit-clitheme in AGENTS.md (T-111) (`f5379f1`)
- .partial nach gescheitertem Wechsel behalten und nennen (T-113 R1-F1) (`1e67f4b`)

### Other changes

- Ausgabe über @mmit/clitheme aus clitheme statt eigener Kopie (T-104) (`b845875`)
- docs-check, dev-ports und repo-info binden cli.lib.sh von CLITheme direkt ein (T-108) (`1c54baf`)
- Einbindung von cli.lib.sh wie in code-conventions (T-108) (`0aa0f2e`)
- npm-publish bindet cli.lib.sh von CLITheme direkt ein, BashLib entfällt (T-108) (`bbecbef`)

### Documentation

- Rückstände nach T-101 quittiert (T-101) (`6a52546`)
- python-package.md nach R1-F1 quittiert (T-101) (`540b45e`)
- py-run.md nach R2-F1 quittiert (T-101) (`12cfa26`)
- python-package.md nach T-105 quittiert (T-105) (`3286d42`)
- python-package.md nach T-104 quittiert (nur package-data geändert) (`0a10b04`)
- cli-themes.md nach T-107 quittiert (Makefile-Änderung ohne Theme-Bezug) (`bab3710`)
- cli-themes.md nach Merge von develop erneut quittiert (T-107) (`a9d588b`)
- docs-check.md und python-package.md nach T-108 quittiert (Ausgabe und Paketinhalt unverändert) (`dca3ae7`)
- cli-themes.md nach Merge von develop quittiert (T-108) (`3a61bc5`)
- docs-check.md, dev-ports.md und repo-info.md nach direkter Einbindung von cli.lib.sh quittiert (T-108) (`f2588f8`)
- screenshots.md nach Runde 1 quittiert, Doku nennt keine Monitorgröße (T-112) (`b0fa3f2`)
- changelog.md nach Runde 1 quittiert, nennt schon changelog --dry-run (T-111) (`795c4e8`)

## v0.16.0+261125.1353.5151b — 2026-11-25

docs-check SKILLS prüft Unterbefehle, Python-Bibliotheken und englische --skill-Ausgaben; Makefile nach makefile-conventions (Einrichtungsstempel an den Abhängigkeiten, BASH\_LIBS mit =, require-bash-libs), build-check über devtools

### Features

- SKILLS prüft Unterbefehle \`paket befehl\` gegen ihre eigene --help (T-94) (`f9be3cd`)
- build-check über devtools build-check, scripts/build-check.sh entfällt (T-95) (`893ab12`)
- SKILLS prüft Python-Bibliotheken und Unterbefehle aus mehreren Wörtern (T-97) (`85e7de9`)
- SKILLS prüft englische --skill-Ausgaben und meldet fehlenden Befehlsabschnitt (T-99) (`ed6814c`)

### Fixes

- Makefile an makefile-conventions angeglichen (T-96) (`2a5cdc4`)
- fehlender Befehlsabschnitt in --skill ist ein Hinweis, kein Problem (T-99, R1-F1) (`b57d86b`)

### Other changes

- BASH\_LIBS mit = und require-bash-libs wie im Standard-Header (T-100) (`601e1d6`)

## v0.15.1+261124.2015.acbac — 2026-11-24

docs-check meldet nach dem Release 0.15.0 keine Hinweise mehr; Doku zu Entwicklung und Python-Paket für den Versionssprung quittiert

### Documentation

- development.md und python-package.md quittiert, Basis nur Versionssprung 0.15.0 (T-93) (`851afac`)

## v0.15.0+261124.1858.24bc3 — 2026-11-24

Prüf-Targets und pre-commit-Hook richten eine fehlende oder veraltete Einrichtung selbst mit make setup ein, statt abzubrechen; der Hook tut das im Checkout ohne die Git-Variablen des Commits

### Fixes

- docs-check und pre-commit-Hook richten eine veraltete .venv selbst ein (T-91) (`f873021`)
- require-setup ruft bei fehlender oder veralteter Einrichtung make setup auf (T-92) (`c076d2e`)

### Documentation

- cli-themes.md und python-package.md quittiert, Basis nur Versionssprung und Einrichtungs-Targets (T-91) (`da40192`)
- cli-themes.md quittiert, Makefile nur require-setup geaendert (T-92) (`000abc7`)

## v0.14.0+261124.1824.6082e — 2026-11-24

publish lädt Wheels, sdists und npm-Pakete nach PyPI, TestPyPI oder npm hoch, nach PyPI und npm nur vom Release-Tag (auch unter dem Changelog-Commit von make tag-\*); docs-check erkennt einen absoluten Sprachwechsel-Link auf das eigene Repository; makefile.test.sh scheitert nicht mehr an einem Socket als stdin

### Features

- Paket vom Release-Tag nach PyPI, TestPyPI oder npm hochladen (T-88) (`c1bfcbc`)
- Release-Tag darf unter einem reinen Changelog-Commit liegen (T-88, aus T-89) (`0a351ff`)
- Version aus Wheels und sdists, --skill nennt Ansage und bedingte Voraussetzung (T-90) (`144c8d1`)

### Fixes

- make in makefile.test.sh mit stdin aus /dev/null starten (T-85) (`e68f769`)
- make lint wieder gruen (T-85) (`9f61fb5`)
- TestPyPI ohne Wheel-Version, git-Fehler als Meldung statt Traceback (T-88) (`c3ecf44`)
- publish in der Befehlsliste der Paket-Tests, kuerzerer Hinweis in projecttools --help (T-88) (`4b0dee0`)
- absoluten Sprachwechsel auf dieses Repository als Sprachzeile erkennen (T-86) (`9040642`)

### Documentation

- Werkzeug-Dokument, README-Tabellen und Entwicklerdoku (T-88) (`e167f77`)
- Ausnahme fuer den Changelog-Commit in der Release-Regel (T-88, aus T-89) (`fcffe3c`)
- Konzept auf die Entscheidung aus T-89 abgleichen, docs-check-Hinweise erledigt (T-88) (`dc2b2cc`)
- python-package.md quittiert, nur ein Hinweistext in cli.py geaendert (T-88) (`d998fc0`)
- absoluter Sprachwechsel auf das eigene Repository (T-86) (`3d16422`)
- python-package.md quittiert, nur --skill-Text in cli.py geaendert (T-90) (`f79f16f`)

## v0.13.0+261124.1206.7d2cf — 2026-11-24

dev-ports --all gibt eine Zeile je Port in Spalten aus, die veraltete Option --example entfällt; docs-check prüft die --skill-Ausgaben gegen das Paket (SKILLS, Ausnahmen mit Grund)

### Breaking changes

- veraltete Option --example entfernt (T-84) (`41da603`)

### Features

- --all als Tabelle, eine Zeile je Port (T-82) (`fa15e53`)
- --skill-Ausgaben gegen das Paket pruefen (T-83) (`38468b9`)

### Fixes

- --all misst das Terminal der Ausgabe, ~ nur fuer das Home (T-82) (`4cbe566`)
- SKILLS prueft den vorgemerkten Stand, Namen nur mit Definition (T-83) (`af96de2`)
- --skill nennt die Vorlagen konkret, dev-ports ohne Vorlage (T-84) (`12f3eb6`)
- SKILLS-Aufruf wie Bash zerlegen, Namen an der geladenen Bibliothek pruefen (T-83) (`4731a6e`)
- Bibliotheken ohne Umgehung ihrer Schutzabfragen laden (T-83) (`19edc69`)
- ausgenommene Bibliotheken und Links nach aussen nicht laden (T-83) (`7e1514a`)
- Bibliothek nur laden, wenn ihr physischer Pfad der versionierte ist (T-83) (`e091233`)

## v0.12.0+261121.2308.3755c — 2026-11-21

dev-ports liest Ports ohne Config aus Procfile.dev (--port, PORT=) und der Vite-Konfiguration, gibt sie benannt aus (--list, --port-of) und zeigt mit --all alle offenen Ports samt Anwendung; docs-check erkennt Anker mit Unterstrich, Make-Includes über Variablen und pydantic-Settings; .docs-check.ack bleibt versioniert

### Features

- --list gibt die Ports fuer Makefiles aus (T-76, Zwischenstand) (`db4a3b3`)
- benannte Ports mit --list und --port-of NAME (T-76) (`2d9f868`)
- Ports ohne Config aus Procfile (PORT=) und Vite-Konfiguration (T-77) (`b5ab8f1`)
- --all zeigt alle offenen Ports samt Anwendung (T-79) (`8c867f9`)

### Fixes

- Anker mit \_, Make-Einbindung über Variable, pydantic-Settings (T-75) (`36510ee`)
- Name mit zwei Ports nennt die Fundstellen statt --example (T-76) (`a9c659d`)
- .docs-check.ack wieder versioniert statt ignoriert (T-78) (`1c8da7a`)
- verwaiste Quittung fuer development.md entfernt (T-78) (`069facf`)
- aeusserster server-Block der Vite-Konfiguration zaehlt, nicht test.server (T-77) (`ef97c47`)
- --kill --port beendet overmind des Projekts nicht mehr (T-79) (`dd00598`)

### Documentation

- Meldung bei einem Namen mit zwei Ports (T-76) (`f226f99`)

## v0.11.0+261118.1922.975db — 2026-11-18

projecttools --help endet mit Hinweisen und Beispielaufrufen aus derselben Liste wie --skill

### Features

- --help endet mit Hinweisen aus derselben Liste wie --skill (T-74) (`6df21a3`)

## v0.10.0+261118.1906.15ee7 — 2026-11-18

dev-ports liest Ports aus Procfile.dev und prüft sie vor dev-up; projecttools --skill beschreibt die Befehle für Agenten

### Features

- Ports bei jedem Aufruf aus Procfile.dev lesen (T-71) (`b4e394a`)
- --check vor dev-up, Worktree-Prozesse bleiben unberuehrt (T-72) (`453070c`)
- --skill beschreibt die Befehle fuer Agenten als Markdown (T-73) (`38eb887`)

## v0.9.0+261112.1939.51a71 — 2026-11-12

Herkunft der Abhängigkeiten und einheitliches install, setup und build: BashLib über die GitHub-Quelle, make build und build-check für externe User, make install aus der Arbeitskopie über devtools exec, docs-check-Ausgabe im Theme von clitheme

### Features

- URL und Release-Tag in einem Aufruf (T-64) (`465b7d3`)
- BashLib über GitHub-Quelle, make setup über devtools exec (T-65) (`e2e9709`)
- BashLib nur aus BASH\_LIBS, .tools/ oder .venv (T-67) (`d1bf783`)
- make build und make build-check für externe User (T-68) (`9fb615b`)
- Ausgabe nach clitheme gestaltet (T-70) (`c03c9ab`)
- install, setup und build nach Konzept DevTools T-43 (T-69) (`5cc7618`)

### Fixes

- MSG für tag-\* unausgewertet übernehmen (T-63) (`b679a83`)
- build-check ruft --help auf und verträgt Leerzeichen im Pfad (T-68) (`c535c9a`)
- lange Pfade, Überschriften und --ack brechen um, Rat am Theme-Einzug (T-70) (`ea57b7b`)
- Hauptcheckout-Pfad im Worktree-Hinweis ohne Backslash quoten (T-69) (`d2d6759`)

### Other changes

- Maintainer-Marke entfernt, install vor setup (T-66) (`41d57f8`)

### Documentation

- cli-themes.md nach MSG im Makefile gesehen (T-63) (`237ce1b`)

## v0.8.0+261107.2230.e7553 — 2026-11-07

repo-info braucht BashLib wie die übrigen Bash-Skripte (kein Ersatzweg mehr); Makefile mit schlichter Ausgabe nur noch vor make setup

### Fixes

- repo-info vor make setup ohne rohe Fehler einlesen (T-61 R1) (`462c085`)

### Other changes

- BashLib wie die übrigen Skripte, ohne Ersatzweg (T-61) (`4d89692`)

### Documentation

- development.md und python-package.md nach Version 0.7.0 gesehen (T-61) (`e7aeaa3`)
- cli-themes.md und development.md nach repo-info im Makefile gesehen (T-61) (`ebd622f`)
- cli-themes.md, development.md und python-package.md gesehen (T-62) (`cc48acb`)
- cli-themes.md und development.md nach Merge mit develop gesehen (T-62) (`7e440d0`)
- cli-themes.md und development.md nach Makefile-Kommentar gesehen (T-62) (`6b9a7c2`)

## v0.7.0+261107.2039.6c4f8 — 2026-11-07

Gemeinsames CLI-Theme über clitheme in Bash, Python, Deno und Makefile; BashLib v0.10 als Voraussetzung (Bash 5, ohne .libs, make install über installEditablePackage); Befehl tag-version statt version-bump

### Breaking changes

- Befehl release heißt version-bump, ohne Changelog (T-37) (`05fd12a`)
- Befehl version-bump heißt tag-version (T-50) (`389ea76`)
- Python-Hilfe im Theme von clitheme statt eigener Palette (T-47) (`88a4d3f`)

### Features

- Release-Branch und Stufe erkennen, Config, Stufe abschaltbar (T-38) (`4a24597`)
- Kopfzeile von make help im Theme über showMakeHelp --project (T-44) (`0be4b99`)
- Ausgabe im Theme von clitheme über ein auslagerbares Deno-Package (T-46) (`83253a8`)
- Bash-Werkzeuge im Theme von clitheme statt fester Grundfarben (T-48) (`b3709e2`)

### Fixes

- Umgebung ist keine Config, --example quotet Namen (T-38) (`5bb2f3b`)
- NAME\_\* als Variablengruppe, --make nicht als make-Aufruf (T-40) (`e0e531e`)
- make NAME\* als Muster über die Targets prüfen (T-45) (`ce5e99d`)
- help mit BashLib vor showMakeHeader fällt auf schlichte Kopfzeile zurück (T-44) (`33f54c0`)
- beendeter Prozess bei gleichzeitigem --kill gilt nicht als fremd (T-56) (`822e934`)
- --ack und Ratschläge rücken mit der Einrückung des Themes ein (T-46 R1) (`450a91d`)
- Installationsbefehl für clitheme in eigener Zeile, except-Klauseln wie auf develop (T-47 R1) (`ab99507`)

### Other changes

- Ausgabe über BashLib make.lib.sh, ohne MakeLib und eigenes Theme (T-42) (`ae779da`)
- require-setup über requireMakeSetup aus BashLib (T-57) (`acaf335`)
- version und tags über make.lib.sh statt tools.lib.sh (T-43) (`82b116a`)
- Umgehungen fuer Bash 3.2 durch mapfile und . \<(…) ersetzen (T-52) (`9440ea3`)

### Documentation

- Befehle nur in der Werkzeug-Tabelle, Spalte Befehl, Umbruch (T-39) (`5c86be9`)
- Abhängigkeit docs/development.md nach T-44 gesehen, nichts zu ändern (T-44) (`a3ca717`)
- Abhängigkeit docs/development.md nach Ersatz-Kopfzeile gesehen (T-44) (`d383196`)
- Theme-Doku und Voraussetzungen auf den Stand nach BashLib v0.8 (T-53) (`b84fdb5`)
- projecttools-Hilfe nutzt ebenfalls colors.py (T-53 R1-F1) (`ae188da`)
- docs/cli-themes.md nach Wegfall von precheck gesehen (T-54) (`8cae0be`)
- cli-themes.md und development.md nach require-setup über requireMakeSetup gesehen (T-57) (`78b723a`)
- python-package.md nach neuen Paketdaten (clitheme-Package) gesehen (T-46) (`3ed68f5`)
- cli-themes.md und development.md nach Kommentar im Makefile gesehen (T-43) (`c7bb477`)
- docs-check.md nach Einrückung aus dem Theme gesehen (T-46) (`5a4786b`)
- changelog.md und dockerhub-readme.md nach Wegfall von styled gesehen (T-47) (`c07a9a5`)
- dockerhub-readme.md und cli-themes.md nach Runde 1 gesehen (T-47) (`e9de6a0`)
- cli-themes.md nach BashLib-Suche im Makefile gesehen (T-57) (`3402454`)
- Werkzeug-Dokumente nach Umstellung auf Theme-Rollen gesehen (T-48) (`11b041b`)
- dev-ports.md und pkg-link.md nach mapfile-Umstellung gesehen (T-52) (`4a37013`)
- Werkzeug-Dokumente nach BashLib-Suche ohne .libs gesehen (T-55) (`ac2f183`)
- py-run.md nach Docstring-Umbruch gesehen (T-55) (`67ee32e`)
- Werkzeug-Dokumente nach Merge mit develop gesehen (T-55) (`6b13b7d`)
- dev-ports.md und pkg-link.md nach Merge mit develop gesehen (T-52) (`6e75b25`)
- cli-themes.md nach Merge mit develop gesehen (T-57) (`e0a4463`)
- cli-themes.md und python-package.md nach BashLib v0.9 gesehen (T-59) (`5275b6a`)
- BashLib bricht unter Bash \< 5 ab (T-60) (`e16d5d0`)

## v0.6.0+261106.1151.fb2cb — 2026-11-06

Befehl release für Releases nur auf master; make install für die Arbeitskopie; version, tags und Bump-Vorschau über BashLib; changelog mit fester Abschnittsreihenfolge

### Features

- Befehl release für Releases nur auf master (T-30) (`3e3883e`)
- make install installiert die Arbeitskopie mit pipx (T-34) (`14ace4a`)

### Fixes

- Abschnitte in fester Reihenfolge (T-32) (`92535c6`)
- Fehler aus semVerBump mit eigenem Exit-Code 6 (T-33) (`f0469e1`)

### Other changes

- BashLib v0.5.0 lokal, release prüft sie zuerst (T-30) (`877ec35`)
- version, tags und Bump-Vorschau über BashLib (T-35) (`be79586`)

## v0.5.0+261105.2229.00c8b — 2026-11-05

Python 3.14 als Mindestversion; Befehle npm-publish, pkg-link und repo-info im pipx-Paket; projecttools --help mit Befehlsübersicht; Makefile nach makefile-conventions

### Breaking changes

- Python 3.14 als Mindestversion für Paket und Runner (T-15) (`ae9a6c8`)

### Features

- projecttools zeigt alle Befehle, eine Zeile je Befehl (T-28) (`4451e42`)
- Befehle npm-publish und pkg-link im pipx-Paket (T-17) (`c8a0bb0`)
- Repo-Adresse und letzten Release-Tag als Befehl (T-31) (`21cf0cf`)

### Fixes

- feat- und fix-Commits mit Scope changelog nicht mehr verwerfen (T-24) (`12f65a9`)
- projecttools-Hilfe im Terminal nur in Theme-Farben (T-28) (`bba6206`)
- Neueres Python im PATH finden, Makefile ohne feste Version (T-29) (`447c8fb`)
- Ersatz ungequotet harmlos, nur http(s)-Adressen (T-31) (`ff3387d`)

### Other changes

- Makefile nach makefile-conventions, Hilfe zeigt die Wirkung (T-27) (`40ce8b9`)

### Documentation

- Regel für Scope changelog wie im Code beschreiben (T-25) (`8ad267c`)

## v0.4.0+261103.1343.9d0a8 — 2026-11-03

Befehle dev-ports und dockerhub-readme im pipx-Paket, changelog --commit ohne Push, tag-\* nur lokal, docs-check erkennt os.environ.pop

### Features

- Befehle dev-ports und dockerhub-readme im pipx-Paket (T-16) (`62e4ee6`)
- --commit committet lokal ohne Push, tag-\* ohne Push (T-20) (`5f338e3`)
- tag-\* committen auch CHANGELOG.md, alles lokal (T-21) (`ed9c4c8`)

### Fixes

- Config-Datei folgt dem Script-Namen, nicht PROJECTTOOLS\_APPNAME (T-18) (`4c3cbf5`)
- os.environ.pop als Lesestelle erkennen (T-23) (`86c8f8b`)

### Documentation

- Werkzeugdoku zu T-18 geprüft, nichts zu ändern (`20619da`)

## v0.3.2+261029.1600.c7bbd — 2026-10-29

repo-status erkennt Git-Worktrees (T-12)

### Fixes

- Repo in einem Git-Worktree gilt nicht mehr als nicht ausgecheckt (T-12) (`b8f5aab`)

### Documentation

- README auf Englisch, deutsche Fassung als README.de.md (`b820ed3`)
- Platzhalter im README sprachneutral in beiden Fassungen (`3a9246c`)

## v0.3.1+261028.2243.e774b — 2026-10-28

chore: bump version to 0.3.1

### Features

- Workspace-Status-Tool als geteiltes ProjectTools-Script (`4ab1f0f`)
- --example erzeugt Starter-Config mit Auto-Discovery (`f7ababd`)
- npm-login.sh — Anmeldung sicherstellen statt anmahnen (`61a652b`)
- pkg-link.sh — Paket lokal oder aus der Registry, sicher umgeschaltet (`7daac56`)
- npm-publish.sh übernimmt den ganzen Publish-Vorgang (`ebcf059`)
- publish project readmes with absolute links (`3c4e025`)
- infer repository and provide CLI defaults (`8780252`)
- use dedicated container README by default (`a1908f7`)
- Docker-Hub-Link nach erfolgreichem Upload anzeigen (`251c40f`)
- Release-Historie aus Git erzeugen (`e88ba2b`)
- einheitliche Themes und gemeinsamen Python-Starter ergänzen (`7717a3d`)
- gemeinsame Module paketierbar machen (`f8cd8ec`)
- dev-ports.sh zeigt und gibt Ports des Dev-Stacks frei (`94cb302`)
- dev-ports.sh räumt overmind-Reste des Projekts auf (`ce2c378`)
- dev-ports.sh läuft ohne BashLib (`a204fb9`)
- docs-check.sh prüft Nutzerdokumente gegen das Projekt (`782f061`)
- docs-check erlaubt reguläre Ausdrücke in FORBIDDEN (`e0a9d87`)
- docs-check prüft Pflichtdateien aus REQUIRED (`2f2f63f`)
- docs-check versteht Muster in DOCS und EXCLUDE (`865810b`)
- docs-check prüft interne Doku, bekannte Variablen, Screenshots (`58415cb`)
- docs-check --example schlägt docker/README.md als Pflichtdatei vor (`5f348b2`)
- docs-check verlangt Doku für jede Variable, die der Code liest (`a83f9f0`)
- docs-check sammelt Kandidaten für den Doku-Abgleich einer Änderung (`490438b`)
- docs-check prüft abhängige Dateien und Screenshot-Alter nach git (`6e791ef`)
- Screenshots am UI-Code messen und Rückstände quittieren (`a5d1982`)
- Sprachfassungen auf gleichen Aufbau prüfen (`ab91b60`)
- Make-Targets per KNOWN\_MAKE\_TARGETS ausnehmen (`8beae1a`)
- Makefile mit Setup, Status, Tests und Doku-Prüfung (`b119305`)
- Screenshots ohne Altersprüfung über SCREENSHOTS\_EXCLUDE (`13d80c0`)
- ProjectTools per pipx mit Befehlen und Version installierbar machen (T-4) (`e5d8947`)

### Fixes

- npm-publish.sh — TTY, exakter E409, drei Zustände, Hook-Riegel (`155492d`)
- npm-publish.sh — ein Registry-Ziel, drei ehrliche Zustände, PTY-Probe (`c6e5f69`)
- Positivliste statt Sperrliste, TTY-Probe auf beide Deskriptoren (`a7ebd89`)
- ein Wert darf keine Option sein (`032379b`)
- isolate CLI runtime behind Bash entry point (`3005e11`)
- apply script colors and structured help layout (`421afb7`)
- identify failing API operation in HTTP errors (`9e6dfc4`)
- Linkumwandlung und Größenprüfung konkret benennen (`9f94b16`)
- Changelog-Hilfe vollständig an gemeinsames Theme anbinden (`a54f84d`)
- Python-Runner transparent starten und Symlink-Aliase unterstützen (`239ed2c`)
- dev-ports.sh erkennt lebende overmind-Sockets (`6046a16`)
- docs-check nennt Zeilen und Art der Hinweisboxen (`f963660`)
- docs-check-Ausgabe ohne Rätselzeichen, Grenzwerte nur aus der Config (`d841132`)
- docs-check zeigt bei genauen Pflichtpfaden nur „vorhanden“ (`339ea00`)
- docs-check meldet jeden Treffer eines Musters je Zeile (`196f523`)
- docs-check nennt zu prüfende Befunde „Hinweis“ (`2abe76d`)
- Beispiel-Config über Datei einlesen, auch unter Bash 3.2 (`c8eb613`)
- dev-ports und pkg-link unter Bash 3.2 lauffähig machen (`4e61ffc`)
- Überlappende SCREENSHOTS\_EXCLUDE-Einträge nicht als fehlend melden (`50cbc0b`)
- Python ab 3.10 verlangen, weil deno erst dort installierbar ist (T-4) (`1880160`)
- hints-Spalten auch bei Umlauten bündig ausgeben (T-8) (`a273181`)
- hints liest Repo-Adresse und Release-Tag aus git (T-8) (`1529eab`)
- hints führt keine Befehle aus Tag-Namen oder Remote-URL aus (T-8) (`bba6a66`)
- setup legt ohne BashLib-Klon keine .libs-Links an (T-6) (`f931c1a`)

### Other changes

- Script nach src/bash/, shellcheck-clean (`9c75532`)
- Config-Datei mit .sh-Endung (.repo-status.conf.sh) (`b1eb899`)
- Config als sourcebares Bash-Snippet (BashTools-Muster) (`2ee620c`)

### Documentation

- Config-Grammatik von .repo-status.conf dokumentieren (`916ece9`)
- Vermerk auf makefile-conventions fuers status-Wiring (`2642de7`)
- precheck-Erwaehnung im status-Vermerk entfernen (`a11bc91`)
- --example-Header zeigt die Anlege-/Umleitungs-Zeile (`665dd6b`)
- npm-publish.sh — die vier Grenzen des Vertrags benennen (`d55067d`)
- fünfte Grenze — ein Registry-Ziel für alle Schritte (`42c88bf`)
- Positivliste dokumentieren, TTY-Probe über beide Deskriptoren (`599243f`)
- 'ein Wert darf keine Option sein' als Vertragsgrenze (`c8f4e0d`)
- FORBIDDEN-Beispiele je Zusammenhang statt in einer Zeile (`cd0e108`)
- Beispiel-Config thematisch gliedern (`a555e4b`)
- Kurzbeschreibung an Screenshots und DEPENDS anpassen (`171bfcd`)
- Skill docs-conventions statt readme-conventions nennen (`bb9b847`)
- README nach Hausvorlage, Werkzeug-Doku unter docs/ (`cd2a319`)
- Projektvorlage für das README anlegen (`67f96d7`)
- README gegen die neue Projektvorlage quittieren (`2e58938`)
- pipx-Installation mit vollem Release-Tag statt festem v0.2.0 (T-9) (`7af807d`)
