# Changelog

Generated from release tags and Conventional Commits.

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
