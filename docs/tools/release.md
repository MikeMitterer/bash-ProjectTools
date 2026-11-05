# release.sh — Release auf master

[← README](../../README.md)

`release.sh` erstellt ein Release dort, wo es hingehört: auf dem
Release-Branch. Es hebt die Version, setzt den Tag, committet `CHANGELOG.md`
und spult die Stufe davor auf den Release-Branch vor. Alles bleibt lokal;
veröffentlicht wird danach von Hand.

Voraussetzungen: BashLib ab v0.3.0 (deren `semVerBump` taggt nur lokal) und
Git. Als pipx-Paket installiert heißt der Befehl `release` (siehe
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
release.sh minor --message "Neue Befehle"   # neue Funktion
release.sh patch                            # Korrektur
release.sh major --branch main --stage next # anderer Release-Branch und andere Stufe
```

| Angabe | Bedeutung |
|---|---|
| `major` \| `minor` \| `patch` | Teil der Version, der steigt (SemVer) |
| `-m` \| `--message MSG` | Nachricht des annotierten Tags; sie erscheint als Kurztext des Releases im Changelog |
| `-b` \| `--branch NAME` | Release-Branch, Standard `master` |
| `-s` \| `--stage NAME` | Stufe davor, die vorgespult wird; ohne Angabe `develop`, wenn es den Branch gibt |
| `CHANGELOG_LANGUAGE` | Umgebung: Sprache von `CHANGELOG.md`, Standard `en`, unabhängig von `LANG` |

Ohne Argument und mit `-h` | `--help` zeigt `release.sh` nur die Hilfe.

[↑ Übersicht](#übersicht)

## Warum nur auf master

Mit dem agent-lessons-Board laufen Tickets über `develop` (Review) nach
`master` (Abnahme, Fast-Forward); übernommen wird per Merge-Commit. Ein Tag
auf einem Ticket-Branch liegt neben der First-Parent-Historie, und
[changelog](changelog.md) lässt dieses Release aus. Der Changelog-Commit auf
`master` würde danach das nächste Fast-Forward von `develop` blockieren;
deshalb spult `release.sh` die Stufe vor.

[↑ Übersicht](#übersicht)

## Ablauf

1. **Prüfen, vor jeder Änderung:** HEAD steht auf dem Release-Branch, die
   Stufe ist nicht weiter, und die BashLib taggt nur lokal.
2. **Version und Tag:** `semVerBump` aus BashLib hebt die Version in der
   Versionsdatei (`pyproject.toml`, `package.json` oder `VERSION`), committet
   und setzt den Tag `v<Version>+YYMMDD.HHMM.hash`.
3. **Changelog:** `changelog --commit` schreibt `CHANGELOG.md` in
   `CHANGELOG_LANGUAGE` und committet die Datei.
4. **Stufe:** Ist sie in einem Worktree ausgecheckt, dort per
   `merge --ff-only`, sonst per `update-ref` mit dem bisherigen Stand.

Jeder Schritt meldet eine Zeile: Version alt → neu, Tag, Changelog, Stufe.
Zum Schluss steht der Befehl zum Veröffentlichen da:

```bash
git push --follow-tags origin master develop
```

Scheitert nur der Changelog-Schritt, bleibt das Release; dann
`changelog --commit` wiederholen, nicht erneut heben.

[↑ Übersicht](#übersicht)

## Abbrüche und Exit-Codes

Jeder Abbruch nennt die Lage auf stderr und darunter den nächsten Schritt als
eigene Zeile. Abbrüche vor dem Bump ändern weder Version noch Tag. Die BashLib
prüft `release.sh` vor allen anderen Angaben; nur die Hilfe geht auch mit einer
älteren BashLib.

| Exit | Lage | Nächster Schritt |
|---|---|---|
| 0 | Release erstellt | `git push --follow-tags …` |
| 1 | Fehler, etwa kein Git-Repository, unbekannte Stufe, Changelog gescheitert | steht in der Meldung |
| 2 | Aufruf falsch | `release.sh --help` |
| 3 | HEAD nicht auf dem Release-Branch | `git switch master && release.sh patch` |
| 4 | Stufe ist weiter als der Release-Branch | `git log --oneline master..develop`, erst abnehmen |
| 5 | BashLib vor v0.3.0, deren `semVerBump` selbst pusht | `BASH_LIBS=/pfad/zu/BashLib/src release.sh patch` |
| 6 | `semVerBump` gescheitert, etwa Arbeitsbaum nicht sauber; dessen Meldung und Status stehen darüber | Ursache beheben; stand schon der Version-Commit: `git reset --keep HEAD~1` |

Die Codes von `semVerBump` reicht `release.sh` nie durch: Sie überschneiden sich
mit 3 bis 5, die hier eine eigene Bedeutung haben.

[↑ Übersicht](#übersicht)

## Einbindung in ein Makefile

Die `tag-*`-Targets brauchen je eine Zeile:

```makefile
tag-minor: ## Release, neue Funktion  [MSG="..."]
	@release minor --message "$${MSG:-}"
```

Ohne pipx-Paket steht dort `"$(PROJECT_TOOLS)/bash/release.sh" minor --message "$${MSG:-}"`.
So bindet es auch das Makefile von ProjectTools ein.

[↑ Übersicht](#übersicht)
