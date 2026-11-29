# CLI-Themes und Abstände

[← README](../README.md)

Alle Werkzeuge nehmen Farben und Abstände von clitheme; CLI_THEME wählt das
Theme. clitheme ab 0.14.0 ist Voraussetzung.

- **Makefile und Bash-Skripte:** Das Makefile kennt kein eigenes Theme.
  `make help`, `make info`, `make hints` und die Statuszeilen geben über die
  Bash-Libs von CLITheme aus (`make.lib.sh`, `cli.lib.sh`, Ordner über
  `clilib-path`); die Bash-Skripte ebenso, `docs-check`, `dev-ports`,
  `npm-publish` und `repo-info` direkt, die übrigen über BashLib, das dieselbe `cli.lib.sh` einbindet.
- **docs-check und screenshots (Deno)** geben über das Deno-Paket `@mmit/clitheme` aus, das mit
  clitheme kommt (ab 0.14.0) und `clitheme export --json` liest; den Ort nennt
  `clitheme export --deno`, `src/deno/clitheme-map.ts` macht daraus die
  Import-Map. Überschriften, Zeilen und Statuszeilen sehen aus wie die von
  `cli.lib.sh` im selben Theme; ein Test vergleicht beide Byte für Byte.
- **changelog** gibt Hilfe und Meldungen über die Python-Bibliothek `cli_theme`
  von clitheme aus (`mmit-clitheme`, Abhängigkeit des Pakets).
- **Übrige Python-Werkzeuge** (Hilfe von `projecttools`, `py-run` und
  `dockerhub-readme`) lesen es in `src/python/projecttools/ui/colors.py` mit
  `clitheme export --json`. Eine Zeile sieht aus wie `usageLine` aus `cli.lib.sh`,
  eine Überschrift wie `printThemeHeading`; ein Test vergleicht beide Byte für
  Byte, mit und ohne Farben.

```bash
CLI_THEME=ocean ./src/bash/py-run.sh --help
CLI_THEME=ocean bin/changelog --help
```

Einrückungen (`THEME_INDENT_GROUP`, `THEME_INDENT_TARGET`), Spaltenbreite
(`THEME_WIDTH_TARGET`), Abstand zur Beschreibung (`THEME_COLUMN_GAP`),
Gesamtbreite der Python-Hilfe (`THEME_WIDTH_HELP`), Leerzeilen zwischen Gruppen
(`THEME_GROUP_SPACING`) und die Farben `THEME_COLOR_*` legt das Theme in
clitheme fest; `clitheme export --json` zeigt die Werte. Lange Beschriftungen
stehen auf einer eigenen Zeile; lange Beschreibungen bricht die Python-Hilfe an
der Gesamtbreite um.

In Pipes, bei `NO_COLOR` und `TERM=dumb` gibt es keine ANSI-Farben; die
Abstände bleiben.

Python verwendet `from projecttools.ui.colors import HelpFormatter, Theme`; der
Formatter liest die Optionen aus argparse. `Theme().line(label, description)`
formatiert eine einzelne Zeile, `Theme().heading(text)` eine Überschrift;
`role="VALUE"` färbt die rechte Spalte wie `printThemeValue` (Hinweise).
`HelpFormatter.add_rows(title, rows)` setzt fertige Zeilen als eigenen Abschnitt
in die Hilfe, mit Überschrift und Abständen wie die Optionen; so entstehen die
Hinweise von `projecttools` und `publish`.
