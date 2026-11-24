# Konzept: publish – veröffentlichen vom Release-Tag

Stand: 2026-11-24. Entstanden in DevTools (Konzept C-55, umgestellt mit
DevTools T-57) und von dort hierher übernommen; umgesetzt mit ProjectTools
T-88, Befehl beschrieben in [publish](../tools/publish.md). Schließt an das Konzept „install, setup und build“ von
DevTools an (dort docs/konzepte/install-setup-build.md, T-43, Abschnitt PyPI).

## Kurzfassung

**Veröffentlicht wird nur von einem Stand, auf dem der Release-Tag der Version
liegt; der Changelog-Commit von `make tag-*` direkt auf dem Tag zählt dazu.**

- **`changelog` und `tag-*` bleiben unabhängig** (Mike, 2026-11-24: „changelog
  und tag-* - die beide Funktionalitäten müssen auch noch unabhängig
  voneinander funktionieren. Nicht dass die eine immer die andere bedingt“).
  `make tag-*` schreibt `CHANGELOG.md` weiter nach dem Tag; der zuerst
  geplante Umbau (Changelog vor dem Tag, ProjectTools T-87) entfällt.
- **Die Release-Regel ist klein:** sauberer Stand, Release-Tag der Version
  auf HEAD oder unter einem reinen Changelog-Commit, Tag unverändert in
  `origin`.
- **`publish <kanal>` aus ProjectTools** prüft die Regel und übergibt an das
  Werkzeug des Kanals: twine für PyPI, `npm-publish` für npm. Nur dieses
  Werkzeug liest Zugangsdaten. ProjectTools führt die ganze Release-Kette
  (`tag-version`, `changelog`, `npm-publish`); `publish` ist ihr letzter
  Schritt.
- **Docker bleibt bei make push der Docker-Projekte** (Mike, 2026-11-24: „Docker bleibt bei
  make push“): Der Image-Tag weist Commits nach dem Tag selbst aus
  (`.aheadN`).
- **Veröffentlicht wird weiter nur auf Mikes Ansage** (Konzept T-43).

## Ausgangslage

Gemessen am 2026-11-24.

**`make tag-*` setzt den Tag nie auf die Spitze des Release-Branches.** Das
Rezept ruft `tag-version <stufe>` (Bump-Commit und Tag), dann
`changelog --commit`, dann `tag-version --fast-forward`. In DevTools liegt
`v0.7.0+261119.1249.b3946` auf dem Bump-Commit `b394684`; `master` steht einen
Commit weiter auf `9c5a296` „docs(changelog): update release history“,
`git tag --points-at master` ist leer, und `git diff --name-only` vom Tag bis
`master` nennt nur `CHANGELOG.md`. Dasselbe Bild hat C-55 für clitheme v0.12.0
und v0.13.0 festgehalten.

| Stelle | Prüfung heute | Folge |
|---|---|---|
| clitheme scripts/publish.sh (T-57) | Tag `v<version>+…` auf HEAD | scheitert nach jedem `make tag-*`; Ausweg ist ein Wechsel auf den Tag von Hand |
| clitheme T-58 (angehalten) | Release-Branch, sauber, seit dem Tag nur `CHANGELOG.md` | funktioniert, braucht aber eine Ausnahme und den Release-Branch aus `tag-version --example` |
| `gitDockerTag 1` (BashLib) | kein Commit nach dem Tag | auf dem Release-Branch nie erfüllt |
| `npm-publish` (ProjectTools) | Anmeldung, Version noch frei | keine Prüfung gegen den Tag |

**Bei PyPI und npm ist die Version die einzige Kennung.** Beide nehmen eine
Version nur einmal an; ein Paket `0.13.0` mit Code nach dem Tag sieht aus wie
das Release und lässt sich nicht ersetzen.

