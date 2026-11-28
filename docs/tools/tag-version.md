# tag-version.sh — Version heben und taggen, Stufe vorspulen

[← README](../../README.md)

`tag-version.sh` hebt auf dem Release-Branch die Version und setzt den Tag.
Mit `--fast-forward` spult es danach die Stufe davor auf den Release-Branch
vor. `CHANGELOG.md` schreibt es nicht; das erledigt `make tag-patch` (ebenso
`tag-minor`, `tag-major`) zwischen den
beiden Aufrufen mit [`changelog --commit`](changelog.md). Alles bleibt lokal;
veröffentlicht wird danach von Hand.

Voraussetzungen: BashLib ab v0.3.0 (deren `semVerBump` taggt nur lokal),
clitheme ab 0.14.0 im `PATH` (Ausgabe im Theme) und Git. Als pipx-Paket installiert heißt der Befehl `tag-version` (siehe
[README](../../README.de.md#schnellstart)); Hilfe und Tipps nennen dann
diesen Namen.

## Übersicht

- [Aufruf](#aufruf)
- [Release-Branch und Stufe](#release-branch-und-stufe)
- [Format `.tag-version.conf.sh`](#format-tag-versionconfsh)
- [Warum nur auf master](#warum-nur-auf-master)
- [Ablauf](#ablauf)
- [Abbrüche und Exit-Codes](#abbrüche-und-exit-codes)
- [Einbindung in ein Makefile](#einbindung-in-ein-makefile)

## Aufruf

Auf dem Release-Branch, im Projekt-Root:

```bash
tag-version.sh minor --message "Neue Befehle"   # neue Funktion
tag-version.sh patch                            # Korrektur
tag-version.sh --fast-forward                   # develop auf master vorspulen
tag-version.sh major --branch main --stage next # anderer Release-Branch und andere Stufe
```

| Angabe | Bedeutung |
|---|---|
| `major` \| `minor` \| `patch` | Teil der Version, der steigt (SemVer); setzt den Tag |
| `-m` \| `--message MSG` | Nachricht des annotierten Tags; sie erscheint als Kurztext des Releases im Changelog |
| `-f` \| `--fast-forward` | Nur die Stufe auf den Release-Branch vorspulen; ohne `major` \| `minor` \| `patch` und `--message` |
| `-b` \| `--branch NAME` | Release-Branch; ohne Angabe aus der Config oder erkannt (siehe [unten](#release-branch-und-stufe)) |
| `-s` \| `--stage NAME` | Stufe davor; `none` schaltet sie ab; ohne Angabe aus der Config, sonst `develop`, wenn es den Branch gibt |
| `-c` \| `--config FILE` | Andere Config statt `.tag-version.conf.sh` im Arbeitsverzeichnis |
| `-e` \| `--example` | Gültige Config mit den erkannten Werten auf stdout |

Ohne Argument und mit `-h` | `--help` zeigt `tag-version.sh` nur die Hilfe.

[↑ Übersicht](#übersicht)

## Release-Branch und Stufe

`master` mit `develop` davor ist nur eine Konvention. Ohne Angabe gilt, in
dieser Reihenfolge:

1. **Optionen** `--branch` und `--stage`.
2. **Config** `.tag-version.conf.sh` mit `RELEASE_BRANCH` und `STAGE_BRANCH`.
3. **Erkennung:** Release-Branch ist `main` oder `master`, je nachdem, welcher
   Branch existiert. Gibt es beide, entscheidet `origin/HEAD`, wenn es auf
   einen der beiden zeigt, sonst `master`. Gibt es keinen, gilt `origin/HEAD`
   oder `init.defaultBranch`, wenn es den Branch lokal gibt. Die Stufe ist
   `develop`, wenn es den Branch gibt.

`origin/HEAD` allein entscheidet nie: Im GitFlow ist `develop` oft der
Standard-Branch auf GitHub, getaggt wird aber auf `master`.

**Nur `main`, ohne `develop`:** Es braucht weder Option noch Config.

```bash
tag-version.sh patch           # Version und Tag auf main
tag-version.sh --fast-forward  # meldet „keine Stufe“, Exit 0
```

**`master` mit `develop`** (wie bei ProjectTools): ebenfalls ohne Angabe;
`--fast-forward` spult `develop` auf `master` vor.

**Stufe abschalten**, wenn `develop` existiert, aber nicht vorgespult werden
soll: `--stage none` oder in der Config `STAGE_BRANCH=""`. Dann prüft der Bump
die Stufe nicht, und `--fast-forward` meldet „keine Stufe“.

Namen aus Option und Config gehen nur als gültige Branch-Namen an Git
(`git check-ref-format --branch`, kein führendes `-`); sonst bricht
`tag-version.sh` vor jeder Änderung ab.

[↑ Übersicht](#übersicht)

## Format `.tag-version.conf.sh`

Die Config ist optional und liegt im Projekt-Root. Sie ist ein Bash-Snippet,
das `tag-version.sh` sourct; eine Starter-Config mit den erkannten Werten
schreibt:

```bash
tag-version.sh --example > .tag-version.conf.sh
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

In v0.6.0 hieß der Befehl `release`, danach auf develop eine Zeit lang
`version-bump` mit der Config `.version-bump.conf.sh`. Diese Datei liest
`tag-version` nicht mehr; ein Projekt, das sie hat, benennt sie um:

```bash
git mv .version-bump.conf.sh .tag-version.conf.sh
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
`changelog --commit` und `tag-version.sh --fast-forward` wiederholen, nicht
erneut heben.

[↑ Übersicht](#übersicht)

## Abbrüche und Exit-Codes

Jeder Abbruch nennt die Lage auf stderr und darunter den nächsten Schritt als
eigene Zeile. Abbrüche vor dem Bump ändern weder Version noch Tag. Die BashLib
prüft `tag-version.sh` beim Heben vor allen anderen Angaben; nur die Hilfe
geht auch mit einer älteren BashLib.

| Exit | Lage | Nächster Schritt |
|---|---|---|
| 0 | Version und Tag gesetzt bzw. Stufe vorgespult | `git push --follow-tags …` |
| 1 | Fehler, etwa kein Git-Repository, unbekannte Stufe oder unbekannter Release-Branch, fehlende `--config`-Datei, ungültiger Branch-Name in der Config | steht in der Meldung |
| 2 | Aufruf falsch, auch `--fast-forward` zusammen mit `major` \| `minor` \| `patch` oder `--message`, ungültiger Branch-Name in `--branch` oder `--stage` | `tag-version.sh --help` |
| 3 | HEAD nicht auf dem Release-Branch | `git switch master && tag-version.sh patch` |
| 4 | Stufe ist weiter als der Release-Branch | `git log --oneline master..develop`, erst abnehmen |
| 5 | BashLib vor v0.3.0, deren `semVerBump` selbst pusht | `BASH_LIBS=/pfad/zu/BashLib/src tag-version.sh patch` |
| 6 | `semVerBump` gescheitert, etwa Arbeitsbaum nicht sauber; dessen Meldung und Status stehen darüber | Ursache beheben; stand schon der Version-Commit: `git reset --keep HEAD~1` |

Die Codes von `semVerBump` reicht `tag-version.sh` nie durch: Sie
überschneiden sich mit 3 bis 5, die hier eine eigene Bedeutung haben.

[↑ Übersicht](#übersicht)

## Einbindung in ein Makefile

Ein Rezept für alle `tag-*`-Targets, mit dem Changelog zwischen Bump und
Vorspulen:

```makefile
# Ganz oben, vor dem ersten $(shell …)
override MSG := $(value MSG)
export MSG

CHANGELOG_LANGUAGE ?= en
export CHANGELOG_LANGUAGE

tag-major tag-minor tag-patch:
	@tag-version "$(patsubst tag-%,%,$@)" --message "$${MSG:-}"
	@LANGUAGE="$${CHANGELOG_LANGUAGE}" changelog --commit
	@tag-version --fast-forward
```

Die beiden `MSG`-Zeilen gehören an den Anfang des Makefiles. Make exportiert
eine Variable von der Kommandozeile und wertet sie dabei aus, schon für das
erste `$(shell …)` beim Einlesen: Aus `MSG='… $HOME'` würde `… OME`, und ein
`$(shell …)` in der Nachricht liefe. `$(value MSG)` übernimmt den Text
unausgewertet; im Rezept steht `MSG` nur als `"$${MSG:-}"`.

`CHANGELOG_LANGUAGE` legt die Sprache von `CHANGELOG.md` fest, unabhängig von
`LANG`. Ohne pipx-Paket stehen dort `"$${PROJECT_TOOLS}/bash/tag-version.sh"`
und `"$${PROJECT_TOOLS}/bash/changelog.sh"`; so bindet es auch das Makefile
von ProjectTools ein.

[↑ Übersicht](#übersicht)
