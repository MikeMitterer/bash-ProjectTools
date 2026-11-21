# dev-ports.sh — Ports des Dev-Stacks freigeben und benennen

[← README](../../README.md)

Stürzt overmind oder eine App ab, belegen übrig gebliebene Prozesse die Ports
weiter, etwa ein uvicorn-Reloader oder ein Vite-Prozess. `make dev-down`
erreicht sie dann nicht mehr, und der nächste `make dev-up` scheitert mit
„address in use“. `dev-ports.sh` zeigt, wer die Ports belegt, und beendet
diese Prozesse samt Kindprozessen. Einem Makefile nennt es die Ports mit
Namen, damit kein Projekt Procfile oder Config selbst lesen muss.

Voraussetzung: `lsof` und BashLib; Farben und Abstände kommen über BashLib
aus dem Theme von clitheme. Als pipx-Paket installiert heißt der Befehl
`dev-ports` (siehe [README](../../README.de.md#schnellstart)); Hilfe und Tipps
nennen dann diesen Namen.

## Übersicht

- [Aufruf](#aufruf)
- [So geht `--kill` vor](#so-geht---kill-vor)
- [Einbindung in `dev-up` und `dev-down`](#einbindung-in-dev-up-und-dev-down)
- [Ports im Makefile (`--port-of`)](#ports-im-makefile---port-of)
- [Woher die Ports kommen](#woher-die-ports-kommen)
- [Format `.dev-ports.conf.sh`](#format-dev-portsconfsh)

## Aufruf

Im Projekt-Root:

```bash
dev-ports.sh --example > .dev-ports.conf.sh   # Config für weitere Ports anlegen
dev-ports.sh --status                          # ob und von wem die Ports belegt sind
dev-ports.sh --check                           # vor dem Start: Exit 1, wenn ein Port belegt ist
dev-ports.sh --list                            # Ports mit Namen: "NAME PORT" je Zeile
dev-ports.sh --port-of backend                 # nur der Port von backend, für ein Makefile
dev-ports.sh --kill --dry-run                  # zeigen, was beendet würde
dev-ports.sh --kill                            # beenden und prüfen, dass die Ports frei sind
dev-ports.sh --kill --port 8000                # nur dieser Port, ohne Procfile und Config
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
   bleibt die Datei vorsichtshalber liegen.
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

Ohne overmind, etwa mit einem einzelnen Vite-Server, der seinen Port aus der
eigenen Konfiguration nimmt, stehen die Ports in `.dev-ports.conf.sh`:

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

## Woher die Ports kommen

dev-ports liest die Ports bei jedem Aufruf aus zwei Quellen und führt sie
zusammen; ein Port, der in beiden steht, zählt einmal.

1. **`Procfile.dev`:** jeder Port, der dort als `--port N` oder `--port=N`
   steht. Ändert man ihn dort, gilt beim nächsten Aufruf der neue Port. Der
   Name des Ports ist der Prozessname der Zeile (`backend: … --port 8000`).
2. **`.dev-ports.conf.sh`:** Ports, die nicht im Procfile stehen, etwa aus der
   Konfiguration von Vite. Projekte ohne overmind und ohne `Procfile.dev`
   nennen hier alle Ports. `<NAME>_PORT=N` gibt einem Port den Namen
   (`BACKEND_PORT=8000` → `backend`), `PORTS=(…)` nennt Ports ohne Namen.
   Es zählen nur Variablen, die die Config selbst setzt, nicht gleichnamige
   aus der Umgebung.

Nennen beide Quellen für denselben Namen verschiedene Ports, endet jeder
Aufruf mit Exit-Code 1 und zeigt, wie man beide Stellen findet.

Fehlt eine der beiden Dateien, reicht die andere. Nennt keine einen Port,
endet der Aufruf mit Exit-Code 1 und nennt den nächsten Schritt. `--port N`
ersetzt beide Quellen.

[↑ Übersicht](#übersicht)

## Format `.dev-ports.conf.sh`

```bash
#!/usr/bin/env bash
# shellcheck disable=SC2034  # von dev-ports.sh gesourct
DASHBOARD_PORT=5173
BACKEND_PORT=8000
PORTS=()
```

Das Procfile kann die Ports von hier übernehmen, etwa
`backend: bash -c '. ./.dev-ports.conf.sh && exec uvicorn app:app --port "$BACKEND_PORT"'`;
dann stehen sie nur in der Config.

`--example` legt die Datei mit leerem `PORTS=()` an und nennt die Ports aus
`Procfile.dev` nur als Kommentar. Ältere Configs, die diese Ports noch selbst
aufzählen, gelten weiter; die doppelten Einträge lassen sich löschen.

[↑ Übersicht](#übersicht)