**Bei Docker steht der Stand im Image-Tag** (Mike, 2026-11-24: „Docker build
funktioniert aus meiner Sicht aber gut. Bei Code-Änderungen nach dem Tag ist
die Version die gepublisht wird dann eben "dirty"“). `gitDockerTag` hängt beim
Default `STRICT=2` für Commits nach dem Tag `.aheadN` an, etwa
`0.1.0-260412.1030.def34.ahead3`; nicht committete Änderungen brechen dort mit
Exit 3 ab. `pushImage2DockerHub` lädt diesen Build-Tag und `latest` hoch;
überschrieben wird nur `latest`. Die Aussage in C-55, ein Versions-Tag werde
überschrieben, trifft nicht zu.

## Changelog nach dem Tag

**`make tag-*` bleibt, wie es ist; die Release-Regel nimmt den
Changelog-Commit an.** Zuerst war geplant, das Changelog vor Commit und Tag zu
schreiben (Mike, 2026-11-24: „Was ist eigentlich wenn das Changelog.md vor!!!
dem jeweiligen Tag geschrieben wird“). Das hätte `changelog` und `tag-version`
aneinander gebunden: Die Überschrift eines Release nennt den vollen Tag mit dem
Hash des getaggten Commits, und ein Commit kann seinen eigenen Hash nicht
enthalten. Format und Werkzeuge hätten umgebaut werden müssen (ProjectTools
T-87, abgelehnt).

Stattdessen gilt der Tag auch dann als Release-Stand, wenn er direkt unter
HEAD liegt und HEAD

- kein Merge ist,
- einen Betreff mit `docs(changelog):` hat und
- nur `CHANGELOG.md` ändert.

Genau diesen Commit legt `changelog --commit` im Rezept `make tag-*` an
(gemessen am Release BashLib 0.15.0: Tag `v0.15.0+261124.1611.6224d` auf dem
Bump-Commit, danach `docs(changelog): update release history` als Spitze von
master). Veröffentlicht wird damit von HEAD, mit dem vollständigen Changelog.

**Grenze:** Wer direkt vom Tag installiert (`pipx install …@<tag>`), bekommt
ein `CHANGELOG.md` ohne den Abschnitt dieses Releases; auf dem Release-Branch
steht er.

## Die Release-Regel

**Ein Stand darf die Version V veröffentlichen, wenn alle drei Punkte
gelten.** Der erste, der nicht gilt, beendet den Lauf mit Exit 1 und nennt den
nächsten Befehl.

