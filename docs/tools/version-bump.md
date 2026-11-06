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
| `-b` \| `--branch NAME` | Release-Branch, Standard `master` |
| `-s` \| `--stage NAME` | Stufe davor; ohne Angabe `develop`, wenn es den Branch gibt |

Ohne Argument und mit `-h` | `--help` zeigt `version-bump.sh` nur die Hilfe.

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
| 1 | Fehler, etwa kein Git-Repository, unbekannte Stufe oder unbekannter Release-Branch | steht in der Meldung |
| 2 | Aufruf falsch, auch `--fast-forward` zusammen mit `major` \| `minor` \| `patch` oder `--message` | `version-bump.sh --help` |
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
