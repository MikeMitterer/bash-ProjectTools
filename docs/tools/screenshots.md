# screenshots.sh — Anleitungsbilder nach Projekt-Config aufnehmen

[← README](../../README.md)

`screenshots.sh` nimmt die Bilder einer laufenden App für README und Doku auf.
Was aufgenommen wird, steht in `.screenshots.conf.json` im Projekt-Root: Adresse,
Zielordner, Fenstergröße, Sprache, Farbschema, Vorbelegung und die Aufnahmen mit
ihren Schritten. Das Werkzeug kennt keine App; jedes Projekt beschreibt seine Bilder
selbst. So nehmen Menschen, Claude und Codex dieselben Bilder gleich auf, etwa wenn
`docs-check` alternde Screenshots meldet.

Voraussetzung: Deno 2, clitheme ab 0.14.0 im `PATH` und Google Chrome (oder
`CHROME_PATH`). Als pipx-Paket installiert heißt der Befehl `screenshots` (siehe
[README](../../README.de.md#schnellstart)); ProjectTools bringt Deno mit. Beim
ersten Lauf lädt Deno `playwright-core` von npm in seinen Cache. Die App startet
das Werkzeug nicht: Sie muss unter der Basisadresse laufen, mit den Daten, die
auf den Bildern stehen sollen (etwa aus dem Teststack des Projekts).

## Übersicht

- [Aufruf](#aufruf)
- [Ablauf](#ablauf)
- [Format `.screenshots.conf.json`](#format-screenshotsconfjson)
- [Anmeldung](#anmeldung)
- [Beispiel: App ohne Anmeldung](#beispiel-app-ohne-anmeldung)
- [Beispiel: App mit Anmeldung](#beispiel-app-mit-anmeldung)
- [Wenn etwas schiefgeht](#wenn-etwas-schiefgeht)
- [Rechte](#rechte)
- [Sichtbare Läufe aus Claude Code und Codex](#sichtbare-läufe-aus-claude-code-und-codex)

## Aufruf

Im Projekt-Root:

```bash
screenshots.sh --example > .screenshots.conf.json   # Vorlage anlegen
screenshots.sh --doctor                             # Chrome, Monitor und App prüfen
screenshots.sh --run                                # alle Bilder aufnehmen
```

| Option | Bedeutung |
|---|---|
| `-r` \| `--run` | Alle Aufnahmen der Config machen; in den Zielordner kommen sie nur, wenn alle gelingen |
| `-d` \| `--doctor` | Ohne Aufnahme prüfen: Config, Chrome startet, Hauptmonitor, Fensterlage, Basis- und Health-Adresse |
| `-c` \| `--config DATEI` | Andere Config statt `.screenshots.conf.json`; ihr Ordner gilt als Projekt-Root |
| `--credentials DATEI` | Zugangsdatei statt `login.credentials`, relativ zum aktuellen Ordner; etwa die Datei, die ein Teststack frisch anlegt |
| `-e` \| `--example` | Gültige Beispiel-Config auf stdout ausgeben |
| `-v` \| `--verbose` | Jeden Schritt und die Deno-Rechte zeigen |
| `-h` \| `--help` | Hilfe anzeigen; ebenso ohne Argument |

Exit-Codes: 0 alles aufgenommen bzw. alles in Ordnung, 1 Config ungültig oder ein
Schritt, eine Prüfung gescheitert.

[↑ Übersicht](#übersicht)

## Ablauf

1. **Config prüfen:** Unbekannte Schlüssel und Schritte, fehlende Pflichtfelder und
   ein fehlender Zielordner beenden den Lauf, bevor Chrome startet.
2. **Health-Adresse:** Ist `healthUrl` gesetzt, muss sie mit einem Status unter 400
   antworten.
3. **Chrome:** Ein installiertes Chrome startet sichtbar mit Wegwerf-Profil, Sprache
   und Farbschema aus der Config, reduzierter Bewegung und der Vorbelegung in
   `localStorage`. Sprache und Theme im eigenen Chrome-Profil bleiben unberührt.
4. **Fenster:** Es öffnet die Basisadresse, ermittelt den Hauptmonitor
   (`getScreenDetails`) und setzt das Fenster dorthin, links 100 px frei. Danach
   prüft es die Lage; steht das Fenster woanders, scheitert der Lauf.
5. **Aufnahmen:** Für jede Aufnahme laufen die Schritte der Reihe nach. Vor dem Bild
   ruht die Seite: Maus aus dem Bild, Schriften geladen, Animationen aus, dann
   `settle.delayMs`. Die Ruhe wartet nicht auf Netzstille und hängt darum auch bei
   offenen SSE-Verbindungen nicht.
6. **Zielordner:** Erst wenn alle Aufnahmen gelungen sind, kommen die Bilder in den
   Zielordner, jede Datei über einen Zwischennamen. Am Ende schließt das Werkzeug
   Chrome selbst.

[↑ Übersicht](#übersicht)

## Format `.screenshots.conf.json`

JSON statt eines Bash-Snippets wie bei den übrigen Werkzeugen, weil Aufnahmen
geordnete Schritte brauchen. Die Datei wird nur gelesen, nie ausgeführt.
Unbekannte Schlüssel sind ein Fehler.

| Schlüssel | Pflicht | Bedeutung | Standard |
|---|---|---|---|
| `baseUrl` | ja | Basisadresse der App, `http` oder `https`; Schritte mit `goto` gelten relativ dazu | — |
| `healthUrl` | nein | Adresse, die vor dem Start antworten muss; relativ zu `baseUrl` oder auf derselben Herkunft | — |
| `outputDir` | ja | Zielordner relativ zum Projekt-Root; er muss existieren und im Projekt liegen | — |
| `chrome` | nein | Pfad zu Chrome; `CHROME_PATH` aus der Umgebung geht vor | Suchliste |
| `viewport` | nein | `{ "width": …, "height": … }`, Größe der Bilder in Pixeln, mindestens 200 × 200 | 1440 × 1000 |
| `locale` | nein | Sprache des Browsers | `en-US` |
| `colorScheme` | nein | `light`, `dark` oder `no-preference` | `light` |
| `localStorage` | nein | Einträge, die vor jedem Skript der Seite gesetzt werden, nur auf der Herkunft von `baseUrl` | — |
| `settle` | nein | `{ "delayMs": …, "mouse": [x, y] }`: Wartezeit vor dem Bild und Mausposition | 500 ms, links unten |
| `timeoutMs` | nein | Höchstzeit je Schritt | 10000 |
| `allowedOrigins` | nein | Weitere Herkünfte, die die Seiten laden dürfen (etwa ein CDN) | nur `baseUrl` |
| `expectedErrors` | nein | Fehlerantworten, die bei der App normal sind, siehe [Erwartete Fehlerantworten](#erwartete-fehlerantworten) | keine |
| `login` | nein | Anmeldung für den Schritt `login`, siehe [Anmeldung](#anmeldung) | — |
| `shots` | ja | Liste der Aufnahmen, in dieser Reihenfolge | — |

Eine Aufnahme in `shots`:

| Schlüssel | Pflicht | Bedeutung |
|---|---|---|
| `name` | ja | Dateiname auf `.png`, ohne Ordner; jeder Name einmal |
| `steps` | ja | Schritte vor dem Bild, siehe unten; eine leere Liste nimmt die aktuelle Seite auf |
| `element` | nein | Selektor: nur dieses Element aufnehmen |
| `fullPage` | nein | `true`: die ganze Seite statt des Fensters; nicht zusammen mit `element` |

Ein Schritt hat genau eine Aktion. Selektoren sind Playwright-Selektoren, etwa
`main h1`, `#detail` oder `text=Details`.

| Schritt | Wirkung |
|---|---|
| `{ "goto": "/pfad" }` | Seite öffnen, relativ zu `baseUrl` |
| `{ "click": "selektor" }` | Auf das erste passende Element klicken |
| `{ "fill": "selektor", "value": "text" }` | Text in ein Eingabefeld schreiben |
| `{ "waitFor": "selektor" }` | Warten, bis das Element sichtbar ist |
| `{ "submit": "selektor" }` | Formular absenden wie `form.requestSubmit()`, mit Prüfung der Felder |
| `{ "login": "konto" }` | Mit diesem Konto der Zugangsdatei anmelden, siehe [Anmeldung](#anmeldung) |

### Erwartete Fehlerantworten

**Jede Antwort ab HTTP 400 beendet den Lauf, außer sie steht in
`expectedErrors`.** Manche Apps liefern solche Antworten im normalen Betrieb,
etwa 401 auf die Frage nach der Sitzung vor der Anmeldung oder 404 für Daten,
die ein frisches Konto noch nicht hat. Ein Eintrag nennt Status und Adresse:

```json
"expectedErrors": [
  { "status": 401, "url": "/api/auth/session" },
  { "status": 404, "url": "/api/data/settings/*" }
]
```

| Schlüssel | Pflicht | Bedeutung |
|---|---|---|
| `status` | ja | HTTP-Status von 400 bis 599 |
| `url` | ja | Adresse relativ zu `baseUrl` wie bei `goto`, samt Query; `*` steht für beliebige Zeichen außer `/`, `?` und `#` |

Passt eine Antwort mit Status und Adresse auf einen Eintrag, zählt sie nicht als
Fehler, und Chromes Konsolenfehler dazu („Failed to load resource: the server
responded with a status of …“) auch nicht. Jede andere Antwort ab 400 und jeder
andere Konsolenfehler beenden den Lauf weiter. Ein Eintrag mit unbekanntem
Schlüssel, einem Status unter 400 oder ohne `url` ist ein Fehler in der Config.

[↑ Übersicht](#übersicht)

## Anmeldung

**Der Schritt `{ "login": "konto" }` meldet sich mit einem Konto aus der
Zugangsdatei an**, an der Stelle, an der er in einer Aufnahme steht. So lässt
sich vorher noch der leere Anmeldedialog aufnehmen. Verlangt die App einen
neuen Passwortwechsel, setzt das Werkzeug ein zufälliges Passwort nach der
Passwortregel und schreibt es in die Zugangsdatei zurück. Nur für
Testinstanzen mit künstlichen Konten gedacht.

Die Zugangsdatei ist JSON mit einem Eintrag je Konto, wie sie etwa der
Teststack von StockPortfolio anlegt:

```json
{ "admin": { "username": "admin", "password": "…" } }
```

| Schlüssel in `login` | Pflicht | Bedeutung | Standard |
|---|---|---|---|
| `credentials` | ja, ohne `--credentials` | Zugangsdatei relativ zum Projekt-Root oder absolut; sie muss existieren | — |
| `steps` | ja | Schritte der Anmeldung; in `fill`-Werten stehen `{username}` und `{password}` | — |
| `done` | ja | Selektor, der nach der Anmeldung sichtbar ist | — |
| `passwordChange` | nein | `{ "detect": …, "steps": [ … ] }`: Selektor des erzwungenen Wechsels und Schritte dafür, in `fill`-Werten zusätzlich `{newPassword}` | — |
| `passwordRule` | nein | `{ "length": …, "require": [ … ], "symbols": "…" }`: Länge 12 bis 128, Klassen aus `lower`, `upper`, `digit`, `symbol` (je mindestens ein Zeichen), erlaubte Sonderzeichen | 20, alle vier, `-_.!#%+` |

Platzhalter gibt es nur in diesen Schritten; in einer Aufnahme sind sie ein
Fehler, weil sie sonst wörtlich ins Feld kämen.

**Ablauf beim Wechsel:** Erscheint nach den Schritten `detect` statt `done`,
entsteht das neue Passwort mit `crypto.getRandomValues`. Es steht zuerst in
`DATEI.partial`, neu angelegt mit Rechten 0600. Scheitert schon das, endet der
Lauf, bevor die App etwas ändert. Nach den Schritten des Wechsels ersetzt
`DATEI.partial` die Zugangsdatei per `rename`, danach hat sie die Rechte 0600.

Scheitert ein Schritt des Wechsels, etwa ein `waitFor` auf eine Bestätigung
nach dem Speichern, bleibt `DATEI.partial` stehen, und die Meldung nennt den
Pfad: Die App kann das neue Passwort schon übernommen haben. Die Zugangsdatei
bleibt alt. Liegt beim nächsten `login` noch ein `DATEI.partial`, stoppt das
Werkzeug vor dem ersten Schritt der Anmeldung. Hat die App das Passwort daraus
übernommen (anmelden lässt es sich dann nur damit), `DATEI.partial` nach
`DATEI` verschieben, sonst löschen.

Kein Passwort erscheint in einer Meldung: Schritte mit `fill` nennen nur ihren
Selektor, und bekannte Passwörter dieses Laufs ersetzt das Werkzeug in jeder
Ausgabe durch `***`.

[↑ Übersicht](#übersicht)

## Beispiel: App ohne Anmeldung

Im Stil von StockInfo: ein Dashboard, ein Ausschnitt der Detailansicht und die
API-Doku, englische Oberfläche, Bilder unter `unraid/screenshots/`.

```json
{
  "baseUrl": "http://localhost:8080",
  "healthUrl": "/api/health",
  "outputDir": "unraid/screenshots",
  "viewport": { "width": 1512, "height": 801 },
  "locale": "en-US",
  "colorScheme": "dark",
  "localStorage": { "stockinfo.locale": "en" },
  "settle": { "delayMs": 600, "mouse": [2, 2] },
  "shots": [
    { "name": "dashboard.png", "steps": [{ "goto": "/" }, { "waitFor": "main table" }] },
    {
      "name": "detail-area.png",
      "steps": [{ "click": "main table tbody tr" }, { "waitFor": "aside.detail" }],
      "element": "aside.detail"
    },
    { "name": "swagger.png", "steps": [{ "goto": "/api/docs" }, { "waitFor": ".swagger-ui" }] }
  ]
}
```

Die Selektoren gelten für dieses Beispiel; jede App setzt ihre eigenen ein.

[↑ Übersicht](#übersicht)

## Beispiel: App mit Anmeldung

Im Stil von StockPortfolio: zuerst der leere Anmeldedialog, dann Anmeldung
samt erzwungenem Passwortwechsel und das Dashboard. Die Zugangsdatei legt der
Teststack an; ihr Ort kommt beim Aufruf dazu:
`screenshots.sh --run --credentials /pfad/zum/stack/demo-accounts.json`.

```json
{
  "baseUrl": "http://localhost:5173",
  "outputDir": "docs/images",
  "viewport": { "width": 1440, "height": 1000 },
  "locale": "en-US",
  "colorScheme": "dark",
  "localStorage": { "stockportfolio.locale": "en", "stockportfolio.theme": "mangolila" },
  "settle": { "delayMs": 800 },
  "expectedErrors": [
    { "status": 401, "url": "/api/auth/session" },
    { "status": 404, "url": "/api/data/allowlist/*" },
    { "status": 404, "url": "/api/data/snapshots/*" },
    { "status": 404, "url": "/api/data/settings/current" }
  ],
  "login": {
    "steps": [
      { "fill": "input[type=text]", "value": "{username}" },
      { "fill": "input[type=password]", "value": "{password}" },
      { "click": "form [role=checkbox]" },
      { "submit": "form" }
    ],
    "done": ".dashboard__kpis, .dashboard__empty",
    "passwordChange": {
      "detect": "text=Save password",
      "steps": [
        { "fill": "input[type=password]", "value": "{newPassword}" },
        { "click": "text=Save password" }
      ]
    }
  },
  "shots": [
    {
      "name": "login.png",
      "steps": [{ "goto": "/" }, { "waitFor": "form [role=checkbox]" }]
    },
    {
      "name": "dashboard.png",
      "steps": [{ "login": "admin" }, { "waitFor": "td .badge__pill" }]
    }
  ]
}
```

Ohne `credentials` in `login` muss `--credentials` beim Aufruf stehen. Vor der
Anmeldung antwortet die App auf die Sitzungsabfrage mit 401, ein frisches Konto
bekommt für noch fehlende Daten 404; `expectedErrors` lässt genau diese
Antworten zu.

[↑ Übersicht](#übersicht)

## Wenn etwas schiefgeht

Das Werkzeug scheitert geschlossen. Jeder der folgenden Fälle endet mit Exit-Code
1, nennt Aufnahme und Schritt und lässt den Zielordner unverändert:

- die Config ist ungültig (unbekannter Schritt, fehlendes Pflichtfeld, fehlender
  Zielordner),
- ein Element erscheint nicht innerhalb von `timeoutMs`,
- die Seite meldet einen Konsolen- oder Seitenfehler (ausgenommen Chromes
  Meldung zu einer erwarteten Fehlerantwort),
- eine Antwort hat einen HTTP-Status ab 400 und steht nicht in
  [`expectedErrors`](#erwartete-fehlerantworten),
- die Seite fragt eine andere Herkunft an als `baseUrl` und `allowedOrigins`;
  diese Anfrage bricht das Werkzeug ab.

Sobald die Basisadresse geladen ist, legt es bei einem Fehler ein Bild der Seite
im Arbeitsordner ab und nennt dessen Pfad. Der Arbeitsordner bleibt nach einem Fehler stehen, nach einem
Erfolg entfernt ihn das Werkzeug.

```text
  ✗ Aufnahme 2 (detail.png), Schritt 2 (waitFor aside.detail): locator.waitFor: Timeout 10000ms exceeded.
       Fehlerbild: /var/folders/…/screenshots.AbC123/failed-Aufnahme_2_detail.png_.png
       Zielordner unverändert: /pfad/zum/projekt/unraid/screenshots
```

[↑ Übersicht](#übersicht)

## Rechte

`screenshots.sh` prüft die Config zuerst nur lesend und setzt daraus die Rechte
des Deno-Laufs; mit `--verbose` zeigt es sie an:

| Recht | Wert | Warum |
|---|---|---|
| `--allow-write` | Arbeitsordner und Zielordner; mit `login` dazu Zugangsdatei und `DATEI.partial` | Profil, Zwischen- und Fehlerbilder; die fertigen Bilder; ein neues Passwort |
| `--allow-net` | Host und Port von `baseUrl` | Health- und Doctor-Abfrage; Chrome hängt über eine Pipe am Prozess |
| `--allow-run` | Chrome und `clitheme` | Browser und Theme der Ausgabe |
| `--allow-env` | ohne Liste | `playwright-core` liest beim Import die ganze Umgebung |
| `--allow-sys` | `homedir`, `osRelease`, `cpus` | `playwright-core` beim Start |
| `--allow-read` | ohne Liste | Config, npm-Cache und Chrome |

Weil `--allow-env` keine Liste zulässt, startet `screenshots.sh` Deno nur mit
`HOME`, `PATH`, `TERM`, `NO_COLOR`, `CLI_THEME`, `XDG_CONFIG_HOME`, `DENO_DIR`,
`CHROME_PATH` und `LANG` (soweit gesetzt) und setzt `TMPDIR` auf den Arbeitsordner.
Zugangsdaten aus der eigenen Umgebung sieht der Lauf so nicht.

[↑ Übersicht](#übersicht)

## Sichtbare Läufe aus Claude Code und Codex

Chrome läuft immer sichtbar, und die Seiten kommen von `localhost`. Ein Agent
braucht dafür einen Prozess, der Fenster öffnen und `localhost` erreichen darf.

- **Claude Code:** Aus dem Bash-Werkzeug startete Chrome sichtbar auf dem
  Hauptmonitor und erreichte die Testseite auf `127.0.0.1`, ohne weitere Freigabe
  (gemessen am 2026-11-29 mit den Tests in `tests/deno/screenshots.test.ts`).
- **Codex:** nicht gemessen. Scheitert der Start in seiner Sandbox, meldet
  `screenshots.sh --doctor` den Grund (Chrome startet nicht oder die Basisadresse
  antwortet nicht); den Lauf dann außerhalb der Sandbox freigeben.

[↑ Übersicht](#übersicht)
