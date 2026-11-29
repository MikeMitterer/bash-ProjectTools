# changelog.py — Release-Historie aus Git

[← README](../../README.md)

`changelog.py` schreibt `CHANGELOG.md` aus den Release-Tags und Conventional
Commits des aufrufenden Repositorys. Es braucht Git und Python 3.14 oder neuer und
kommt als Befehl `changelog` mit dem pipx-Paket, samt seiner Abhängigkeit
`mmit-clitheme` für Hilfe und Ausgabe (siehe
[README](../../README.de.md#schnellstart)). Im Checkout von ProjectTools startet
`bin/changelog` es mit der `.venv` aus `make setup`.

## Übersicht

- [Aufruf](#aufruf)
- [Was in den Changelog kommt](#was-in-den-changelog-kommt)
- [Einbindung beim Release](#einbindung-beim-release)

## Aufruf

```bash
changelog --dry-run
changelog --generate
changelog --commit
```

- **`-n`/`--dry-run`** zeigt die Datei nur, **`-g`/`--generate`** schreibt sie.
- **`-c`/`--commit`** schreibt die Datei und committet ausschließlich sie, nur
  lokal; gepusht wird nie.  
  Ein Upstream ist nicht nötig. Ein wiederholter Aufruf erzeugt bei gleichem
  Inhalt keinen neuen Commit. Fremde Änderungen an versionierten Dateien oder
  ein gefüllter Git-Index verhindern den Commit; die Ausgabedatei selbst darf
  lokal geändert sein. Der alte Name `-p`/`--publish` wirkt wie `--commit` und
  pusht ebenfalls nicht mehr.
- **`-o`/`--output`** wählt eine andere Datei innerhalb des Arbeitsbaums.

Ohne Argumente oder mit `--help` erscheint nur die Hilfe. `LANGUAGE=en`
erzeugt ein englisches Dokument; Commit- und Tag-Texte bleiben unverändert.

[↑ Übersicht](#übersicht)

## Was in den Changelog kommt

Die vollständige Git-Historie muss lokal vorhanden sein; fehlende Tags bei
Bedarf mit `git fetch --tags` holen.

Verarbeitet werden SemVer-Tags, auch mit Build-Metadaten, auf der
First-Parent-Historie des aktuellen Branches. Tags auf Feature-Branches werden
keine Releases des Hauptbranches. Commits eingemergter Branches erscheinen im
nächsten Release genau einmal; noch nicht getaggte Änderungen fehlen bewusst.

Gruppiert wird nach inkompatiblen Änderungen, Funktionen, Fehlerkorrekturen,
Geschwindigkeit, weiteren Änderungen und Dokumentation, immer in dieser
Reihenfolge, gleich in welcher Reihenfolge die Commits kamen. Es entfallen:

- die internen Scopes `tickets`, `activity` und `lessons`,
- alle `docs(changelog)`-Commits, gleich welche Dateien sie ändern, darunter
  der eigene Commit „update release history“; andere Typen mit Scope
  `changelog` (etwa `feat`, `fix`, `perf`) erscheinen wie jeder andere Commit,
- normale `chore`-, `test`- und `ci`-Commits sowie Merge-Commits,
- reine Änderungen unter `_tickets/` oder in Agenten-Regeldateien,
- nicht konventionelle Commit-Titel.

Annotierte Tag-Nachrichten liefern die Kurztexte der Releases; leichtgewichtige
Tags erhalten keinen erfundenen Kurztext. Manuelle Änderungen an der
erzeugten Datei werden überschrieben.

[↑ Übersicht](#übersicht)

## Einbindung beim Release

Das konsumierende Makefile ruft nach einem erfolgreichen `semVerBump`
`changelog --commit` auf, mit [tag-version](tag-version.md#einbindung-in-ein-makefile)
zwischen `tag-version <teil>` und `tag-version --fast-forward`. Bump, Tag und
Changelog-Commit bleiben lokal; der Changelog-Commit liegt nach dem Release-Tag. Veröffentlicht wird danach von
Hand:

```bash
git push --follow-tags
```

Scheitert der Changelog-Schritt, bleibt das Release bestehen: nur `--commit`
wiederholen, nicht erneut bumpen. Hinterlässt ein abgebrochener Commit einen
vorgemerkten Changelog, zuerst die Ursache beheben und den Commit gezielt
abschließen.

[↑ Übersicht](#übersicht)