| # | Bedingung | Prüfung | Meldung nennt |
|---|---|---|---|
| 1 | Der Stand ist sauber, auch ohne unversionierte Dateien | `git status --porcelain` ist leer | die Dateien |
| 2 | Auf HEAD liegt ein Release-Tag der Version V, oder er liegt auf `HEAD^` und HEAD ist ein reiner Changelog-Commit ([Changelog nach dem Tag](#changelog-nach-dem-tag)) | `git tag --points-at HEAD` bzw. `HEAD^`, gefiltert mit dem Muster für Release-Tags (`v[0-9]*` wie `repo-info --release-tag`), Version gleich V | `make tag-patch\|minor\|major`, oder `git switch --detach <tag>`, wenn es den Tag weiter hinten gibt; bei einem anderen Commit auf dem Tag dazu den Grund |
| 3 | Der Tag liegt als dasselbe Objekt in `origin` | `git ls-remote --tags origin refs/tags/<tag>` gegen `git rev-parse refs/tags/<tag>` | `git push --follow-tags` |

**Der Release-Branch gehört nicht zur Regel.** `tag-version` taggt nur auf dem
Release-Branch; ein Tag auf HEAD belegt also, dass dieser Commit dort als
Release entstand. Damit gilt die Regel auch auf einem losgelösten Checkout des
Tags, und `publish` muss den Release-Branch nicht kennen. Wer von Hand auf
einem anderen Branch taggt, umgeht `tag-version` bewusst; das fängt die Regel
nicht ab.

**Jeder andere Commit nach dem Tag verlangt ein neues Release**, auch ein
abgenommenes Ticket auf dem Release-Branch. Das ist gewollt: Der Stand ist dann nicht mehr
das Release.

**V kommt vom Artefakt, nicht aus der Arbeitskopie:** bei PyPI aus den Namen
der übergebenen Pakete, Wheels wie sdists, die alle dieselbe Version tragen
müssen; bei npm aus `version` in `package.json`.

**Probeziele brauchen die Regel nicht.** TestPyPI läuft ohne sie, wie in
clitheme T-57: Dort wird vor dem Release geprobt, also bevor es den Tag gibt.

**Die Regel liegt in ProjectTools, in `publish`** (Mike, 2026-11-24: „Soll
"publish" wirklich in DevTools kommen und nicht in ProjectTools? Dort befinden
sich tag-* und Changelog?“ und „ja, stell auf ProjectTools um“). Dort entstehen
Tag und Changelog, und dort liegt schon `npm-publish`, an das `publish npm`
übergibt. Jedes Projekt hat ProjectTools ohnehin in `.tools/` (für `make tag-*`
und den Hook). DevTools bleibt bei Installieren, Prüfen und Aktualisieren der
Werkzeuge; `devtools check-dist` prüft gebaute Pakete weiter beim Bauen.

**`gitDockerTag` und `STRICT` ändern sich nicht.** Docker gehört nicht zu
`publish`; ein Image vom Release-Branch trägt nach `make tag-*` weiter
`.ahead1` für den Changelog-Commit.

## publish

```sh
publish pypi dist/*        # Release-Regel, twine check, twine upload
publish testpypi dist/*    # ohne Release-Regel
publish npm                # Release-Regel, npm-publish --publish
publish pypi -n dist/*     # nur prüfen, nichts hochladen
```

**Der Kanal ist ein Wort aus einer festen Liste**; ein anderes endet mit Exit 2
und der Liste. `publish` steht mit der Wirkung „veröffentlicht“ in den
Befehlen von ProjectTools und damit in `--help` und `--skill`.

| Kanal | Ablauf | Zugangsdaten liest | fehlt die Anmeldung |
|---|---|---|---|
| `pypi` | Release-Regel, `twine check --strict`, `twine upload --non-interactive --repository pypi` | twine aus `~/.pypirc` | twine bricht ab; `publish` nennt den Abschnitt `[pypi]` |
| `testpypi` | wie `pypi`, ohne Release-Regel | twine aus `~/.pypirc` | wie `pypi` |
| `npm` | Release-Regel, `npm-publish --publish` | npm aus seiner eigenen Konfiguration | `npm-publish` startet `npm login`; diese Abfrage gehört npm (Token, OTP) |

- **twine kommt aus der `.venv` des Projekts** (Entwicklungs-Extra, wie in
  clitheme); fehlt es, nennt `publish` `make setup`. ProjectTools bekommt
  keine neue Abhängigkeit.
- **npm lädt nicht doppelt.** Anmeldung, Hochladen und Nachsehen bleiben in
  `npm-publish`; `publish` reicht den Exit-Code durch.
- **`publish` fragt in keinem Kanal nach einem Passwort.** Nur npm fragt selbst,
  wenn die Anmeldung fehlt; `npm-publish --status` zeigt das vorab.
- **Keine Shell, feste Argumente:** Kanal und Dateien gehen als einzelne
  Argumente an das Werkzeug; Dateinamen stehen hinter `--`.

**Docker ist kein Kanal von `publish`.** Docker-Projekte
veröffentlichen weiter mit ihrem Target push, also `docker/build.sh --push`: BashLib
meldet sich mit `docker login --password-stdin` aus `DOCKER_PW_FILE` an, und
`build.sh` prüft Build-Nachweis und Release-Tag in `origin` selbst.

**Im Makefile** hängt das Target `publish` an `build` und ruft den Befehl aus
`.tools/`, wie `make tag-*` `tag-version`:

```makefile
.PHONY: publish-test publish
publish-test: build require-tools ## Paket auf TestPyPI veröffentlichen, Probelauf vor publish
	@publish testpypi dist/*
publish: build require-tools ## Paket {version} auf PyPI veröffentlichen, nur vom Release-Tag
	@publish pypi dist/*
```

npm-Projekte ersetzen den Aufruf von `npm-publish --publish` durch
`publish npm`.

## Aufbau und Sicherheit

ProjectTools führt kein Sicherheits- und kein Qualitätsprofil (Stand
2026-11-24, `docs/` ohne Profil). Die Punkte gelten für ProjectTools T-88:

**Aufbau:** Die Aufrufe von twine und `npm-publish` liegen gebündelt an einer
Stelle, die git-Aufrufe der Release-Regel bei den übrigen git-Zugriffen von
ProjectTools (`git_access/`); die Befehlsliste verbindet nur.

**Sicherheit:**

- **Geheimnisse:** weiter keine. `~/.pypirc` und die npm-Konfiguration öffnet
  nur das Werkzeug des Kanals.
- **Zugriffe von außen:** `publish` schreibt nach außen, wie schon
  `npm-publish` und `dockerhub-readme`; eine Version auf PyPI und npm lässt
  sich nicht zurückholen.
- **Ausführung:** neue Befehle `twine` und `npm-publish`, als Argumentliste
  ohne Shell und ohne die Git-Variablen des Aufrufers (T-37); dazu
  `git status`, `git tag --points-at` und `git rev-parse`.
- **Nur auf Ansage:** „Veröffentlicht wird nur auf Mikes Ansage“ ist eine
  Regel für Agenten und Makefiles, keine technische Sperre: Wer
  `publish` aufruft und die Zugangsdaten des Rechners hat, lädt hoch. Das
  Target `publish` hängt deshalb an keinem anderen Target.

## Folgetickets

Jedes nennt dieses Konzept und die anderen (Regel `mehrere-repos`).

| Ticket | Inhalt | nach |
|---|---|---|
| BashLib T-83 (erledigt) | dokumentiert, dass `semVerBump` Vorgemerktes in den Bump-Commit nimmt; nichts hängt mehr davon ab | – |
| ProjectTools T-88 | `publish` mit Release-Regel für `pypi`, `testpypi` und `npm` nach diesem Konzept, samt Ausnahme für den Changelog-Commit (aus T-89) | – |
| clitheme T-60 | Makefile ruft `publish` aus ProjectTools; dort entfallen scripts/publish.sh und tests/test_publish.py; T-58 und T-59 schließen als ersetzt | ProjectTools T-88 |
| DevTools T-58 | `docs/konzepte/publish.md` in DevTools durch einen Verweis hierher ersetzen | ProjectTools T-88 |

Ersetzt und verworfen: DevTools T-56 (`devtools publish`), clitheme T-59
(Makefile über `devtools publish`), ProjectTools T-87 (Changelog vor dem Tag)
und T-89 (in T-88 aufgegangen).

Das Board führt keine Vorgänger aus einem anderen Projekt; die Reihenfolge
steht deshalb im Hintergrund der Tickets.

Die Docker-Projekte brauchen kein Ticket. Die Skills makefile-conventions und
versioning-conventions haben kein Board; das Target `publish` aus diesem
Konzept übernehmen sie nach der Abnahme von ProjectTools T-88. Das Rezept
`tag-*` bleibt unverändert.

## Prüfung

Für die Umsetzung, je in einem künstlichen Repo mit echtem git:

- `publish pypi -n` mit dem Tag auf HEAD und in `origin`: Exit 0; ebenso
  nach dem Ablauf von `make tag-*` (Bump mit Tag, dann `changelog --commit`).
- Ein anderer Commit nach dem Tag, ein Changelog-Commit, der mehr als
  `CHANGELOG.md` ändert, eine unversionierte Datei, Tag nur lokal, Paket mit
  anderer Version: je Exit 1 mit Grund und nächstem Befehl.
- `publish pypi` ohne Abschnitt in `~/.pypirc`: bricht ab, ohne nach
  einem Passwort zu fragen.
- `publish testpypi` läuft ohne Tag bis zur Prüfung von twine.
