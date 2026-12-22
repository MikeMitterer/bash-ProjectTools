# Python-Paket für Projektumgebungen

[← README](../README.md)

Die wiederverwendbaren Python-Module liegen unter
`src/python/projecttools/`. `projecttools.ui.colors` enthält Farben und
Argparse-Formatierung, `projecttools.git_access` den Git-Zugriff des
Changelog-Werkzeugs. Die ausführbaren Werkzeuge bleiben unter `src/python/`
und laufen direkt über Python oder [py-run.sh](tools/py-run.md).

Für Python-Skripte in anderen Projekten das Paket in deren eigener venv
installieren:

```bash
.venv/bin/python -m pip install -e /pfad/zu/ProjectTools
```

Das zieht BashLib, Deno und `mmit-clitheme` als Abhängigkeiten mit; wer nur die Python-Module
braucht, ergänzt `--no-deps`. Beides verlangt Python 3.14 oder neuer. Die
Befehle `ai-models`, `docs-check`, `repo-status`, `changelog`, `dev-ports`,
`dockerhub-readme`, `npm-publish`, `pkg-link`, `publish`, `repo-info`, `screenshots` und `tag-version` installiert
man dagegen mit pipx (siehe
[README](../README.de.md#schnellstart)).

Danach ist `from projecttools.ui.colors import HelpFormatter, Theme` ohne
maschinenabhängigen Pfad oder `sys.path`-Änderung möglich. Die Installation
gehört zur Umgebung des konsumierenden Projekts; der ProjectTools-Runner
ändert diese Umgebung nicht.

Die pipx-Befehle sind Bash-Starter (`bin/projecttools`, die übrigen
sind Links darauf; im Paket `script-files`), keine Python-Starter. Fällt der
Interpreter der pipx-venv weg, etwa weil Homebrew eine Python-Version
entfernt, laufen die Befehle weiter: Die Bash-Werkzeuge brauchen kein Python,
`projecttools`, `ai-models`, `changelog`, `publish` und `dockerhub-readme` nehmen dann
`python3` aus dem `PATH`. Neu installieren ist erst nötig, wenn auch das
fehlt. Aus einem Checkout gestartet (`bin/<befehl>`), nimmt der Starter alles
aus dessen `src/` und BashLib und Deno aus dessen `.venv`. Eine editierbare
Installation von vor dieser Umstellung behält ihre Python-Starter, bis
`make install` erneut läuft; bis dahin funktionieren sie weiter.
