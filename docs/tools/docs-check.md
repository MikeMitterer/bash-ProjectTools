# docs-check.sh — Dokumentation gegen das Projekt prüfen

[← README](../../README.md)

Dokumentation veraltet still: Ein Target wird umbenannt, ein Ordner zieht um,
eine interne Kennung soll nicht mehr in der Nutzerdoku stehen. Eine Regel in
`AGENTS.md` hilft nur, wenn gerade jemand die betroffene Datei liest.
`docs-check.sh` prüft alle Nutzerdokumente bei jedem Lauf, etwa als Teil von
`make test`.

Voraussetzung: Deno 2 und clitheme ab 0.14.0; als pipx-Paket installiert (Befehl
`docs-check`, siehe [README](../../README.de.md#schnellstart)) bringt
ProjectTools Deno mit, BashLib braucht docs-check nicht. Fehlt
Deno, bricht das Skript mit Exit-Code 1 ab und nennt beide Wege. Farben und
Abstände kommen von clitheme: Das Skript gibt über dessen `cli.lib.sh` aus
(`CLI_LIBS`, sonst `clilib-path`), die Prüfung
importiert dessen Deno-Paket `@mmit/clitheme` (`clitheme export --deno`); fehlt
es oder ist clitheme älter, bricht das Skript mit Exit-Code 1 ab und nennt die
Befehle zum Installieren und Aktualisieren. Die Zeilen sehen aus wie die der Bash-Werkzeuge im selben
Theme. Über den
pipx-Befehl nennen Hilfe und Tipps `docs-check` statt `docs-check.sh`.

## Übersicht

- [Was geprüft wird](#was-geprüft-wird)
- [Aufruf](#aufruf)
- [Ausgabe](#ausgabe)
- [Direkter Aufruf der Deno-Prüfung](#direkter-aufruf-der-deno-prüfung)
- [Format `.docs-check.conf.sh`](#format-docs-checkconfsh)
- [Doku-Abgleich zwischen zwei Ständen](#doku-abgleich-zwischen-zwei-ständen---changes-versuch)

## Was geprüft wird

Je Markdown-Datei:

- **Links und Bilder** auf Dateien im Repo, Anker im Dokument und Anker, auf
  die andere Dateien verlinken. Anker entstehen wie auf GitHub: `_` bleibt
  (`listing_id`), nur Betonung wie `_Wort_` fällt weg.
- **Befehle in Code-Formatierung** gegen das Projekt: `make` (je Verzeichnis,
  mit Einbindungen), `npm run`, `deno task`, `uv`/`poetry run`, `cargo run`,
  jeweils in dem Verzeichnis, in dem der Befehl läuft (`cd` im Codeblock,
  `make -C`, `npm --prefix`). `make` zählt nur als eigenes Wort, nicht als
  Teil einer Option wie `--make`; ein Wort direkt vor einer Umleitung
  (`make 2>/dev/null`) gilt nicht als Target. Ein `*` im Target macht es zum
  Muster, etwa `make tag-*` oder `make *-patch`: Es reicht ein passendes
  Target im Makefile. Eine Einbindung über eine Variable
  (`-include ${LIB}/extra.mk`) liest die Prüfung mit, wenn das Makefile der
  Variable einen Wert gibt (`LIB ?= lib`). Bleibt die Variable offen, ist ein
  unbekanntes Target nur ein Hinweis.
- **Variablen und Repo-Pfade** in Code-Formatierung. `NAME_*` steht für eine
  Gruppe von Variablen: Sie gilt als vorhanden, wenn eine versionierte Datei
  eine Variable mit dem Präfix `NAME_` enthält, auch zusammengesetzt wie
  `f"NAME_{x}"`.
- **Verbotene Begriffe** aus der Config und vergessene Platzhalter.

Dazu, wenn die Config es verlangt: **interne Doku** wie `AGENTS.md` nur auf
tote Links und Anker (`LINKS_ONLY`), ob **Screenshots** älter sind als der
UI-Code, den sie zeigen (`SCREENSHOTS`), ob **abhängige Dateien** wie Übersetzungen oder erzeugte
Vorschauen ihrer Basis gefolgt sind (`DEPENDS`), ob **Sprachfassungen**
gleich gegliedert sind und dieselben Links und denselben Code enthalten
(`TRANSLATIONS`), ob jede
**Umgebungsvariable, die der Code liest**, in der Doku steht
(`CODE_VARIABLES`) und ob die **Beschreibung für Agenten**, die ein Paket mit
`--skill` ausgibt, noch zum Paket passt (`SKILLS`).

[↑ Übersicht](#übersicht)

## Aufruf

Im Projekt-Root:

```bash
docs-check.sh --example > .docs-check.conf.sh   # README-Dateien, docs/ und Pflichtdateien vorschlagen
docs-check.sh --run                              # alle Dokumente aus der Config
docs-check.sh --run README.md                    # nur diese Datei
docs-check.sh --run --as README.md /pfad/entwurf.md   # Entwurf, als läge er an README.md
docs-check.sh --ack docs/images/dashboard.png    # angesehen, nichts zu tun
```

`--as PFAD` prüft genau eine Datei, etwa einen Entwurf außerhalb des Repos,
so, als läge sie schon an `PFAD` im Projekt: Relative Links gelten von dort
aus. Es geht nur mit `--run`, einem Ort und genau einer Datei; sonst
endet `docs-check` mit Exit-Code 1 und nennt einen gültigen Aufruf. Fehlt der
Entwurf, ist er ein Ordner oder eine Datei mit Zugangsdaten, ist das ein
Problem und kein grünes Ergebnis; eine Datei mit Zugangsdaten liest
`docs-check` dabei nicht.

[↑ Übersicht](#übersicht)

## Ausgabe

Die Ausgabe nennt zuerst jedes geprüfte Dokument mit seinem Ergebnis und die
ausgenommenen Pfade, dann je Befund Kategorie, Zeilen, was nicht stimmt und
was zu tun ist:

```text

  Dokumentprüfung: 4 Dokumente laut .docs-check.conf.sh
  Ausgenommen: docs/superpowers, docs/README.template.md
  ? README.md                                1 Hinweis
  ✓ docker/README.md                         in Ordnung
  ✓ unraid/README.md                         in Ordnung
  ✓ docs/stockinfo-integration-proposal.md   in Ordnung

  README.md
  Hinweis    Zeilen 27, 66, 115, 136 · 4 farbige Hinweisboxen ([!IMPORTANT], [!NOTE], [!WARNING], [!TIP]); die Config erlaubt höchstens 2 (MAX_ALERTS).
             → Nur die wirklich wichtigen behalten oder MAX_ALERTS in der Config anpassen.

Ergebnis: 4 Dokumente geprüft · keine Probleme · 1 Hinweis zum Ansehen
Hinweise sind keine Fehler, die Prüfung ist bestanden. Ob du etwas änderst, entscheidest du.
```

Am Terminal färbt docs-check jede Zeile nach den Rollen des Themes: Namen und
Pfade wie Targets in `make help`, Probleme und Hinweise in den Farben für
Gefahr und Warnung, Zusatzangaben gedimmt, Befehle zum Kopieren hervorgehoben.
Ein Befehl steht in einer eigenen Zeile unter seinem Hinweis:

```text
       → Nichts zu tun:
         docs-check.sh --ack docs/tools/repo-info.md
```

Lange Zeilen bricht docs-check am Terminal an der Breite des Themes
(`THEME_WIDTH_HELP`) oder des schmaleren Terminals um; ein Pfad, der nicht in
eine Zeile passt, wird nach „/“ oder „,“ geteilt. Ganz bleiben Befehle zum
Kopieren und die Ergebniszeile. In eine Datei oder Pipe schreibt docs-check
ohne Farben und ohne Umbruch, jede Meldung in einer Zeile; so finden Hooks und
`grep` sie.

| Kategorie | Bedeutung |
|---|---|
| **Problem** | Stimmt nicht mit dem Projekt überein; Exit-Code 1 |
| **Hinweis** | Kann stimmen, ein Mensch entscheidet; kein Fehler, Exit-Code bleibt 0 |
| **Ungeprüft** | Befehle eines Ökosystems, das das Skript nicht prüft (Go, Maven, Gradle u. a.) |
| **Info** | Nur mit `--verbose`: Zahlenangaben und externe URLs zum Gegenprüfen |

[↑ Übersicht](#übersicht)

## Direkter Aufruf der Deno-Prüfung

Die Prüfung macht `src/deno/docs-check.ts` (Deno 2), nur lesend, nur `git`,
ohne Netz. Projektfakten liest sie nur aus versionierten Dateien und nie aus
Dateien mit Zugangsdaten (`.env` außer Beispieldateien, Schlüssel, Secrets,
Token u. a.), auch nicht über Makefile-Einbindungen. Für einen Entwurf an
anderer Stelle genügt `docs-check --run --as` (siehe [Aufruf](#aufruf)); direkt
aufgerufen sieht es so aus:

```bash
map="$(deno run --quiet --allow-run=clitheme src/deno/clitheme-map.ts)"
deno run --import-map="$map" --allow-read --allow-run=git,clitheme --allow-env=TERM src/deno/docs-check.ts --as README.md /pfad/zum/entwurf.md
```

`clitheme-map.ts` gibt die Import-Map für `@mmit/clitheme` aus, wie
`docs-check` sie selbst baut.

[↑ Übersicht](#übersicht)

## Format `.docs-check.conf.sh`

```bash
#!/usr/bin/env bash
# shellcheck disable=SC2034  # von docs-check.sh gesourct

# ─── Welche Dokumente geprüft werden ───────────────────────────────────────────

# Inhaltlich zu prüfende Dokumente: Datei, Ordner (alle *.md darin) oder Muster.
DOCS=(
    "README.md"
    "docker/README.md"
    "docs"
    "**/fixtures/**/README.md"
)

# Nur auf Links, Bilder und Anker geprüft (interne Doku).
LINKS_ONLY=(
    "AGENTS.md"
    "_tickets/README.md"
)

# Aus DOCS und LINKS_ONLY ausgenommen: Datei, Ordner samt Inhalt oder Muster.
EXCLUDE=(
    "docs/superpowers"
    "docs/**/draft-*.md"
)

# ─── Was in den Dokumenten stehen darf ─────────────────────────────────────────

# Text oder regulärer Ausdruck, je optional mit "|<grund>".
# Ein Eintrag je Zusammenhang, damit jeder seinen eigenen Grund hat.
FORBIDDEN=(
    # Interne Umgebungsvariablen, in jeder Schreibweise
    "/\bP(U|G)ID\b/i|interne Variablen, nicht in Nutzerdoku"
    # Standardnutzer als Zahl und als Name
    "/\b99:100\b|\bnobody:users\b/i|Standard-IDs, nicht in Nutzerdoku"
)

# Optional: höchstens so viele farbige Hinweisboxen je Dokument.
MAX_ALERTS=2

# ─── Variablen zwischen Doku und Code ──────────────────────────────────────────

# Variablen, die keine versionierte Datei nennt, je optional mit "|<grund>".
KNOWN_VARIABLES=(
    "NO_COLOR|Standard der Kommandozeile, schaltet Farben ab"
)

# Make-Targets, die kein Makefile im Projekt enthält, je optional mit "|<grund>".
KNOWN_MAKE_TARGETS=(
    "dev-up|aus MakeLib"
)

# Optional: Code, dessen gelesene Umgebungsvariablen dokumentiert sein müssen.
CODE_VARIABLES=(
    "api/src"
    "docker"
)

# Vom Code gelesen, bewusst nicht dokumentiert, je mit "|<grund>".
INTERNAL_VARIABLES=(
    "DEBUG_SQL|nur für die Fehlersuche im Code"
)

# ─── Dateien, die es geben muss ────────────────────────────────────────────────

# Dateien, die es geben muss, je optional mit "|<grund>".
REQUIRED=(
    "LICENSE"                                # ohne "/": irgendwo im Projekt
    "./README.md"                            # mit "/": genau dort
    "docs/user-guide.md|im README verlinkt"
    "./docs/**/*-design.md"                  # Muster: mindestens ein Treffer
)

# ─── Abhängige Dateien und Screenshots ─────────────────────────────────────────

# Optional: Screenshots und der UI-Code, den sie zeigen, je
# "<ui-code>|<bilder>|<grund>"; UI-Code mit Komma für mehrere Pfade.
SCREENSHOTS=(
    "frontend/src/views,frontend/src/components|docs/images|Oberfläche"
)
# Optional: Bilder aus SCREENSHOTS ohne Altersprüfung, nur auf Vorhandensein geprüft.
SCREENSHOTS_EXCLUDE=(
    "docs/images/logo.png"
    "docs/images/diagrams"
)

# Optional: abhängige Dateien, je "<basis>|<abhängig>|<tage>|<grund>".
DEPENDS=(
    "docker/README.md|docker/preview/README.md|0|erzeugt"
    "README.md|README.de.md|3|deutsche Fassung"
)
# Gleiches Format, auch überfällig nur ein Hinweis.
DEPENDS_HINT=(
    "frontend/src/i18n|docs/user-guide.md|30|Bedienelemente im Wortlaut der App"
)

# Optional: Sprachfassungen, je "<original>|<übersetzung>|<grund>".
TRANSLATIONS=(
    "README.md|README.de.md|deutsche Fassung"
)

# ─── Beschreibung für Agenten (--skill) ────────────────────────────────────────

# Optional: Aufrufe, deren Ausgabe gegen das Paket geprüft wird, je
# "<aufruf>|<grund>"; ein Projekt ohne --skill lässt die Liste leer.
SKILLS=(
    ".venv/bin/demo --skill|Beschreibung der Befehle für Agenten"
)

# Optionen und Namen, die stimmen, obwohl die Prüfung sie nicht findet, je
# "<befehl> --option|<grund>", "<name>|<grund>" oder "<datei>|<grund>" (alle
# Namen einer Bibliothek); Grund ist Pflicht.
KNOWN_SKILL_NAMES=(
    "demo-run --verbose|reicht demo-run an pytest weiter"
)
```

**Pfade und Muster (`DOCS`, `LINKS_ONLY`, `EXCLUDE`, `REQUIRED`, `SCREENSHOTS`, `SCREENSHOTS_EXCLUDE`, `DEPENDS`, `CODE_VARIABLES`):** Pfade gelten ab dem
Projekt-Root, ein führendes `./` ist erlaubt. Muster schreiben sich wie in
`.gitignore`:

| Zeichen | Bedeutung | Beispiel |
|---|---|---|
| `*` | beliebige Zeichen innerhalb eines Ordners | `docs/*.md` |
| `**` | beliebig viele Ordner | `docs/**/*.md`, `**/README.md` |
| `?` | genau ein Zeichen | `docs/v?.md` |

Ordner und Muster in `DOCS` treffen nur Markdown-Dateien, die git nicht
ignoriert, also versionierte und neue, aber keine erzeugten Vorschauen oder
lokalen Notizen. Ein Muster ohne Treffer ist ein Problem. Ein Muster in
`EXCLUDE` darf auch einen Ordner treffen (`docs/drafts-*` schließt alles
darin aus).

**Verbotener Text (`FORBIDDEN`):** Geprüft wird jede Zeile der Dokumente aus
`DOCS`, auch in Codeblöcken; jeder Treffer ist ein Problem. Ein Eintrag hat
eine von zwei Formen, jeweils optional mit `|<grund>`:

- **Text** wie `"PUID"`: genau dieser Text, Groß-/Kleinschreibung zählt. Er
  trifft auch innerhalb von Wörtern, `"UID"` also auch `PUID`.
- **Regulärer Ausdruck** wie `"/\bP(U|G)ID\b/i"`, in JavaScript-Syntax:
  `\b` Wortgrenze, `(a|b)` Alternative, `\d+` Ziffern; Flag `i` für beliebige
  Groß-/Kleinschreibung. Das Muster darf `|` enthalten; es endet am ersten
  `/`, dem nur Flags und dann `|grund` oder das Zeilenende folgen. Ein `/` im
  Muster wird als `\/` geschrieben. Ein ungültiger Ausdruck bricht mit
  Exit-Code 2 ab.

Die Meldung nennt Zeilen, gefundenen Text und Grund. In Bash-Strings mit
doppelten Anführungszeichen bleiben `\b` und `\d` erhalten; `$` und Backticks
brauchen einen Backslash davor.

**Nur Links (`LINKS_ONLY`):** für interne Doku, die verbotene Begriffe,
Make-Targets oder Platzhalter nennen darf, etwa Projektregeln und Tickets.
Geprüft werden nur Links und Bilder auf Dateien im Repo und Anker; ein toter
Link ist ein Problem. Ein veralteter Verweis fällt so nur auf, wenn er als
Markdown-Link geschrieben ist, nicht als Fließtext wie „siehe README,
Abschnitt Setup“. Steht eine Datei auch in `DOCS`, gilt die
vollständige Prüfung.

**Bekannte Variablen (`KNOWN_VARIABLES`):** Eine Variable in
Code-Formatierung, die in keiner versionierten Datei vorkommt, ergibt einen
Hinweis. Stammt sie aus einer eingebundenen Bibliothek außerhalb des Repos
oder ist sie ein allgemeiner Standard wie `NO_COLOR`,
gehört sie hierher, damit derselbe Hinweis nicht bei jedem Lauf wiederkommt.

**Bekannte Make-Targets (`KNOWN_MAKE_TARGETS`):** `make ZIEL` in der Doku
muss im Makefile des Verzeichnisses stehen, in dem der Befehl läuft. Ein
Target aus einer eingebundenen Bibliothek außerhalb des Repos (etwa MakeLib)
findet die Prüfung dort nicht. Steht es hier, gilt es in jedem
Verzeichnis mit Makefile als vorhanden; alle anderen fehlenden Targets meldet
die Prüfung weiter. Je Eintrag `"TARGET|grund"`, etwa
`"dev-up|aus MakeLib"`.

**Variablen aus dem Code (`CODE_VARIABLES`, `INTERNAL_VARIABLES`):** Die
Gegenrichtung zu den Variablen in der Doku. Jede Umgebungsvariable, die der
Code in diesen Pfaden ausdrücklich liest (`process.env.X`,
`import.meta.env.X`, `Deno.env.get("X")`, `os.environ["X"]`,
`os.environ.pop("X")`, `getenv("X")` u. a.) oder über eine pydantic-Klasse
mit `BaseSettings` (je Feld `env_prefix` plus Feldname in Großbuchstaben),
muss in mindestens einem Dokument aus `DOCS` stehen; sonst ist das
ein Problem. So fällt eine neue Variable beim ersten Testlauf auf. Tests und
Zuweisungen (`os.environ["X"] = …`) zählen nicht. Was bewusst nicht in die
Doku gehört, steht mit Grund in `INTERNAL_VARIABLES`; liest der Code einen
solchen Eintrag nicht mehr, gibt es einen Hinweis.

**Beschreibung für Agenten (`SKILLS`, `KNOWN_SKILL_NAMES`):** Pakete
beschreiben ihre Befehle mit `<paket> --skill` für KI-Agenten (Format im
tools-Skill: `# <paket>`, `## Befehle`, `## Beispiele`, optional
`## Bibliotheken`). Befehlsnamen kommen dort meist aus derselben Quelle wie
`--help`; Beispiele, „Wann“-Texte und die Namen hinter „Wichtig:“ stehen von
Hand im Code und veralten unbemerkt. Beim Lauf über das ganze Projekt startet
`docs-check.sh` jeden Aufruf aus `SKILLS` im Projekt-Root und prüft die
Ausgabe. Eine englische Ausgabe, etwa wenn dem Paket die Übersetzung fehlt
oder ein Text neu und noch nicht übersetzt ist, zählt gleich: `## Commands`
für `## Befehle`, `## Libraries` für `## Bibliotheken`, „Important:“ für
„Wichtig:“. Hat die Ausgabe weder `## Befehle` noch `## Commands`, meldet
docs-check einen Hinweis: Befehle und Optionen bleiben dann ungeprüft, das soll
sichtbar sein. Ein Fehler ist es nicht, weil manche Pakete bewusst keine Befehle
für Agenten beschreiben (`agent-lessons --skill`). Geprüft wird:

- **wie ein Dokument** mit allen Regeln oben (Links ab dem Projekt-Root,
  Make-Targets, Variablen, verbotener Text, Platzhalter);
- **Optionen gegen `--help`:** Für das Paket (`# <paket>`) und jeden Befehl
  unter `## Befehle` läuft `<befehl> --help`, aus dem Ordner des Aufrufs,
  wenn der Befehl dort liegt, sonst aus dem `PATH`; Zuweisungen vor dem
  Aufruf (`PYTHONPATH=src/python …`) gelten auch dafür. Jede Option, die in einem
  Beispiel oder in Code-Formatierung hinter einem dieser Befehle steht, muss
  in dessen Hilfe vorkommen; in der Zeile eines Befehls unter `## Befehle`
  gehört auch eine Option ohne Befehl davor (`` `--all` ``) zu ihm. Ein
  Befehl unter `## Befehle` ist entweder ein eigener Befehl aus einem Wort
  (`` - `changelog` ``) oder ein Unterbefehl des Pakets aus mehreren Wörtern
  (`` - `devtools status` ``, `` - `sub cfg set` ``); für ihn läuft
  `<paket> <befehl> … --help`, und Optionen dahinter zählen gegen diese Hilfe,
  nicht gegen die des Pakets. Passen mehrere, gilt der längste
  (`sub cfg set --key` gegen `sub cfg set --help`, nicht gegen `sub cfg --help`). Optionen
  anderer Programme (`grep -v`) und Text in Anführungszeichen zählen nicht;
- **Namen gegen die Bibliothek:** Für jede Zeile
  `` - `<datei>`: … Wichtig: `<name>`, … `` unter `## Bibliotheken` lädt
  `docs-check.sh` die genannte Datei in einer eigenen Bash: die versionierte
  Datei des geprüften Stands über ihren absoluten Pfad, nie eine gleichnamige
  aus dem `PATH`, ohne `BASH_ENV` und mit `BASH_LIBS` auf ihren Ordner. Ist
  sie als Link versioniert oder führt ihr physischer Pfad nicht genau auf die
  versionierte Datei (etwa über ein verlinktes Verzeichnis), lädt docs-check
  sie nicht und meldet ihre Namen als ungeprüft; eine Namens-Ausnahme deckt
  das nicht. Danach
  muss jeder Name als Funktion oder Variable existieren (`declare -F`,
  `declare -p`). Kommentare und Beispiele, die das Programm hinter `--skill`
  ausgibt, zählen so nicht. Beendet sich eine Bibliothek beim Laden (`exit`,
  etwa weil eine Variable fehlt), bleibt sie beendet; ihre Namen sind dann
  ungeprüft und ein Problem. Verlangt sie Variablen, gibt man sie als
  Zuweisung im Aufruf mit; lädt sie nur in ihrem Einsatzumfeld (etwa in einem
  npm-Projekt), nimmt sie ein Eintrag mit ihrem Dateinamen in
  `KNOWN_SKILL_NAMES` als Ganzes aus; docs-check lädt sie dann gar nicht. Fehlt die Datei im Repo, ist das
  ebenfalls ein Problem.
- **Namen gegen ein Python-Modul:** Steht „(Python)“ hinter dem Namen
  (`` - `cli_theme` (Python): … Wichtig: `Output`, … ``), importiert
  `docs-check.sh` das Modul mit dem Python des Aufrufs (`python` neben dem
  Programm, etwa `.venv/bin/python`, sonst `python3` aus dem `PATH`), mit den
  Zuweisungen aus `SKILLS` (etwa `PYTHONPATH=src`) und im Projekt-Root. Jeder
  Name hinter „Wichtig:“ muss danach ein Attribut des Moduls sein; scheitert
  der Import, sind die Namen ungeprüft und ein Problem. Der Import führt den
  Code des Moduls aus, wie das Laden einer Bash-Bibliothek; ein Eintrag mit dem
  Modulnamen in `KNOWN_SKILL_NAMES` nimmt es als Ganzes aus.

Jeder Befund ist ein Problem. Ebenso ein Aufruf, der mit einem anderen
Exit-Code als 0 endet oder nichts ausgibt, und ein Befehl, dessen `--help`
scheitert. Ein Aufruf ist ein einfacher Befehl in Bash-Schreibweise:
Zuweisungen, Programm, Argumente, ohne Pipes oder Verkettungen. Anführungszeichen
gelten wie in Bash, und die Zuweisungen gelten mit demselben Wert auch für
die `--help`-Aufrufe und das Laden der Bibliotheken. Der Aufruf soll den geprüften Stand zeigen, nicht das global
installierte Paket. Eine editierbare Installation in `.venv` lädt den Code
aus dem Arbeitsbaum, auch wenn der pre-commit-Hook eine Kopie des
vorgemerkten Stands prüft. Ein vorangestelltes `PYTHONPATH=src/python` (Ort
des Pakets im Repo) geht ihr vor, etwa
`PYTHONPATH=src/python .venv/bin/<paket> --skill`. Was die Prüfung nicht findet und trotzdem stimmt,
etwa eine Option, die ein Befehl an ein anderes Programm weiterreicht, steht
mit Grund in `KNOWN_SKILL_NAMES`; ein Eintrag ohne Grund bricht mit
Exit-Code 2 ab. `SKILLS` allein genügt als Config, auch ohne `DOCS`.

Die Aufrufe aus `SKILLS` und die `--help`-Aufrufe führt `docs-check.sh` aus,
mit denselben Rechten wie die gesourcte Config selbst. Die Deno-Prüfung
bekommt nur ihre Ausgaben und startet weiterhin nichts außer `git` und
`clitheme`. Mit `--run PFAD` laufen keine Aufrufe.

**Grenzwert (`MAX_ALERTS`)** setzt nur das Projekt: Ohne Eintrag prüft das
Skript die Zahl der Hinweisboxen nicht.

**Screenshots (`SCREENSHOTS`):** Ein Eintrag
`"<ui-code>|<bilder>|<grund>"` verbindet Bilder (`.png`, `.jpg`, `.gif`,
`.webp`, `.svg`, ohne von git ignorierte) mit dem Code, den sie zeigen. Der
UI-Code ist eine Datei, ein Ordner oder ein Muster, mehrere mit Komma; welche
Ordner das sind, legt jedes Projekt selbst fest. Hat sich der UI-Code nach
einem Bild geändert, nennt die Ausgabe das Bild als Hinweis; die Prüfung
scheitert daran nicht. Verglichen wird nicht mit dem Tagesdatum: Ein altes
Bild ist richtig, solange sich die Oberfläche nicht geändert hat. Maßgeblich
ist der letzte Commit, uncommittete Änderungen zählen als „jetzt“; das
Dateidatum zählt nicht, weil Klon, Branchwechsel, Merge und Stash es neu
setzen. Ein Eintrag ohne Bild ist ein Problem. Das frühere
`MAX_SCREENSHOT_AGE_DAYS` entfällt; ist es gesetzt, bricht das Skript mit
Exit-Code 2 ab.

**Ausnahmen von der Altersprüfung (`SCREENSHOTS_EXCLUDE`):** Manche Bilder
ändern sich nicht mit dem UI-Code, etwa Logos, Diagramme oder Aufnahmen
fremder Oberflächen. Ein Eintrag nimmt solche Bilder aus `SCREENSHOTS` von der
Altersprüfung aus: Datei, Ordner samt Inhalt oder Muster, geschrieben wie in
`EXCLUDE`. Die Ausgabe führt sie als „vorhanden (ohne Altersprüfung)“, egal wie
alt sie gegenüber dem UI-Code sind; quittieren muss man sie nie. Vorhanden
sein müssen sie weiter: Trifft ein Eintrag kein Bild aus `SCREENSHOTS`, ist
das ein Problem.

**Pflichtdateien (`REQUIRED`):** Ein Eintrag ohne `/` gilt für den Dateinamen
an beliebiger Stelle im Projekt (`README.md` trifft auch `api/README.md`); mit
`/` gilt er ab dem Projekt-Root, `./README.md` meint nur das README im Root.
Eine Datei zählt nur, wenn sie **versioniert** ist (eine Datei nur auf der
Platte fehlt im Repository) und **nicht leer**; eine `.md`-Datei braucht
zusätzlich mindestens eine Überschrift (`# Titel`) außerhalb von Codeblöcken.
Fehlt eine Pflichtdatei, ist das ein Problem. Pflichtdateien,
`LINKS_ONLY`, Screenshots, `DEPENDS`, `TRANSLATIONS` und `CODE_VARIABLES` prüft `--run` nur
ohne Pfadangabe, also beim Lauf über die ganze Config.

**Abhängige Dateien (`DEPENDS`, `DEPENDS_HINT`):** Manche Dateien müssen einer
anderen bald nach deren Änderung folgen, etwa eine Übersetzung ihrem Original
oder eine erzeugte Vorschau ihrer Quelle. Ein Eintrag
`"<basis>|<abhängig>|<tage>|<grund>"` vergleicht die letzten Änderungen beider
Pfade; die Basis darf ein Ordner sein. Die Zeiten kommen aus git wie bei den
Screenshots: Commit-Zeit, uncommittete und gestagte Änderungen zählen als
„jetzt“. Landen beide im selben Commit, ist alles in Ordnung.

| Stand | Ergebnis |
|---|---|
| Abhängige Datei gleich alt oder jünger | in Ordnung |
| Basis jünger, Frist (`<tage>` ab der Basisänderung) läuft noch | Hinweis |
| Basis jünger, Frist vorbei; bei `0` sofort | Problem, bei `DEPENDS_HINT` Hinweis |
| Basis oder abhängige Datei fehlt | Problem |

Die Meldung nennt den Befehl, der die Änderungen der Basis zeigt.

**Sprachfassungen (`TRANSLATIONS`):** `DEPENDS` merkt nur, dass das
Original jünger ist als die Übersetzung, nicht, ob beide noch dasselbe sagen.
Ein Eintrag `"<original>|<übersetzung>|<grund>"` vergleicht deshalb den
Aufbau: dieselbe Folge von Überschriftenebenen und je Abschnitt dieselben
Linkziele und Bilder, denselben Inline-Code, dieselben Codeblöcke, gleich
viele Hinweisboxen, Anker im Dokument und Absätze. Jede Abweichung ist ein
Problem; eine Quittung gibt es dafür nicht.

Was sich übersetzen darf, zählt nicht: Linktexte, Anker im eigenen Dokument
(nur ihre Anzahl), die Sprachzeile mit Links auf die beiden Fassungen und die
Beschriftungen in Mermaid-Diagrammen (nur die Anzahl der Diagramme). Die
Sprachzeile darf auch absolut auf das eigene Repository zeigen, etwa
`https://github.com/<owner>/<repo>/blob/master/README.de.md` für ein README,
das zugleich als Projektseite auf PyPI dient; die Adresse des Repositorys
leitet die Prüfung aus `origin` ab. Ein absoluter Link auf eine andere Datei
oder ein anderes Repository wird verglichen wie jeder andere Link. Ob der
übersetzte Text dasselbe sagt, prüft das nicht; dafür bleibt `DEPENDS` mit
Frist. Beispiel: Fehlt in `README.de.md` im Abschnitt „Lizenz“ der Link auf
`LICENSING.md`, meldet die Prüfung „Link nur in README.md: LICENSING.md“.

**Quittung (`--ack`):** Nicht jede Änderung der Basis verlangt etwas, etwa
ein Tippfehler im README oder eine Codeänderung, die die Oberfläche nicht
berührt. Wer das geprüft hat, quittiert, statt die abhängige Datei sinnlos
anzufassen:

```bash
docs-check.sh --ack docs/images/dashboard.png   # ein Bild oder eine Datei
docs-check.sh --ack docs/images                 # alle offenen in diesem Ordner
docs-check.sh --ack                             # alle offenen Rückstände
```

Das schreibt je Paar den letzten Commit der Basis nach `.docs-check.ack` im
Projekt-Root (`abhängig|basis|commit|datum`); die Datei wird mitcommittet.
Solange die Basis keinen neueren Commit hat, gilt der Rückstand als erledigt,
auch ein überfälliges `DEPENDS`. Mit dem nächsten Commit der Basis kommt der
Hinweis zurück, und überholte Zeilen fallen beim nächsten `--ack` weg. Nicht
quittieren lassen sich Einträge mit Frist `0` (neu erzeugen statt
quittieren) und uncommittete Basen (erst committen). Die Prüfung darf beim
Quittieren nur diese eine Datei schreiben.

[↑ Übersicht](#übersicht)

## Doku-Abgleich zwischen zwei Ständen (`--changes`, Versuch)

`docs-check.ts --changes BASE[..HEAD]` prüft nicht, sondern sammelt
**Kandidaten** für den Doku-Abgleich einer Änderung: Bezeichner aus den
geänderten Codezeilen (gelesene Umgebungsvariablen, Make-Targets,
npm-Skripte, alte Texte aus den UI-Katalogen, Pfade geänderter Dateien,
`feat`-Commits) und die Stellen in den angegebenen Dokumenten, die sie
nennen. Gelesen wird nur aus git, nicht aus dem Arbeitsbaum; so lässt sich
jeder frühere Merge genauso auswerten wie ein laufender Branch.

```bash
map="$(deno run --quiet --allow-run=clitheme src/deno/clitheme-map.ts)"
deno run --import-map="$map" --allow-read --allow-run=git,clitheme --allow-env=TERM src/deno/docs-check.ts --root . \
    --changes master..HEAD --ui-catalog 'frontend/src/i18n/*.ts' \
    --exclude docs/superpowers README.md docker/README.md docs
```

Je Kandidat nennt die Ausgabe den Status: **offen** (die Doku nennt den
Bezeichner, keine dieser Stellen wurde mitgeändert), **ohne Doku-Stelle**
oder **mitgeändert** (eine Fundstelle liegt höchstens drei Zeilen neben einer
geänderten Zeile). Mit `--json` entsteht dieselbe Liste maschinenlesbar, als
Eingabe für einen Agenten, der je Kandidat entscheidet. Kandidaten sind keine
Fehler; der Exit-Code ist 0. Ob und wie das in `make test` oder den
Ticket-Abschluss kommt, klärt ein Versuch in DocBench.

[↑ Übersicht](#übersicht)
