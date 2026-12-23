# Sicherheitsprofil

Was in diesem Projekt schutzwürdig ist und welche Grundsatzentscheidungen
gelten. Ein Konzeptticket, das den Aufbau der App berührt, prüft und ergänzt
es. Bei jedem Code-Ticket prüfen Implementer und Reviewer den Diff dagegen
(Guard `security`, Bericht ist Pflicht).
Leere Abschnitte heißen „noch nicht entschieden“; „keine“ ist eine Entscheidung.

Angelegt mit T-113 (Anmeldung von `screenshots`). Erhoben sind bisher
`screenshots` und, was die Projektregeln in `AGENTS.md` für `docs-check` und
`publish` festhalten; die übrigen Werkzeuge sind noch nicht durchgesehen.

## Sensible Daten

- **Zugangsdatei von `screenshots`:** Konten einer Testinstanz
  (`{ "konto": { "username", "password" } }`), die das Werkzeug beim Schritt
  `login` liest und bei einem erzwungenen Passwortwechsel neu schreibt.
- **Zugangsdaten für Registries (PyPI, npm):** Sie liest ProjectTools nicht
  selbst; twine bzw. npm lesen sie (`publish`, `npm-publish`).
- **Dateien mit Zugangsdaten in geprüften Projekten:** `docs-check` liest sie
  nie.
- **`.env` eines Projekts bei `ai-models`:** Das Werkzeug liest sie selbst
  (Schlüssel der KI-Anbieter, Modell-Variablen). Ausgabe und Meldungen nennen nur
  Variablennamen, Pfade und Modell-IDs. Variablen mit `KEY`, `TOKEN`, `SECRET`
  oder `PASSWORD` im Namen gelten nie als Modell-Einstellung. Ein Wert erscheint
  nur, wenn er in einer Modell-Einstellung steht, nicht mit `sk-` beginnt, keinem
  Schlüssel und keinem anderen Wert der geprüften Dateien gleicht und entweder in
  der Liste seines erkannten Anbieters steht oder die Form von dessen IDs hat. Zusätzlich ersetzt jede
  Ausgabezeile die Werte der Schlüssel und der Variablen mit `KEY`, `TOKEN`,
  `SECRET` oder `PASSWORD` durch `***`, auch in Antworten der Anbieter. Eine nicht
  lesbare Datei nennt nur den Fehlertyp, nie eine Zeile (Tests mit Kanarienwerten
  in `tests/python/test_ai_models.py`). Gelesen und geschrieben wird in
  `src/python/projecttools/env_file.py`.
- **Antworten der Anbieter und des Katalogs models.dev** gelten als fremde Daten:
  Einträge, deren ID nicht die Form einer Modell-ID hat, fallen weg, beim Katalog
  auch IDs ohne die Form des Anbieters (`claude-…`, `gpt-…` …), sodass `--update`
  nur solche IDs in eine Datei schreibt; Steuerzeichen in Anzeigenamen entfernt
  `ai-models` vor der Ausgabe.

## Speicherorte

- Die Zugangsdatei liegt, wo das Projekt oder sein Teststack sie ablegt;
  `screenshots` schreibt sie nur über `DATEI.partial` (neu angelegt, 0600) und
  `rename`, danach hat sie die Rechte 0600. Scheitert ein Schritt des Wechsels,
  bleibt `DATEI.partial` (0600) mit dem neuen Passwort neben der Zugangsdatei
  stehen, bis der Mensch es verschiebt oder löscht; die Meldung nennt nur den Pfad.
- Kein Passwort steht in Ausgabe, Fehlermeldung oder Dateinamen: Schritte mit
  `fill` nennen nur ihren Selektor, bekannte Passwörter des Laufs werden in
  jeder Meldung durch `***` ersetzt (Tests mit Kanarienwert in
  `tests/deno/screenshots.test.ts`).
- Fehlerbilder und das Browserprofil von `screenshots` liegen im Arbeitsordner
  unter `TMPDIR`; nach einem Fehler bleibt er stehen und kann Seiteninhalte der
  Testinstanz zeigen.

## Geheimnisse

