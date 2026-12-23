# ProjectTools — Projektregeln

> Ergänzt den systemweiten `code-conventions`-Skill mit projektspezifischem Kontext.
> Konventionen und Library-Details → siehe `code-conventions`-Skill.

## Projektübersicht

ProjectTools ist Teil des **DevBash-Ökosystems** unter `/Volumes/DevLocal/DevBash/Production/`.

- Projektbezogene Dev-Scripts, die über mehrere Projekte geteilt werden
  (Abgrenzung: BashTools = projektunabhängige Tools mit `/usr/local/bin`-Deploy)
- **pipx-Paket** — `pipx install` mit Release-Tag liefert `ai-models`, `docs-check`, `repo-status`,
  `changelog`, `dev-ports`, `dockerhub-readme`, `npm-publish`, `pkg-link`, `publish`, `repo-info`, `screenshots`, `tag-version` und `projecttools`; Version, Befehle und Abhängigkeiten (BashLib, deno, mmit-clitheme für changelog)
  stehen nur in `pyproject.toml`; die Befehle sind Bash-Starter unter `bin/` (`script-files`,
  ohne Python-Starter), ihr Python-Teil in `src/python/projecttools/cli.py`.
  Tests: `.venv/bin/python -m pytest tests/python/test_package.py`
- **Ohne Installation** — Konsum direkt via `PROJECT_TOOLS`-Env-Variable
  (`~/.ci.machine.bashrc` → `.../ProjectTools/src`)

## Konventionen

- Config-Naming: `.$(basename "$0" .sh).conf` im CWD, Override `--config` —
  Details im `code-conventions`-Skill (Abschnitt „Config-Datei — Name folgt dem Script-Namen")
- BashLib-Einbindung in Skripten via `BASH_LIBS`, sonst `bashlib-path` (BashLib per pipx):
  `BASH_LIBS="${BASH_LIBS:-$(bashlib-path 2>/dev/null || true)}"`; kein Pfad relativ
  zum Skript und keine `.libs`-Links. Makefile und pre-commit-Hook suchen dagegen nur
  im Checkout: `BASH_LIBS`, dann `.tools/`, dann `.venv`, ein globales zählt nicht (q-12;
  [docs/development.md](docs/development.md#voraussetzungen))
- Kein Argument → `--help`; shellcheck-clean; kebab-case-Dateinamen

## Tools

- `src/bash/repo-status.sh` — Git-Status aller Workspace-Repos (Config: `.repo-status.conf.sh`,
  optional `ISSUES_REPO` für die GitHub-Issue-Sektion). Ob ein Repo ausgecheckt ist, fragt
  `isCheckout()` Git selbst — im Worktree ist `.git` eine Datei. Tests: `tests/bash/repo-status.test.sh --run`
- `src/bash/repo-info.sh` — https-Adresse des origin (`--url`) und letzten Release-Tag
  v[0-9]* (`--release-tag`) ausgeben, für `make hints`; Ausgaben nur aus erlaubten
  Zeichen. Tests: `tests/bash/repo-info.test.sh --run`
- `src/bash/pkg-link.sh` — npm-Paket zwischen lokalem Repo und Registry umschalten
  (Config: `.pkg-link.conf.sh` mit `PACKAGE_ROOT` und `PACKAGES`). Alle
  Datei-Operationen laufen über `removeSymlink()`/`movePathSafely()`: Ein `mv` auf
  ein Ziel, das noch ein Symlink ist, legt die Sicherung im fremden Repo ab —
  genau so ist es einmal passiert. Tests: `tests/bash/pkg-link.test.sh --run`
- `src/bash/tag-version.sh` — Version nur auf dem Release-Branch heben und lokal
  taggen; mit `--fast-forward` die Stufe vorspulen, nichts pushen. CHANGELOG.md schreibt
  es nicht, das macht `make tag-*` zwischen beiden Aufrufen. Release-Branch und Stufe:
  Optionen vor `.tag-version.conf.sh` vor Erkennung (main/master, develop). Prüft vor
  jeder Änderung Branch, Stufe und eine nur lokal taggende BashLib.
  Tests: `tests/bash/tag-version.test.sh --run`
- `src/bash/docs-check.sh` — Nutzerdokumente gegen das Projekt prüfen (Config:
  `.docs-check.conf.sh`, alle Schlüssel in [docs/tools/docs-check.md](docs/tools/docs-check.md#format-docs-checkconfsh)). Die Prüfung liegt in
  `src/deno/docs-check.ts` und liest nie Dateien mit Zugangsdaten; die Ausgabe läuft über das
  Deno-Paket `@mmit/clitheme` der installierten clitheme-Version (Import-Map aus
  `src/deno/clitheme-map.ts`). Tests:
  `deno test --allow-read --allow-write --allow-run=git,deno,clitheme --allow-env=TERM tests/deno/docs-check.test.ts`
  und `tests/bash/docs-check.test.sh --run`
- `src/bash/screenshots.sh` — Anleitungsbilder einer laufenden App nach `.screenshots.conf.json`
  aufnehmen (JSON, Format in [docs/tools/screenshots.md](docs/tools/screenshots.md#format-screenshotsconfjson)).
  Die Aufnahme liegt in `src/deno/screenshots.ts` (npm:playwright-core, sichtbares Chrome);
  der Einstieg setzt die Deno-Rechte aus `--plan` der Config, Ausgabe über `@mmit/clitheme`.
  Die Anmeldung (Schritt `login`) schreibt ein neues Passwort nur über `DATEI.partial` und
  `rename` mit 0600 zurück; Grenzen in [docs/security-profile.md](docs/security-profile.md).
  Tests mit echtem Chrome gegen 127.0.0.1:
  `deno test --allow-read --allow-write --allow-run=bash,deno --allow-net=127.0.0.1 tests/deno/screenshots.test.ts`
  und `tests/bash/screenshots.test.sh --run`
- `src/python/projecttools/publish.py` — Paket nach PyPI, TestPyPI oder npm hochladen; vor
  PyPI und npm die Release-Regel (sauber, Release-Tag der Version auf HEAD, Tag in origin),
  git-Abfragen in `git_access/release.py`. Liest keine Zugangsdaten: twine aus der `.venv`
  des Projekts bzw. `npm-publish` lesen sie selbst. Nur als pipx-Befehl, nicht über
  `PROJECT_TOOLS`. Tests: `.venv/bin/python -m pytest tests/python/test_publish.py`
- `src/python/projecttools/ai_models.py` — verfügbare KI-Modelle (Anthropic, OpenAI,
  OpenRouter) anzeigen und die Modell-Variablen der `.env` eines Projekts prüfen, mit
  `--update` Nachfolger eintragen. Die `.env` liest nur das Werkzeug (`env_file.py`:
  byte-genau, mehrzeilige Werte bleiben unberührt); ausgegeben werden nur
  Variablennamen und Modell-IDs, ein Agent ruft es statt die Datei zu lesen. Keine
  Weiterleitungen: Ein Schlüssel geht nur an die feste Adresse seines Anbieters.
  Ohne Schlüssel kommen Anthropic und OpenAI aus dem Katalog models.dev, der nichts
  aus der `.env` bekommt. `AI_MODELS_<ANBIETER>_URL` und `AI_MODELS_CATALOG_URL`
  lenken die Abfragen für Tests auf einen lokalen Server.
  Nur als pipx-Befehl. Tests: `.venv/bin/python -m pytest tests/python/test_ai_models.py`
