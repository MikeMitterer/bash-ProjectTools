# publish — Paket vom Release-Tag veröffentlichen

[← README](../../README.md)

`publish` lädt ein gebautes Paket nach PyPI, TestPyPI oder npm hoch. Nach PyPI
und npm nur von einem Stand, der das Release genau trifft: PyPI und npm nehmen
jede Version nur einmal an, ein falsch veröffentlichtes Paket lässt sich nicht
ersetzen.

Voraussetzung: Git. Nur für PyPI und TestPyPI braucht das Projekt `twine` in
seiner `.venv` (Entwicklungsabhängigkeit, `make setup`), für npm gelten die
Voraussetzungen von [`npm-publish`](npm-publish.md). `publish` gibt es nur als
Befehl des pipx-Pakets (siehe [README](../../README.de.md#schnellstart)), nicht
über `PROJECT_TOOLS`. Hintergrund und Entscheidungen:
[Konzept publish](../konzepte/publish.md).

## Übersicht

- [Aufruf](#aufruf)
- [Die Release-Regel](#die-release-regel)
- [Zugangsdaten](#zugangsdaten)
- [Einbindung in ein Makefile](#einbindung-in-ein-makefile)

## Aufruf

Im Projekt, nach dem Bauen:

```bash
publish pypi -n dist/*     # nur prüfen, nichts hochladen
publish testpypi dist/*    # Probelauf, auch ohne Release-Tag
publish pypi dist/*        # nach PyPI, nur vom Release-Tag
publish npm                # npm-Paket im aktuellen Ordner, nur vom Release-Tag
```

| Kanal | Ablauf |
|---|---|
| `pypi` | Release-Regel, `twine check --strict`, `twine upload --non-interactive --repository pypi` |
| `testpypi` | wie `pypi`, ohne Release-Regel |
| `npm` | Release-Regel, dann `npm-publish --publish` |

| Option | Bedeutung |
|---|---|
| `-n` \| `--dry-run` | Nur prüfen: Release-Regel und `twine check`, bei npm `npm-publish --status`; nichts wird hochgeladen |
| `-h` \| `--help` | Hilfe anzeigen; ebenso ohne Argument |

Ein anderer Kanal endet mit Exit-Code 2 und nennt die erlaubten. Ein Verstoß
gegen die Release-Regel, ein fehlendes `twine` oder ein gescheiterter Upload
enden mit Exit-Code 1 und nennen den nächsten Schritt. Bei npm ist der
Exit-Code der von `npm-publish`.

[↑ Übersicht](#übersicht)

## Die Release-Regel

**Ein Stand darf die Version V veröffentlichen, wenn alle drei Punkte gelten.**
Der erste, der nicht gilt, beendet den Lauf.

| # | Bedingung | Meldung nennt |
|---|---|---|
| 1 | Der Stand ist sauber: keine geänderten, vorgemerkten oder unversionierten Dateien (ignorierte wie `dist/` zählen nicht) | die Dateien |
| 2 | Auf HEAD liegt ein Release-Tag `vV+…`, oder er liegt eins tiefer und HEAD ist der Changelog-Commit von `make tag-*` | `make tag-patch`, `make tag-minor` oder `make tag-major`; liegt der Tag auf einem älteren Commit, `git switch --detach <tag>` |
| 3 | Derselbe Tag liegt unverändert in `origin` | `git push --follow-tags` |

**Der Changelog-Commit nach dem Tag zählt zum Release.** `make tag-*` setzt den
Tag auf den Commit mit der neuen Version und committet `CHANGELOG.md` danach.
Deshalb darf der Tag auf dem Vorgänger von HEAD liegen, wenn HEAD kein Merge
ist, sein Betreff mit `docs(changelog):` beginnt und er nur `CHANGELOG.md`
ändert. Ändert er mehr oder ist er ein anderer Commit, nennt die Meldung den
Grund. Wer direkt vom Tag installiert, bekommt ein `CHANGELOG.md` ohne den
Abschnitt dieses Releases; auf dem Release-Branch steht er.

**V kommt vom Paket, nicht aus der Arbeitskopie:** bei PyPI aus den Namen der
übergebenen Pakete, Wheels (`name-version-….whl`) wie sdists
(`name-version.tar.gz` oder `.zip`); tragen sie verschiedene Versionen, endet
der Lauf. Andere Dateien wie Signaturen zählen nicht. Bei npm kommt V aus
`version` in `package.json`. Ein Commit nach dem Tag verlangt ein neues
Release.

[↑ Übersicht](#übersicht)

## Zugangsdaten

**`publish` liest keine Zugangsdaten und fragt nach keinem Passwort.** Das
Werkzeug des Kanals liest sie selbst:

- **PyPI, TestPyPI:** twine aus `~/.pypirc`, Abschnitt `[pypi]` bzw.
  `[testpypi]` mit `username = __token__` und dem Token. Fehlt er, bricht twine
  ab, statt nachzufragen; `publish` nennt den Abschnitt.
- **npm:** `npm-publish` nutzt die Anmeldung von npm und startet bei Bedarf
  `npm login`; `npm-publish --status` zeigt vorab, ob sie besteht.

Die Werkzeuge laufen als Argumentliste ohne Shell; Dateinamen stehen hinter
`--`.

[↑ Übersicht](#übersicht)

## Einbindung in ein Makefile

`publish` hängt an `build` und an keinem anderen Target; veröffentlicht wird
nur auf ausdrückliche Ansage.

```makefile
.PHONY: publish-test publish
publish-test: build ## Paket auf TestPyPI veröffentlichen, Probelauf vor publish
	@publish testpypi dist/*
publish: build ## Paket auf PyPI veröffentlichen, nur vom Release-Tag
	@publish pypi dist/*
```

[↑ Übersicht](#übersicht)