- ProjectTools führt keine eigenen Schlüssel oder Tokens.
- `ai-models` schickt `ANTHROPIC_API_KEY` nur an Anthropic und `OPENAI_API_KEY`
  nur an OpenAI, je im Kopf der Anfrage; OpenRouter und den Katalog models.dev
  fragt es ohne Schlüssel, ohne Abfrageteil und ohne Wert der `.env` ab (Test
  `test_list_without_keys_comes_from_the_catalogue_which_gets_nothing`).
  Einer Weiterleitung folgt es nicht, denn urllib gäbe den Kopf samt Schlüssel an
  das neue Ziel weiter (Test `test_key_never_follows_a_redirect`).
  Fehlermeldungen nennen nur den HTTP-Status, nie die Antwort, weil Anbieter
  darin Teile des Schlüssels wiederholen.
- `screenshots` startet Deno mit einer festen, kleinen Umgebung (`HOME`,
  `PATH`, `TERM`, `NO_COLOR`, `CLI_THEME`, `XDG_CONFIG_HOME`, `DENO_DIR`,
  `CHROME_PATH`, `LANG`, dazu `TMPDIR`): `playwright-core` liest die ganze
  Umgebung, Tokens der Shell sieht der Lauf so nicht.

## Anmeldung

Die Werkzeuge haben keine eigenen Benutzer oder Sitzungen. `screenshots`
meldet sich nur an Apps an, deren Config einen Abschnitt `login` hat, und nur
an Testinstanzen mit künstlichen Konten (Regel `testinstanzen`). Ein neues
Passwort entsteht mit `crypto.getRandomValues` nach `login.passwordRule`.

## Zugriffe von außen

- **Configs der Projekte:** Die `.<werkzeug>.conf.sh` sind Bash-Snippets, die
  das Werkzeug sourct; sie kommen aus dem eigenen Projekt-Repo.
  `.screenshots.conf.json` wird nur als JSON gelesen, nie ausgeführt;
  `outputDir` muss im Projekt-Root liegen.
- **Netz von `screenshots`:** Deno darf nur Host und Port der Basisadresse
  erreichen (Health- und Doctor-Abfrage). Die Seiten lädt Chrome; Anfragen an
  andere Herkünfte als `baseUrl` und `allowedOrigins` bricht das Routing ab,
  und der Lauf scheitert.
- **Netz von `ai-models`:** nur die festen Listenadressen der drei Anbieter und,
  wenn ein Schlüssel fehlt, `https://models.dev/api.json`.
  `AI_MODELS_ANTHROPIC_URL`, `AI_MODELS_OPENAI_URL`, `AI_MODELS_OPENROUTER_URL` und
  `AI_MODELS_CATALOG_URL` lenken sie für Tests um. Gelesen werden sie nur aus
  der Umgebung des Aufrufs, nie aus der `.env` des Projekts, denn sonst könnte
  ein Projekt den Schlüssel an eine fremde Adresse schicken lassen.

## Ausführung

- `screenshots` startet nur Chrome (der ermittelte Pfad) und `clitheme`
  (`--allow-run`), schreibt nur in Arbeitsordner, Zielordner und mit Anmeldung
  in Zugangsdatei und `DATEI.partial` (`--allow-write`, Test in
  `tests/deno/screenshots.test.ts`). Jeder Fehler in Config oder Lauf endet mit
  Exit-Code 1.
- Die Deno-Prüfung von `docs-check` (`docs-check.ts`) startet nur `git` und
  `clitheme`, ohne Netz; die Befehle aus `SKILLS` ruft `docs-check.sh` selbst auf.
- `ai-models` startet nur `clitheme` für die Ausgabe. Es schreibt nur mit
  `--update`, und nur in die geprüfte `.env` bzw. `.env.example`: über eine neue
  Datei im selben Ordner mit den Rechten der alten, dann `rename`. Ersetzt werden
  nur einzeilige Werte von Modell-Einstellungen; Zeilenenden und mehrzeilige
  Werte bleiben Byte für Byte. Eine Datei, die ein Link ist oder in einem offenen
  Anführungszeichen endet, ändert es nicht.
- Für die übrigen Werkzeuge noch nicht erhoben.
