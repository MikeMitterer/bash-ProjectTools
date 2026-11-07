# CLI-Themes und Abstände

[← README](../README.md)

Die Farben kommen heute aus drei Quellen:

- **Makefile und Bash-Skripte:** Das Makefile kennt kein eigenes Theme.
  `make help`, `make info`, `make hints` und die Statuszeilen geben über BashLib
  aus (`make.lib.sh`, `cli.lib.sh`). BashLib holt Farben und Abstände von
  clitheme (`CLI_THEME`). Ohne clitheme ist die Ausgabe farblos. BashLib ist
  Voraussetzung.
- **docs-check (Deno)** gibt über das Package `src/deno/clitheme/` aus, das
  `clitheme export --json` liest. Überschriften, Zeilen und Statuszeilen sehen
  aus wie die von `cli.lib.sh` im selben Theme; ein Test vergleicht beide Byte
  für Byte.
- **Python-Werkzeuge** (Hilfe von `projecttools`, `changelog`, `py-run` und
  `dockerhub-readme`) verwenden `src/python/projecttools/ui/colors.py` mit eigener Palette und den
  Themes `classic` (Standard), `ocean`, `earth`, `night`, `mono`, `sunset`,
  `forest`, `neon` und `shell`. Ein unbekannter Name verwendet `classic`.
  `MAKE_THEME` wählt das Theme beim Aufruf; die Einstellungen unten gelten für
  diese Hilfe.

```bash
MAKE_THEME=ocean ./src/bash/py-run.sh --help
MAKE_THEME=ocean python3 src/python/changelog.py --help
```

| Einstellung | Vorgabe | Bedeutung |
|---|---|---|
| `THEME_INDENT_GROUP` | zwei Leerzeichen | Gruppenüberschrift |
| `THEME_INDENT_TARGET` | sieben Leerzeichen | Target oder Option |
| `THEME_WIDTH_TARGET` | `22` | Breite der ersten Spalte |
| `THEME_COLUMN_GAP` | `1` | Mindestabstand zur Beschreibung |
| `THEME_WIDTH_HELP` | `110` | Python-Hilfe: gesamte Textbreite |
| `THEME_GROUP_SPACING` | `1` | Leerzeilen zwischen Gruppen |

Mit diesen Vorgaben beginnt die Beschreibung in Spalte 31. Lange Beschriftungen
stehen auf einer eigenen Zeile; lange Beschreibungen bricht die Python-Hilfe an
der Gesamtbreite um. Einrückungen sind **Leerzeichenketten**, Breiten und
Abstände nichtnegative Zahlen. Einzelne Werte per Umgebung überschreiben.

Die Farben heißen `THEME_COLOR_GROUP`, `TARGET`, `DESC`, `SERVER`, `DANGER`,
`SUCCESS` und `WARNING` (jeweils mit dem Präfix `THEME_COLOR_`).

Die Python-Hilfe gibt in Pipes, bei `NO_COLOR` und `TERM=dumb` keine
ANSI-Farben aus.

Python verwendet `from projecttools.ui.colors import HelpFormatter, Theme`; der Formatter
liest die Optionen aus argparse. `Theme().line(label, description)` formatiert
eine einzelne Zeile. `styled(text, color, stream)` bleibt für vorhandene
Python-Farbaufrufe und `PROJECTTOOLS_COLOR_*` verfügbar.
