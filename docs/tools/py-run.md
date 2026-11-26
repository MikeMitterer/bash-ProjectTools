# py-run.sh — Python-Werkzeuge starten

[← README](../../README.md)

`py-run.sh` startet die Python-Werkzeuge unter `src/python/`. Braucht ein
Werkzeug Pakete, richtet der Runner dafür einmalig eine eigene venv ein; die
Umgebung des Projekts bleibt unberührt.

Im pipx-Paket gibt es keinen Befehl `py-run`: Jedes Python-Werkzeug hat dort
einen eigenen Befehl (`changelog`, `dockerhub-readme`), und `projecttools`
listet alle auf. `py-run.py` steckt trotzdem im Paket und richtet für
`dockerhub-readme` die Werkzeug-venv ein.

## Übersicht

- [Aufruf](#aufruf)
- [Benannte Symlinks](#benannte-symlinks)
- [Python-Version und Werkzeug-venv](#python-version-und-werkzeug-venv)
- [Neue Werkzeuge](#neue-werkzeuge)

## Aufruf

```bash
./src/bash/py-run.sh --list
./src/bash/py-run.sh --run changelog --dry-run
./src/bash/py-run.sh --run dockerhub-readme --preview
```

- **`-l`/`--list`** findet die direkt ausführbaren Skripte unter
  `src/python/`, ohne sie zu importieren.
- **`-r`/`--run SCRIPT`** nimmt den Namen mit oder ohne `.py`. Alle folgenden
  Argumente, auch `--help`, gehören dem Werkzeug; sein Exit-Code bleibt
  erhalten.

Unbekannte Skripte und Runner-Argumente enden mit Exit-Code 2. Ohne Argumente
erscheint die Hilfe. Hilfe und Liste installieren nichts.

[↑ Übersicht](#übersicht)

## Benannte Symlinks

Ein Symlink auf `../python/py-run.py` startet das Werkzeug seines Namens, mit
oder ohne `.sh`. So sind `src/bash/dockerhub-readme.sh` und
`src/bash/changelog.sh` angelegt:

```bash
./src/bash/changelog.sh --dry-run
```

Alle Argumente gehen unverändert an das Werkzeug. Den Link direkt ausführen,
nicht mit `bash`: Sein Ziel ist ein Python-Skript.

[↑ Übersicht](#übersicht)

## Python-Version und Werkzeug-venv

Runner und Werkzeuge verlangen Python 3.14 oder neuer. Die Grenze steht nur
in `requires-python` in `pyproject.toml`, im installierten Paket in dessen
Paketdaten. Werkzeuge mit reiner Standardbibliothek brauchen keine venv.

Startet ein älteres Python den Runner, etwa das System-`python3` von macOS
bei `python3 src/python/py-run.py -r changelog`, startet er sich unter einem
passenden Interpreter aus dem PATH neu. Geprüft werden nacheinander
`python3.X` ab der Mindestversion, die kleinste zuerst (etwa `python3.14`,
dann `python3.15`), und zuletzt `python3`. Dieselbe Wahl gilt für die
Werkzeug-venv. `PYTHON_BOOTSTRAP` legt den Interpreter fest; ist er zu alt
oder findet sich keiner, bricht der Runner mit der Mindestversion ab.

Die Pakete stehen in der benachbarten `<name>.requirements.txt`. Der Runner
verwaltet dafür ausschließlich
`${XDG_CACHE_HOME:-$HOME/.cache}/projecttools/<name>/.venv`:

- **Erster Aufruf:** venv anlegen und Pakete installieren; dafür kann Netz
  nötig sein. Fehlendes pip ergänzt der Runner über ensurepip.
- **Weitere Aufrufe:** die fertige Umgebung wiederverwenden.
- **Geänderte Requirements, fehlende gepinnte Pakete oder defekte
  Abhängigkeiten:** erneut installieren.
- **Unbrauchbarer Interpreter der venv** (etwa nach einem Python-Wechsel von
  Homebrew, wenn ihr Python-Link ins Leere zeigt): venv leeren, mit dem gewählten
  Interpreter neu anlegen und die Pakete neu installieren.

Symlinks am Werkzeugverzeichnis oder an dessen `.venv` sind gesperrt.

[↑ Übersicht](#übersicht)

## Neue Werkzeuge

Ein paketabhängiges Werkzeug hält Hilfe und Parser frei von optionalen
Imports. Eine Funktion `prepare_cli(arguments)` prüft bei Bedarf Argumente,
lokale Dateien und externe Programme, bevor der Runner die venv anlegt. Sie
führt keine Fachaktion aus; erwartete Fehler meldet das Werkzeug übersetzt und
endet mit einem Exit-Code ungleich 0.

Für weitere Werkzeuge wird kein Bootstrap kopiert.

[↑ Übersicht](#übersicht)
