# ai-models — KI-Modelle anzeigen und die `.env` eines Projekts prüfen

[← README](../../README.md)

`ai-models` zeigt, welche Modell-IDs Anthropic, OpenAI und OpenRouter gerade
anbieten, neueste zuerst. Es prüft außerdem die Modell-Einstellungen in der `.env`
eines Projekts gegen diese Listen und meldet veraltete oder unbekannte IDs. Einen
API-Schlüssel braucht es dafür nicht: Ohne ihn kommen die Listen von Anthropic und
OpenAI aus dem öffentlichen Katalog [models.dev](https://models.dev).

Die `.env` liest nur das Werkzeug. Ausgegeben werden nur Variablennamen und
Modell-IDs, nie Schlüssel oder andere Werte. Darum kann auch ein KI-Agent den
Befehl aufrufen, ohne die Datei selbst zu öffnen.

`ai-models` gibt es nur als Befehl des pipx-Pakets (siehe
[README](../../README.de.md#schnellstart)), nicht über `PROJECT_TOOLS`.

## Übersicht

- [Aufruf](#aufruf)
- [Woher die Angaben kommen](#woher-die-angaben-kommen)
- [Prüfen und Nachfolger eintragen](#prüfen-und-nachfolger-eintragen)

## Aufruf

```bash
ai-models --list                            # Modelle aller genutzten Anbieter
ai-models --check                           # .env des aktuellen Ordners prüfen
ai-models --list --provider anth            # nur ein Anbieter, auch abgekürzt
ai-models --check ~/Projekte/app            # .env des Projekts prüfen
ai-models --check --example .               # dazu die .env.example
ai-models --check --update --example .      # Nachfolger eintragen
```

| Option | Bedeutung |
|---|---|
| `PROJEKT` | Ordner des Projekts mit der `.env`; Standard: der aktuelle Ordner, also seine `.env` (mit `--example` auch seine `.env.example`) |
| `-l` \| `--list` | Verfügbare Modelle je Anbieter zeigen, mit Anzeigename und Grenzen, wo der Anbieter sie nennt |
| `-c` \| `--check` | Jede Modell-Einstellung gegen die Liste ihres Anbieters prüfen (welche Variablen das sind: [Prüfen](#prüfen-und-nachfolger-eintragen)) |
| `-e` \| `--example` | Die `.env.example` dazunehmen: `--check` prüft auch ihre Einstellungen, `--list` sucht auch in ihr nach OpenRouter; ohne die Option liest `ai-models` sie nicht |
| `-u` \| `--update` | Nur mit `--check`: für jede unbekannte ID den Nachfolger eintragen |
| `-p` \| `--provider NAME` | Nur mit `--list`: `anthropic`, `openai` oder `openrouter`. Ein Teil reicht, gleich ob groß oder klein. Es gilt der Anfang des Namens (`anth`, `open` zeigt OpenAI und OpenRouter), sonst ein zusammenhängender Teil (`ai`), sonst ein Kürzel ab dem ersten Buchstaben (`oai`, `or`). Passt der Teil auf keinen Anbieter, endet der Aufruf mit Exit-Code 2 |
| `-h` \| `--help` | Hilfe anzeigen; ebenso ohne Argument |

| Exit-Code | Bedeutung |
|---|---|
| 0 | Alles verfügbar bzw. alle Listen geholt |
| 1 | Eine Einstellung ist unbekannt oder ließ sich nicht prüfen (Anbieter nicht erkannt, Wert ohne Modellform, Liste nicht erreichbar), oder eine Abfrage scheiterte |
| 2 | Falscher Aufruf |

[↑ Übersicht](#übersicht)

## Woher die Angaben kommen

| Anbieter | Liste | Schlüssel |
|---|---|---|
| `anthropic` | `GET https://api.anthropic.com/v1/models` | `ANTHROPIC_API_KEY` |
| `openai` | `GET https://api.openai.com/v1/models` | `OPENAI_API_KEY` |
| `openrouter` | `GET https://openrouter.ai/api/v1/models` | keiner, die Liste ist öffentlich |
| ohne Schlüssel | `GET https://models.dev/api.json` für `anthropic` und `openai` | keiner, der Katalog ist öffentlich |

- **Schlüssel:** aus `PROJEKT/.env`, sonst aus der Umgebung; aus der
  `.env.example` nie. Jeder Schlüssel geht nur an die feste Adresse seines
  Anbieters. Einer Weiterleitung folgt `ai-models` nicht, die Abfrage endet dann
  mit ihrem HTTP-Status.
- **Ohne Schlüssel** kommen Anthropic und OpenAI aus dem Katalog models.dev.
  `--check` meldet das mit dem Pfad der geprüften `.env` und kennzeichnet jedes
  Ergebnis mit „laut Katalog“; bei `--list` trägt nur die Überschrift „laut
  Katalog models.dev“, ein Hinweis auf den fehlenden Schlüssel entfällt. Der
  Katalog ist nicht kontobezogen und kann einige Tage hinter den Anbietern
  liegen. Zurückgezogene Modelle (`status: deprecated`) lässt `ai-models` weg,
  sodass `--check` für sie einen Nachfolger nennt. Der Katalog wird einmal je
  Lauf geholt (rund 7 MB) und bekommt weder einen Schlüssel noch einen Wert der
  `.env`.
- **OpenRouter** erscheint nur, wenn das Projekt es nutzt: `OPENROUTER_API_KEY` ist
  gesetzt, eine Variable beginnt mit `OPENROUTER_`, oder `openrouter` steht in
  `package.json`, `deno.json`, `pyproject.toml` oder `requirements*.txt`.
- **Anbieter einer Einstellung:** Zuerst zählt der Name (`ANTHROPIC`/`CLAUDE`,
  `OPENAI`/`GPT`, `OPENROUTER`). Sonst entscheidet die Form der ID: `claude-…`,
  `gpt-…`/`o3…` oder `anbieter/modell` für OpenRouter. Eine Einstellung der Form
  `anbieter/modell` prüft `--check` bei OpenRouter, auch wenn das Projekt
  OpenRouter sonst nicht erkennen lässt.
- OpenAI listet auch Bild-, Audio- und Embedding-Modelle. Zum Einordnen hilft die
  [Modellübersicht von OpenAI](https://developers.openai.com/api/docs/models).

[↑ Übersicht](#übersicht)

## Prüfen und Nachfolger eintragen

```text
  /home/me/app/.env
       ANTHROPIC_MODEL        ✓ claude-sonnet-5-5 verfügbar
       CLAUDE_SMALL_MODEL     ✓ claude-haiku-4-5 verfügbar (Alias für claude-haiku-4-5-20251001)
       OPENAI_MODEL           ✗ gpt-4o-2024-11-20 unbekannt oder zurückgezogen; Nachfolger: gpt-5.2
```

- **Modell-Einstellung** ist jede Variable mit `MODEL` im Namen, außer der Name
  enthält `KEY`, `TOKEN`, `SECRET` oder `PASSWORD` oder einen Teil wie `_PATH`,
  `_DIR`, `_FILE`, `_URL`, `_HOST`, `_PORT`, `_PROVIDER`, `_TIMEOUT` oder
  `_TEMPERATURE`.
- **Was nicht geprüft werden kann, bleibt offen** (Exit-Code 1): ein nicht
  erkannter Anbieter, ein Wert ohne die Modellform seines Anbieters, eine Liste
  oder ein Katalog, der nicht erreichbar ist. Leere Einstellungen zählen nicht.
- **Werte in der Ausgabe:** Eine ID erscheint nur, wenn sie keinem anderen Wert
  der geprüften Dateien gleicht und entweder in der Liste des Anbieters steht
  (etwa auch `ft:gpt-…`) oder die übliche Form seiner IDs hat.
  Werte von Schlüsseln und Variablen mit `KEY`, `TOKEN`, `SECRET` oder `PASSWORD`
  ersetzt `ai-models` in jeder Zeile durch `***`, auch in Antworten der Anbieter.
- Eine Anthropic-ID ohne Datum (Alias) gilt, wenn die Liste sie mit Datum führt.
- **Nachfolger** ist das neueste Modell derselben Familie beim selben Anbieter. Zur
  Familie gehören Anbieter-Präfix und Namensteile ohne Ziffern, etwa
  `claude-sonnet` oder `gpt-mini`. IDs wie `o3` haben keine Familie und damit
  keinen Nachfolger.
- `--update` ersetzt nur den Wert der betroffenen Zeilen. Kommentare,
  Anführungszeichen, Zeilenenden (auch CRLF), alle übrigen Zeilen und die
  Dateirechte bleiben. Ein Wert in Anführungszeichen über mehrere Zeilen ist Text,
  seine Folgezeilen gelten nicht als Einstellungen. Ohne Nachfolger bleibt die
  Zeile, und der Exit-Code ist 1.
- Eine Datei, die ein Link ist, ändert `ai-models` nicht. Die Ausgabe meldet dann
  „nicht eingetragen“, und der Exit-Code ist 1.
- Endet eine Datei in einem offenen Anführungszeichen, ist ihr Aufbau nicht
  prüfbar. `--check` meldet das mit Exit-Code 1 und ändert sie nicht.
- Ein neues Modell kann andere Parameter verlangen, etwa einen höheren
  `max_tokens`. `--list` zeigt bei Anthropic die Ausgabegrenze, bei OpenRouter die
  Kontextlänge; die Anpassung im Code bleibt Sache des Projekts.

[↑ Übersicht](#übersicht)
