# Entwicklung

[← README](../README.md)

Diese Seite beschreibt die Arbeit **an** ProjectTools: Einrichten aus dem
Checkout, Befehle, Tests und Aufbau. Die Projektregeln stehen in
[AGENTS.md](../AGENTS.md).

## Übersicht

- [Voraussetzungen](#voraussetzungen)
- [Einrichten](#einrichten)
- [Befehle](#befehle)
- [Tests](#tests)
- [Paket und Release](#paket-und-release)
- [Projektaufbau](#projektaufbau)

## Voraussetzungen

| Werkzeug | Wofür |
|---|---|
| Bash 5 (Homebrew), Git, `jq`, `lsof`, Node.js | Skripte und Bash-Tests (`npm-publish` braucht `node`) |
| Deno 2 | `docs-check` und dessen Tests; `make setup` bringt es in die `.venv` mit, ein systemweites Deno ist nicht nötig |
| Python 3.14 oder neuer als `python3` im PATH | Entwicklungs-venv für die Python-Tests und Ruff (`PYTHON_BOOTSTRAP` wählt einen anderen Interpreter). Unter macOS steht `/usr/bin/python3` (3.9) sonst vor dem von Homebrew: `/opt/homebrew/bin` gehört im PATH davor, wie es `eval "$(brew shellenv)"` einrichtet |
| Pandoc | `dockerhub-readme` |
| `shellcheck` | `make lint` |
| BashLib | Voraussetzung. Makefile und pre-commit-Hook nehmen ein gesetztes `BASH_LIBS`, sonst `bashlib-path` aus `.tools/` dieses Checkouts, sonst aus der `.venv` (Entscheidung q-12, Konzept DevTools T-20); ein global per pipx installiertes zählt nicht, so gilt in jedem Worktree der Tag des Projekts. In die `.venv` installiert `make setup` BashLib mit dem Tag aus `pyproject.toml` über `devtools exec`: Mit der rechnerlokalen Zuordnung von DevTools kommt der Tag aus dem lokalen BashLib-Repo, auch ungepusht, sonst von GitHub |
| DevTools (`devtools`) | Einmal je Rechner installiert (Starter); `make setup`, `make install`, `make build`, `make build-check` und das Einlesen des Makefiles (`devtools tstamp`) rufen es mit `--project` auf. Den Tag nennt `.dev-tools.conf.sh` (`tstamp` mit `script-files` samt Inhalt der Starter ab v0.13.0); fehlt `devtools`, bricht `make setup` mit dem Installationsbefehl ab, `make install` installiert es selbst |
| clitheme | Voraussetzung ab 0.14.0; `make setup` bringt es nach `.tools/` (Tag in `.dev-tools.conf.sh`). `make help`, `make info`, `make hints` und die Statuszeilen geben über dessen `make.lib.sh` und `cli.lib.sh` aus (`CLI_LIBS`, sonst `clilib-path` aus `.tools/`); die Bash-Skripte `docs-check`, `dev-ports`, `npm-publish` und `repo-info` direkt über `cli.lib.sh` (`CLI_LIBS`, sonst `clilib-path`), die übrigen über BashLib, das dieselbe `cli.lib.sh` einbindet. `docs-check` und die Deno-Tests brauchen clitheme ab 0.14.0: Sie importieren dessen Deno-Paket `@mmit/clitheme` (`clitheme export --deno`) |

Dieselbe Mindestversion gilt für die Werkzeuge. Sie steht nur in
`requires-python` in `pyproject.toml`; `py-run.py` liest sie von dort
([Python-Version](tools/py-run.md#python-version-und-werkzeug-venv)), und
`make setup` prüft sie, bevor es die venv mit `python3` aus dem PATH anlegt
(oder mit `PYTHON_BOOTSTRAP`). Ist dieses Python älter, bricht `make setup` ab
und nennt Version und Pfad; nach der Installation eines neueren Pythons läuft
es wieder.

[↑ Übersicht](#übersicht)

## Einrichten

```bash
make setup
```

Das legt `.venv` mit den Paketen aus `requirements-dev.txt` an und aktiviert
den pre-commit-Hook aus `.githooks/`; Links auf Bibliotheks-Repos legt es
nicht an. `requirements-dev.txt` installiert
ProjectTools selbst editierbar (`-e .`). Damit kommen BashLib und Deno aus den
Abhängigkeiten in `pyproject.toml`; `make setup` braucht dafür Netz für Deno
und den BashLib-Tag: mit der rechnerlokalen Zuordnung von DevTools im lokalen
BashLib-Repo, sonst auf GitHub. In `pyproject.toml` steht immer die
GitHub-Quelle, nie ein lokaler Pfad. Die Make-Targets finden BashLib dann über `bashlib-path`
der `.venv` und Deno über `.venv/tools`. Danach bringt `devtools --project install`
die Werkzeuge aus `.dev-tools.conf.sh` nach `.tools/`; die Datei nennt keins,
weil BashLib nur in der `.venv` liegt, und devtools meldet „nichts zu tun“.
Außerhalb des Checkouts ändert `make setup` nichts. Ein frischer Klon braucht so
nur die Werkzeuge aus der Tabelle oben. Der Hook prüft vor jedem Commit die vorgemerkte
Doku wie `make docs-check`.

`make setup` ist der einzige Weg, das Projekt einzurichten, und lässt sich
beliebig oft aufrufen. Die Pakete gleicht es nur neu ab, wenn
`requirements-dev.txt`, eine eingebundene Requirements-Datei oder der Stempel
der Abhängigkeiten `.venv/.dependencies` neuer ist als die Stempeldatei
`.venv/.installed`. Den Stempel der Abhängigkeiten schreibt `devtools tstamp`
beim Einlesen des Makefiles, und nur, wenn sich in `pyproject.toml` die
Abhängigkeiten ändern; ein reiner Versionssprung nach `make tag-*` macht die
Einrichtung nicht veraltet. Die Befehle sind Bash-Starter unter `bin/`
(`script-files`), die `.venv/bin` als Kopie hält: Ein neuer Befehl in
`script-files` oder ein geänderter Starter `bin/projecttools` macht die
Einrichtung ebenfalls veraltet, auch das zählt `devtools tstamp`. Startet
`.venv/bin/python` nicht, etwa weil Homebrew die Python-Version der venv
entfernt hat, oder ist `.venv` ein Link, ist die Einrichtung veraltet, und
`make setup` baut die venv neu: `rm -rf .venv`, dann `python3 -m venv .venv`.
Bei einem Link entfernt `rm -rf` nur den Link, das Ziel bleibt bis auf den
Stempel `.dependencies` unberührt; lässt sich der Link nicht entfernen, bricht
`make setup` ab, bevor `venv` läuft.
Die
Prüf-Targets (`make check`, `make test`, `make test-bash`, `make test-deno`,
`make test-python`, `make lint`, `make docs-check`) und der pre-commit-Hook
richten selbst ein: Fehlt die
Einrichtung oder ist sie veraltet, etwa nach einem neuen Befehl in
`pyproject.toml`, führen sie zuerst `make setup` aus und prüfen danach; ist sie
aktuell, läuft kein `make setup`. Der Hook tut das im Checkout, nicht in seiner
Kopie des vorgemerkten Stands. Fehlt BashLib, etwa im frischen Klon, rufen
`make help`, `make info` und `make hints` zuerst `make setup` auf (Entscheidung
q-49), ebenso, wenn CLITheme in `.tools/` fehlt; mit beiden richten sie nichts
ein, auch bei veralteter Einrichtung.

Die Make-Targets verwenden immer die Skripte aus diesem Checkout, nicht die
aus `PROJECT_TOOLS` der Umgebung.

[↑ Übersicht](#übersicht)

## Befehle

| Befehl | Zweck |
|---|---|
| `make help` | Alle Targets mit ihrer Wirkung, im Kopf Projekt und Version aus `pyproject.toml` (`showMakeTargets` aus CLITheme, `readProjectVersion` aus BashLib); den letzten Release-Tag nennt `make hints` |
| `make info` | Pfade, BashLib, Python-Umgebung, `DEVTOOLS_TAG` und die Version des Starters `devtools` („fehlt“ ohne Starter) |
| `make hints` | Repo-Link, Installationsbefehle für ProjectTools und Tipps; `make install` mit dem Pfad des Hauptcheckouts, auch aus einem Worktree |
| `make install` | ProjectTools für den User aus dieser Arbeitskopie installieren, editierbar über `devtools exec -- pipx install --force --quiet --editable`: Die Befehle aus `bin/` (Bash-Starter) zeigen auf `src/` und ersetzen eine Installation per Release-Tag, BashLib kommt mit rechnerlokaler Zuordnung aus dem lokalen Repo. Braucht weder `make setup` noch BashLib; fehlt der Starter, installiert es ihn zuerst. Nur im Hauptcheckout, in einem Worktree bricht es ab und nennt den Hauptcheckout. Bei Erfolg steht nur die Statuszeile „✓ mmit-projecttools aus <Arbeitskopie>“ da; Meldungen von pipx erscheinen nur, wenn es scheitert, und make endet dann mit Fehler. Neue Befehle legt pipx nur beim Installieren an, danach erneut aufrufen |
| `make uninstall` | ProjectTools mit `pipx uninstall --quiet` entfernen und „✓ mmit-projecttools entfernt“ melden; scheitert pipx, steht seine Meldung da, und make endet mit Fehler. Ist es nicht installiert, sagt es das und endet ohne Fehler |
| `make check` | Voller Prüflauf: Doku-Prüfung, alle Tests und Lint; so prüft auch agent-lessons (`integration_check`) |
| `make test` | Doku-Prüfung, Bash-, Deno- und Python-Tests |
| `make lint` | Shellcheck, `deno lint` und Ruff |
| `make docs-check` | Nur die Doku-Prüfung; richtet eine veraltete `.venv` vorher mit `make setup` ein |
| `make status` | Git-Status und offene Blocker-Issues |
| `make clean` | Checkout zurücksetzen: `.venv`, `.tools`, `dist`, `build`, Test- und Lint-Caches; das nächste Target, das die Einrichtung braucht, ruft `make setup` selbst auf |
| `make build` | Wheel und sdist für externe User unter `dist/` bauen; fehlt die Einrichtung, holt es sie nach, statt mit „make setup“ abzubrechen. `devtools check-dist` bricht ab, wenn eine Abhängigkeit einen lokalen Pfad nennt, und weist auf Tags hin, die noch nicht auf GitHub liegen |
| `make build-check` | Das Wheel aus `dist/` wie ein externer User installieren, über `devtools build-check`: frische venv, ohne rechnerlokale Zuordnung, danach `projecttools --version`; die Ergebniszeile nennt die Version. Scheitert es, zeigt es die letzten Zeilen von pip und für jeden Tag, der noch nicht auf dem Remote liegt, den Push-Befehl |
| `make changelog` | `CHANGELOG.md` aus Tags und Commits neu schreiben, ohne Commit |
| `make tag-patch MSG="…"` | Release nur auf master, ohne Push: [`tag-version`](tools/tag-version.md) erhöht die Version und taggt, `changelog --commit` committet `CHANGELOG.md`, `tag-version --fast-forward` spult develop vor; ebenso `tag-minor`, `tag-major` (braucht BashLib ab v0.3.0, mit älterer bricht es ab). `CHANGELOG_LANGUAGE` (Standard `en`) wählt die Sprache |

Einzelne Teile laufen auch über `make test-bash`, `make test-deno` und
`make test-python`; `ARGS` reicht Optionen an pytest weiter, als einzelne
Wörter, ohne dass die Shell sie auswertet (Anführungszeichen darin gruppieren
also nicht):

```bash
make test-python ARGS="-k changelog"
```

[↑ Übersicht](#übersicht)

## Tests

**Vorausgesetzt ist Bash 5 aus Homebrew,** wie für BashLib; Skripte und Tests
nehmen die Bash aus dem PATH, die mitgelieferte `/bin/bash` von macOS zählt
nicht. Unter einer älteren Bash bricht `cli.lib.sh` von CLITheme mit
„✗ Bash 5 nötig“ und dem Hinweis `brew install bash` ab.

Was die Suiten besonders prüfen:

- **`tests/bash/tag-version.test.sh`** spielt den Board-Ablauf in Wegwerf-Repos
  nach (Merge-Commit nach develop, Fast-Forward nach master): Bump auf master
  ohne Changelog, `--fast-forward` nach einem Commit auf master, Abbrüche auf
  dem Ticket-Branch, bei weiterer Stufe und mit pushender BashLib, Projekt ohne
  develop, develop im Worktree; dazu die Erkennung (nur `main`, `main` und
  `master` mit `origin/HEAD`, `origin/HEAD` auf develop), Config und Optionen,
  `--stage none` und ungültige Branch-Namen; nichts landet im Remote.
- **`tests/bash/repo-info.test.sh`** prüft SSH-, HTTPS- und fehlenden Remote,
  Zugangsdaten in der Adresse, einen näheren deploy-Tag neben dem v-Tag und
  bösartige Werte, die in einem Makefile-Rezept nichts ausführen dürfen.
- **`tests/bash/pkg-link.test.sh`** stellt den Unfall nach, bei dem ein `mv`
  die Sicherung im fremden Repo ablegte; mit dem naiven `mv` fällt der Test.
- **`tests/bash/npm-publish.test.sh`** startet das Skript über seinen
  öffentlichen Aufruf gegen eine `npm`-Attrappe. Jede Grenze hat ihren eigenen
  Fall, geprüft gegen einen Mutanten, der die Korrektur zurückdreht.  
  Die TTY-Zusage läuft unter einem echten PTY (`script -q /dev/null`, mit
  Rückfall auf die GNU-Form) und prüft beide Deskriptoren. Pythons
  `pty.spawn` hängt auf macOS nach dem Kindprozess und taugt dafür nicht.
- **`tests/bash/dev-ports.test.sh`** startet echte Server auf freien Ports und
  prüft, dass Prozesse außerhalb des Projekts weiterlaufen und mehrfache, auch
  gleichzeitige Aufrufe gelingen.
- **`tests/bash/repo-status.test.sh`** legt echte Repos an: Hauptcheckout,
  Git-Worktree (`.git` als Datei), Ordner in einem fremden Repo und fehlender
  Pfad.
- **`tests/bash/makefile.test.sh`** startet `make` in einer Kopie mit leerer
  Umgebung und prüft nur, was das Makefile selbst zusagt: `require-setup` samt
  veralteter Stempeldatei (Versionssprung ohne, neue Abhängigkeit oder neuer
  Befehl mit `make setup`), `setup` mit BashLib aus der `.venv`, die Reihenfolge
  der Schritte von `tag-patch` mit Bare-Remote, dass ein Pfad mit
  `it's $(touch PWNED)` und ein `PYTHON_BOOTSTRAP` mit Quote nie ausgeführt
  werden, dass eine tote oder verlinkte `.venv` neu entsteht, ohne das Ziel
  eines Links zu leeren, dass ein `MSG` mit Quotes, `&`, `$` und `$(shell …)` unverändert in Tag
  und `CHANGELOG.md` ankommt, `install` und `clean`. `help`, `info` und `hints` rufen nur
  `make.lib.sh` und `cli.lib.sh` von CLITheme auf; deren Ausgabe prüft CLITheme. Was `tag-version`,
  `changelog` und `repo-info` tun, prüfen deren Suiten.
- **`tests/deno/docs-check.test.ts`** prüft die Regeln, mit Kanarienwerten in
  sensiblen Dateien; **`tests/deno/clitheme.test.ts`** die Ausgabe über
  `@mmit/clitheme` gegen `cli.lib.sh` von CLITheme und die Import-Map;
  **`tests/bash/docs-check.test.sh`** Config, Optionen und Exit-Codes.
- **`tests/deno/screenshots.test.ts`** startet `screenshots.sh` mit den Rechten
  wie im Einsatz gegen eine lokale Testseite auf `127.0.0.1` (darum
  `--allow-net=127.0.0.1` in `make test-deno`): Aufnahmen bei offener
  SSE-Verbindung, Doctor, ungültige Configs, Fehler im Lauf mit unverändertem
  Zielordner, erwartete Fehlerantworten (401 vor, 404 nach der Anmeldung) und
  die Schreibrechte. Chrome startet dabei echt und sichtbar; ohne
  Google Chrome (oder `CHROME_PATH`) scheitern diese Tests.
  **`tests/bash/screenshots.test.sh`** prüft Hilfe, Optionen, Config-Suche und
  die Beispiel-Config.
- **`tests/python/`** testet Changelog, Runner, `dockerhub-readme`,
  `publish` und `ai-models` mit temporären Git-Repositories und echten temporären venvs;
  **`test_publish.py`** ersetzt twine durch ein Skript, das seine Argumente
  mitschreibt, und lädt nichts hoch.
  **`test_ai_models.py`** lenkt `ai-models` über `AI_MODELS_<ANBIETER>_URL` und
  `AI_MODELS_CATALOG_URL` auf einen lokalen Server, der die drei Anbieter und den
  Katalog models.dev spielt; kein Netz nach außen, kein echter Schlüssel.
  **`test_package.py`** baut das pip-Paket, installiert es ohne
  Abhängigkeiten normal und editierbar und ruft die Befehle auf; BashLib kommt
  dabei aus `BASH_LIBS` oder `bashlib-path` der `.venv`, Deno aus dem PATH.

Für Python-Tests ohne Netz vorher Wheels herunterladen und
`PIP_NO_INDEX=1 PIP_FIND_LINKS=<wheel-ordner>` setzen.

`tests/python/test_cli_themes.py` vergleicht die Python-Ausgabe Byte für Byte
mit `cli.lib.sh` von CLITheme im selben Theme; es braucht clitheme samt Bash-Libs
(`CLI_LIBS` oder `clilib-path` aus `.tools/`).

Die deutschen gettext-Kataloge liegen unter `src/python/locales/de/`. Nach
Textänderungen die `.mo`-Datei neu übersetzen:

```bash
msgfmt <datei.po> -o <datei.mo>
```

[↑ Übersicht](#übersicht)

## Paket und Release

`pyproject.toml` ist die einzige Quelle für Version, Befehle und
Abhängigkeiten. Unter `dependencies` stehen BashLib (`mmit-bashlib` mit
Release-Tag aus github.com/MikeMitterer/bash-lib) und `deno`; welche Skripte
ins Paket kommen, steht unter `[tool.setuptools.package-data]`. Im Paket
liegen sie unter `projecttools/tools/`; `projecttools.cli` startet sie von dort
oder bei `pipx install -e` (`make install`) direkt aus `src/`.

Das Paket verlangt Python 3.14 oder neuer (`requires-python`).
`test_package.py` prüft, dass sich alle Abhängigkeiten vom Paketindex für die
Mindestversion aus `requires-python` auflösen lassen.

Ein Release ist ein Tag `vX.Y.Z+JJMMTT.HHMM.hash` auf `master`, dessen
Versionsanteil zu `version` passt. Für eine neue BashLib-Version zuerst deren
Tag im lokalen BashLib-Repo setzen, dann den Tag in `dependencies` anheben;
`test_pinned_bashlib_tags_only_locally` prüft, dass er nur lokal taggt.

Für externe User baut `make build` das Paket unter `dist/` und lässt kein
Paket mit lokalem Pfad durch. `make build-check` belegt danach, dass es sich
ohne lokale Repos installieren lässt:

```bash
make build
make build-check
```

Auf diesem Rechner scheitert `make build-check`, solange ein verlangter Tag,
etwa der BashLib-Tag, nur lokal existiert; die Meldung nennt dann je Tag den
Befehl `git -C <repo> push --follow-tags` für das jeweilige Repo. `make install` baut dagegen kein Paket: Es
installiert diese Arbeitskopie editierbar.

`make tag-patch` (ebenso `tag-minor`, `tag-major`) erledigt alles lokal, nur
auf `master`, in drei Schritten: [`tag-version.sh`](tools/tag-version.md)
mit Bump, Version-Commit und Tag, dann der Changelog-Commit mit
[`changelog --commit`](tools/changelog.md#einbindung-beim-release), zuletzt
`tag-version.sh --fast-forward`, das `develop` auf `master` vorspult. Gepusht
wird nichts; veröffentlicht wird danach von Hand:

```bash
git push --follow-tags origin master develop
```

Auf einem anderen Branch, wenn `develop` weiter ist oder die BashLib vor
v0.3.0 selbst pusht, bricht es vor dem Bump ab und nennt den nächsten
Schritt. Scheitert nur der Changelog-Schritt, bleibt das Release:
`changelog --commit` und `tag-version.sh --fast-forward` wiederholen, nicht
erneut bumpen.

[↑ Übersicht](#übersicht)

## Projektaufbau

| Pfad | Inhalt |
|---|---|
| `bin/` | Bash-Starter der Befehle des Pakets: `projecttools`, die übrigen sind Links darauf; laufen ohne Python-Starter, auch wenn der Interpreter der venv fehlt |
| `src/bash/` | Bash-Skripte; `dockerhub-readme.sh` ist ein Link auf `py-run.py` |
| `src/python/` | Python-Werkzeuge, der Runner `py-run.py` und das Paket `projecttools` mit dem Python-Teil der Befehle (`projecttools/cli.py`) |
| `src/deno/` | Die Prüfung von `docs-check` und `clitheme-map.ts`, die Import-Map für das Deno-Paket `@mmit/clitheme` der installierten clitheme-Version |
| `tests/` | Tests je Sprache: `bash/`, `deno/`, `python/` |
| `scripts/` | `test-bash.sh` für das Makefile |
| `docs/` | Diese Seite, die Werkzeug-Dokumente unter `docs/tools/` und weitere Anleitungen |

[↑ Übersicht](#übersicht)
