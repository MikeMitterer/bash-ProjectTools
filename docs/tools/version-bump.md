# version-bump.sh — Version heben und taggen, Stufe vorspulen

[← README](../../README.md)

`version-bump.sh` hebt auf dem Release-Branch die Version und setzt den Tag.
Mit `--fast-forward` spult es danach die Stufe davor auf den Release-Branch
vor. `CHANGELOG.md` schreibt es nicht; das erledigt `make tag-patch` (ebenso
`tag-minor`, `tag-major`) zwischen den
beiden Aufrufen mit [`changelog --commit`](changelog.md). Alles bleibt lokal;
veröffentlicht wird danach von Hand.

Voraussetzungen: BashLib ab v0.3.0 (deren `semVerBump` taggt nur lokal) und
Git. Als pipx-Paket installiert heißt der Befehl `version-bump` (siehe
[README](../../README.de.md#schnellstart)); Hilfe und Tipps nennen dann
diesen Namen.

## Übersicht

- [Aufruf](#aufruf)
- [Release-Branch und Stufe](#release-branch-und-stufe)
- [Format `.version-bump.conf.sh`](#format-version-bumpconfsh)
- [Warum nur auf master](#warum-nur-auf-master)
- [Ablauf](#ablauf)
- [Abbrüche und Exit-Codes](#abbrüche-und-exit-codes)
- [Einbindung in ein Makefile](#einbindung-in-ein-makefile)

## Aufruf

Auf dem Release-Branch, im Projekt-Root:

```bash
version-bump.sh minor --message "Neue Befehle"   # neue Funktion
version-bump.sh patch                            # Korrektur
version-bump.sh --fast-forward                   # develop auf master vorspulen
version-bump.sh major --branch main --stage next # anderer Release-Branch und andere Stufe
```

| Angabe | Bedeutung |
|---|---|
| `major` \| `minor` \| `patch` | Teil der Version, der steigt (SemVer); setzt den Tag |
| `-m` \| `--message MSG` | Nachricht des annotierten Tags; sie erscheint als Kurztext des Releases im Changelog |
| `-f` \| `--fast-forward` | Nur die Stufe auf den Release-Branch vorspulen; ohne `major` \| `minor` \| `patch` und `--message` |
| `-b` \| `--branch NAME` | Release-Branch; ohne Angabe aus der Config oder erkannt (siehe [unten](#release-branch-und-stufe)) |
| `-s` \| `--stage NAME` | Stufe davor; `none` schaltet sie ab; ohne Angabe aus der Config, sonst `develop`, wenn es den Branch gibt |
| `-c` \| `--config FILE` | Andere Config statt `.version-bump.conf.sh` im Arbeitsverzeichnis |
| `-e` \| `--example` | Gültige Config mit den erkannten Werten auf stdout |

Ohne Argument und mit `-h` | `--help` zeigt `version-bump.sh` nur die Hilfe.

[↑ Übersicht](#übersicht)

## Release-Branch und Stufe

`master` mit `develop` davor ist nur eine Konvention. Ohne Angabe gilt, in
dieser Reihenfolge:

1. **Optionen** `--branch` und `--stage`.
2. **Config** `.version-bump.conf.sh` mit `RELEASE_BRANCH` und `STAGE_BRANCH`.
3. **Erkennung:** Release-Branch ist `main` oder `master`, je nachdem, welcher
   Branch existiert. Gibt es beide, entscheidet `origin/HEAD`, wenn es auf
   einen der beiden zeigt, sonst `master`. Gibt es keinen, gilt `origin/HEAD`
   oder `init.defaultBranch`, wenn es den Branch lokal gibt. Die Stufe ist
   `develop`, wenn es den Branch gibt.

`origin/HEAD` allein entscheidet nie: Im GitFlow ist `develop` oft der
Standard-Branch auf GitHub, getaggt wird aber auf `master`.

**Nur `main`, ohne `develop`:** Es braucht weder Option noch Config.

```bash
version-bump.sh patch           # Version und Tag auf main
version-bump.sh --fast-forward  # meldet „keine Stufe“, Exit 0
```

**`master` mit `develop`** (wie bei ProjectTools): ebenfalls ohne Angabe;
`--fast-forward` spult `develop` auf `master` vor.

**Stufe abschalten**, wenn `develop` existiert, aber nicht vorgespult werden
soll: `--stage none` oder in der Config `STAGE_BRANCH=""`. Dann prüft der Bump
die Stufe nicht, und `--fast-forward` meldet „keine Stufe“.

Namen aus Option und Config gehen nur als gültige Branch-Namen an Git
(`git check-ref-format --branch`, kein führendes `-`); sonst bricht
`version-bump.sh` vor jeder Änderung ab.

[↑ Übersicht](#übersicht)

## Format `.version-bump.conf.sh`

Die Config ist optional und liegt im Projekt-Root. Sie ist ein Bash-Snippet,
das `version-bump.sh` sourct; eine Starter-Config mit den erkannten Werten
schreibt:

```bash
version-bump.sh --example > .version-bump.conf.sh
```

| Schlüssel | Bedeutung |
|---|---|
| `RELEASE_BRANCH` | Release-Branch, auf dem Version und Tag entstehen |
| `STAGE_BRANCH` | Stufe, die `--fast-forward` vorspult; leer heißt keine Stufe |

Fehlt ein Schlüssel, gilt für ihn die Erkennung. Aus der Umgebung zählen
`RELEASE_BRANCH` und `STAGE_BRANCH` nicht, nur aus der Config.

```bash
RELEASE_BRANCH="main"
STAGE_BRANCH=""
```

[↑ Übersicht](#übersicht)

## Warum nur auf master

Mit dem agent-lessons-Board laufen Tickets über `develop` (Review) nach
`master` (Abnahme, Fast-Forward); übernommen wird per Merge-Commit. Ein Tag
auf einem Ticket-Branch liegt neben der First-Parent-Historie, und
[changelog](changelog.md) lässt dieses Release aus. Jeder Commit auf
`master` nach dem Tag, etwa der Changelog-Commit, blockiert das nächste
Fast-Forward von `develop`; deshalb ist das Vorspulen ein eigener Aufruf, der
zuletzt läuft.

[↑ Übersicht](#übersicht)

## Ablauf

1. **Prüfen, vor jeder Änderung:** HEAD steht auf dem Release-Branch, die
   Stufe ist nicht weiter, und die BashLib taggt nur lokal.
2. **Version und Tag:** `semVerBump` aus BashLib hebt die Version in der
   Versionsdatei (`pyproject.toml`, `package.json` oder `VERSION`), committet
   und setzt den Tag `v<Version>+YYMMDD.HHMM.hash`. Gemeldet werden Version
   alt → neu und der Tag.
3. **Changelog:** nicht hier, sondern im Makefile:
   `changelog --commit` schreibt und committet `CHANGELOG.md`.
4. **Stufe (`--fast-forward`):** Ist sie weiter als der Release-Branch, bricht
   es ab. Ist sie in einem Worktree ausgecheckt, spult es dort per
   `merge --ff-only` vor, sonst per `update-ref` mit dem bisherigen Stand. Ohne
   Stufe meldet es „keine Stufe“ und endet mit 0. Zum Schluss steht der Befehl
   zum Veröffentlichen da:

```bash
git push --follow-tags origin master develop
```

Scheitert der Changelog-Schritt, bleibt das Release; dann
`changelog --commit` und `version-bump.sh --fast-forward` wiederholen, nicht
erneut heben.

[↑ Übersicht](#übersicht)

## Abbrüche und Exit-Codes

Jeder Abbruch nennt die Lage auf stderr und darunter den nächsten Schritt als
eigene Zeile. Abbrüche vor dem Bump ändern weder Version noch Tag. Die BashLib
prüft `version-bump.sh` beim Heben vor allen anderen Angaben; nur die Hilfe
geht auch mit einer älteren BashLib.

| Exit | Lage | Nächster Schritt |
|---|---|---|
| 0 | Version und Tag gesetzt bzw. Stufe vorgespult | `git push --follow-tags …` |
| 1 | Fehler, etwa kein Git-Repository, unbekannte Stufe oder unbekannter Release-Branch, fehlende `--config`-Datei, ungültiger Branch-Name in der Config | steht in der Meldung |
| 2 | Aufruf falsch, auch `--fast-forward` zusammen mit `major` \| `minor` \| `patch` oder `--message`, ungültiger Branch-Name in `--branch` oder `--stage` | `version-bump.sh --help` |
| 3 | HEAD nicht auf dem Release-Branch | `git switch master && version-bump.sh patch` |
| 4 | Stufe ist weiter als der Release-Branch | `git log --oneline master..develop`, erst abnehmen |
| 5 | BashLib vor v0.3.0, deren `semVerBump` selbst pusht | `BASH_LIBS=/pfad/zu/BashLib/src version-bump.sh patch` |
| 6 | `semVerBump` gescheitert, etwa Arbeitsbaum nicht sauber; dessen Meldung und Status stehen darüber | Ursache beheben; stand schon der Version-Commit: `git reset --keep HEAD~1` |

Die Codes von `semVerBump` reicht `version-bump.sh` nie durch: Sie
überschneiden sich mit 3 bis 5, die hier eine eigene Bedeutung haben.

[↑ Übersicht](#übersicht)

## Einbindung in ein Makefile

Ein Rezept für alle `tag-*`-Targets, mit dem Changelog zwischen Bump und
Vorspulen:

```makefile
CHANGELOG_LANGUAGE ?= en
export CHANGELOG_LANGUAGE

tag-major tag-minor tag-patch: precheck
	@version-bump "$(patsubst tag-%,%,$@)" --message "$${MSG:-}"
	@LANGUAGE="$${CHANGELOG_LANGUAGE}" changelog --commit
	@version-bump --fast-forward
```

`CHANGELOG_LANGUAGE` legt die Sprache von `CHANGELOG.md` fest, unabhängig von
`LANG`. Ohne pipx-Paket stehen dort `"$${PROJECT_TOOLS}/bash/version-bump.sh"`
und `"$${PROJECT_TOOLS}/bash/changelog.sh"`; so bindet es auch das Makefile
von ProjectTools ein.

[↑ Übersicht](#übersicht)
