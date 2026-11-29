# dev-ports.sh — Ports des Dev-Stacks freigeben und benennen

[← README](../../README.md)

Stürzt overmind oder eine App ab, belegen übrig gebliebene Prozesse die Ports
weiter, etwa ein uvicorn-Reloader oder ein Vite-Prozess. `make dev-down`
erreicht sie dann nicht mehr, und der nächste `make dev-up` scheitert mit
„address in use“. `dev-ports.sh` zeigt, wer die Ports belegt, und beendet
diese Prozesse samt Kindprozessen. Die Ports liest es aus den Dateien, die
der Dev-Stack ohnehin hat (`Procfile.dev`, Vite-Konfiguration); eine eigene
Config braucht kein Projekt. Einem Makefile nennt es die Ports mit Namen,
damit kein Projekt diese Dateien selbst lesen muss. Mit `--all` zeigt es alle
offenen Ports der Maschine samt Anwendung, und einen davon gibt es gezielt
frei.

Voraussetzung: `lsof` und clitheme ab 0.14.0 im `PATH`; Farben und Abstände kommen
über dessen `cli.lib.sh` (`CLI_LIBS`, sonst `clilib-path`), BashLib braucht es nicht.
Fehlt clitheme, bricht es mit Exit-Code 1 ab und nennt den Installationsbefehl. Als pipx-Paket installiert heißt der Befehl
`dev-ports` (siehe [README](../../README.de.md#schnellstart)); Hilfe und Tipps
nennen dann diesen Namen.

## Übersicht

- [Aufruf](#aufruf)
- [So geht `--kill` vor](#so-geht---kill-vor)
- [Einbindung in `dev-up` und `dev-down`](#einbindung-in-dev-up-und-dev-down)
- [Ports im Makefile (`--port-of`)](#ports-im-makefile---port-of)
- [Alle offenen Ports (`--all`)](#alle-offenen-ports---all)
- [Woher die Ports kommen](#woher-die-ports-kommen)
- [Bestehende `.dev-ports.conf.sh`](#bestehende-dev-portsconfsh)

## Aufruf

Im Projekt-Root:

```bash
dev-ports.sh --status            # ob und von wem die Ports belegt sind
dev-ports.sh --check             # vor dem Start: Exit 1, wenn ein Port belegt ist
dev-ports.sh --list              # Ports mit Namen: "NAME PORT" je Zeile
dev-ports.sh --port-of backend   # nur der Port von backend, für ein Makefile
dev-ports.sh --kill --dry-run    # zeigen, was beendet würde
dev-ports.sh --kill              # beenden und prüfen, dass die Ports frei sind
dev-ports.sh --kill --port 8000  # nur dieser Port statt der Ports des Projekts
dev-ports.sh --all               # alle offenen Ports der Maschine samt Anwendung
```

`--kill` lässt sich beliebig oft aufrufen, auch gleichzeitig. Ist nichts mehr
zu tun, meldet es die Ports als frei und endet mit Exit-Code 0. Hat ein
gleichzeitiger Aufruf einen Prozess schon beendet, steht dort „inzwischen
beendet“; Prozesse anderer Benutzer bleiben weiterhin unberührt.

[↑ Übersicht](#übersicht)

## So geht `--kill` vor

1. **overmind- und tmux-Reste dieses Projekts beenden** und eine verwaiste
   `.overmind.sock` entfernen. Sonst meldet der nächste `make dev-up`
   „Overmind is already running“.  
   overmind anderer Projekte bleibt unberührt. Verwaist ist die Datei, wenn
   niemand eine Verbindung annimmt. Die Prüfung braucht `python3`; fehlt es,
   bleibt die Datei vorsichtshalber liegen. Mit `--port N` entfällt dieser
   Schritt: Dann gilt nur dieser Port, und der Dev-Stack des Projekts läuft
   weiter.
2. **Je Port die lauschenden Prozesse suchen** (`lsof`).
3. **Nur eigene Prozesse beenden, deren Arbeitsverzeichnis im Projekt liegt.**  
   Andere, etwa Docker oder eine App aus einem anderen Projekt, werden
   gemeldet und laufen weiter. Ein Git-Worktree oder eigenes Repo unterhalb
   des Projekts (`.git` als Datei oder Ordner) gilt als anderer Checkout:
   Seine Vorschau beendet nur ein Aufruf dort. Das gilt auch für overmind. `--any-dir` hebt die Projektgrenze auf;
   Prozesse anderer Benutzer bleiben immer unberührt.
4. **SIGTERM an Prozesse und Kindprozesse,** nach `--timeout` Sekunden
   (Vorgabe 5) SIGKILL.
5. **Danach muss jeder Port frei sein,** sonst endet das Skript mit
   Exit-Code 1.

[↑ Übersicht](#übersicht)

## Einbindung in `dev-up` und `dev-down`

`--check` vor dem Start verhindert, dass eine App bei belegtem Port still auf
einen anderen ausweicht und `dev-up` eine falsche Adresse nennt. Es beendet
nichts und schaut nur auf die Ports. Mit overmind:

```make
dev-up: ## Dev-Stack starten
	@dev-ports --check
	@overmind start -D -f Procfile.dev

dev-down: ## Dev-Stack stoppen und Ports freigeben
	-@overmind quit 2>/dev/null || true
	@dev-ports --kill
```

Ohne overmind, etwa mit einem einzelnen Vite-Server, nimmt dev-ports den Port
aus `server.port` der Vite-Konfiguration (Name `vite`): der Datei, die das
npm-Skript `dev` mit `--config` nennt (etwa `vite --config showcase/vite.config.ts`),
sonst `vite.config.ts` im Projekt-Root:

```make
dev-up: ## Dev-Server starten
	@dev-ports --check
	@npx vite

dev-down: ## Dev-Server stoppen und Ports freigeben
	@dev-ports --kill
```

Ohne pipx-Paket steht dort `"$(PROJECT_TOOLS)/bash/dev-ports.sh"` statt
`dev-ports`. Ohne `Procfile.dev` und ohne `.overmind.sock` erwähnt die Ausgabe
overmind nicht.

Ein `pkill -f overmind` gehört nicht dazu: Es beendet overmind in allen
Projekten.

[↑ Übersicht](#übersicht)

## Ports im Makefile (`--port-of`)

`--port-of NAME` gibt nur den Port eines Dienstes aus, ohne Farben und ohne
Text darum. So übernimmt ein Makefile die Ports für `info`, `hints` oder die
Adresse nach `dev-up`:

```make
# Ports von dev-ports; ohne ProjectTools bleiben sie leer.
BACKEND_PORT   := $(shell command -v dev-ports >/dev/null && dev-ports --port-of backend 2>/dev/null)
DASHBOARD_PORT := $(shell command -v dev-ports >/dev/null && dev-ports --port-of dashboard 2>/dev/null)

hints: ## Adressen des Dev-Stacks
	@echo "Dashboard  http://localhost:$(DASHBOARD_PORT)/"
	@echo "API        http://localhost:$(BACKEND_PORT)/"
```

Woher die Namen kommen, steht unter [Woher die Ports kommen](#woher-die-ports-kommen).
Groß- und Kleinschreibung sowie `_` und `-` sind beim Namen gleich
(`--port-of konto_api` findet `konto-api`). Gibt es den Namen nicht, bleibt
die Ausgabe leer, der Aufruf endet mit Exit-Code 1 und nennt auf stderr
`--list`.

`--list` zeigt alle Ports, nach Port sortiert, je Zeile Name und Port; ein
Port ohne Namen steht als `-`:

```text
dashboard 5173
backend 8000
- 9000
```

Beide brauchen weder `lsof` noch laufende Prozesse. Ausgegeben werden nur
Namen aus Buchstaben, Ziffern und `-` sowie gültige Portnummern.

[↑ Übersicht](#übersicht)

## Alle offenen Ports (`--all`)

`--all` zeigt jeden TCP-Port, auf dem auf dieser Maschine ein Programm
lauscht, als Tabelle nach Port sortiert: eine Zeile je Port und Programm mit
PID, Benutzer, Ordner (ORT) und Befehl. Dafür braucht es weder
`Procfile.dev` noch Config. Programme aus dem aktuellen Projekt stehen als
„im Projekt“ da, ein anderer Checkout darunter als „Checkout: …“, alle
anderen mit ihrem Ordner (`~` für das Home), farblich als fremd markiert.
Beendet wird nichts. Ohne root sieht `lsof` nur die Programme, die der
eigene Benutzer sehen darf.

```text
▶ Offene Ports dieser Maschine (aktuelles Projekt: /Users/mike/Projekt)
  PORT   PID  BENUTZER  ORT                 BEFEHL
  3000  4711  mike      ~/anderes-projekt   node server.js
  5173  4812  mike      im Projekt          node vite
```

Am Terminal passt jede Zeile ins Fenster: Ein langer Ordner behält sein Ende,
ein langer Befehl seinen Anfang, gekürzt mit `…`. In eine Pipe oder Datei
geht der Befehl bis 90 Zeichen.

Einen dieser Ports gibt `--kill --port N` frei, samt dem Programm dahinter
und seinen Kindprozessen, wie unter
[So geht `--kill` vor](#so-geht---kill-vor). Liegt das Programm außerhalb des
Projekts, beendet es dev-ports nur mit `--any-dir`; Programme anderer
Benutzer nie. Erst ansehen, dann beenden:

```bash
dev-ports.sh --kill --port 3000 --any-dir --dry-run   # zeigt, was beendet würde
dev-ports.sh --kill --port 3000 --any-dir             # beendet node server.js
```

[↑ Übersicht](#übersicht)

## Woher die Ports kommen

dev-ports liest die Ports bei jedem Aufruf aus den Dateien, die den Port
beim Start wirklich setzen. Ändert man ihn dort, gilt beim nächsten Aufruf
der neue Port. Je Prozesszeile in `Procfile.dev` gilt die erste dieser
Angaben:

1. **`--port N` oder `--port=N`** in der Zeile
   (`backend: uvicorn app:app --port 8000`). Steht dort eine Variable
   (`--port "$PORT"`), kennt dev-ports den Port nicht und liest auch die
   Vite-Konfiguration nicht, denn der Wert aus der Zeile gilt beim Start.
2. **`PORT=N`** in der Zeile, auch nach `env`
   (`api: env PORT=8080 node server.js`).
3. **`server.port` der Vite-Konfiguration**, wenn die Zeile Vite startet:
   Sie nennt `vite`, oder das npm-Script, das sie startet (`run NAME`),
   beginnt in der `package.json` des Ordners mit `vite`. Gelesen wird die Datei
   aus `--config DATEI` (in der Zeile oder im gestarteten npm-Script, relativ zum
   Ordner), sonst `vite.config.ts` (auch `.mts`, `.js`, `.mjs`) im
   Ordner aus `--prefix DIR` oder `cd DIR`, sonst im Projekt-Root. Es zählt
   nur `port:` direkt im äußersten Block `server`, nicht in Kommentaren,
   Proxy-Zielen, `hmr`, `preview` oder `test.server` (Vitest). Ausgeführt wird
   die Konfiguration nicht.

Der Name des Ports ist der Prozessname der Zeile. Ohne `Procfile.dev` gilt
`server.port` der Vite-Konfiguration, mit dem Namen `vite`: aus der Datei, die
das npm-Skript `dev` mit `--config` nennt, sonst aus der im Projekt-Root.

Nennt keine Datei einen Port, endet der Aufruf mit Exit-Code 1 und sagt, wo
der Port hingehört: in die Zeile des Prozesses im `Procfile.dev` oder als
`server.port` in die Vite-Konfiguration. `--port N` ersetzt alle Quellen.

[↑ Übersicht](#übersicht)

## Bestehende `.dev-ports.conf.sh`

Eine vorhandene Config gilt weiter und zusammen mit den Dateien oben; ein
Port, der in beiden steht, zählt einmal. Neu anlegen muss sie kein Projekt.

```bash
#!/usr/bin/env bash
# shellcheck disable=SC2034  # von dev-ports.sh gesourct
DASHBOARD_PORT=5173
BACKEND_PORT=8000
PORTS=()
```

`<NAME>_PORT=N` gibt einem Port den Namen (`BACKEND_PORT=8000` →
`backend`), `PORTS=(…)` nennt Ports ohne Namen. Es zählen nur Variablen, die
die Config selbst setzt, nicht gleichnamige aus der Umgebung. Nennen Config
und Procfile für denselben Namen verschiedene Ports, endet jeder Aufruf mit
Exit-Code 1 und zeigt, wie man beide Stellen findet.

Ein Procfile, das seine Ports aus der Config übernimmt
(`--port "$BACKEND_PORT"`), braucht sie weiter. Ohne Config schreibt man die
Zahl direkt in die Zeile (`--port 8000`); danach lässt sich die Config
löschen.

[↑ Übersicht](#übersicht)
