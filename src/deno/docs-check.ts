/**
 * docs-check.ts — Nutzerdokumente gegen das Projekt prüfen. Nur lesend, ohne Netz.
 *
 * Prüft je Markdown-Datei: Links und Bilder, Anker im Dokument, Anker, auf die
 * andere Dateien verlinken, Befehle (make, npm run, deno task, uv/poetry run,
 * cargo run), Variablen und Repo-Pfade in Code-Formatierung, vergessene
 * Platzhalter und verbotene Begriffe. Gedacht für den Aufruf über
 * `src/bash/docs-check.sh`, das die Projekt-Config liest; Agenten (Skill
 * docs-conventions) rufen es auch direkt auf.
 *
 * Aufruf (die Deno-Rechte erzwingen „nur lesen, nur git, kein Netz“):
 *   deno run --allow-read --allow-run=git docs-check.ts [OPTIONEN] DATEI|ORDNER...
 *
 * Optionen:
 *   --root DIR             Repository-Wurzel (Standard: aktuelles Verzeichnis)
 *   --forbid EINTRAG       Darf in keinem geprüften Dokument stehen:
 *                          BEGRIFF[|GRUND] (Text, Groß-/Kleinschreibung zählt)
 *                          oder /MUSTER/FLAGS[|GRUND] (regulärer Ausdruck, z. B.
 *                          /\bP[UG]ID\b/ oder /nobody:users/i)
 *   --exclude PFAD         Datei, Ordner oder Muster (relativ zur Wurzel) auslassen
 *   --max-alerts N         Höchstens N Hinweisboxen je Dokument (ohne: keine Grenze)
 *   --require EINTRAG      Pflichtdatei: NAME (irgendwo), PFAD oder MUSTER (* und **)
 *                          ab Root, optional |GRUND; zählt nur versioniert,
 *                          nicht leer und als .md mit Überschrift
 *   --links-only PFAD      Datei, Ordner oder Muster nur auf Links, Bilder und
 *                          Anker prüfen (interne Doku wie AGENTS.md)
 *   --known-variable NAME  Variable gilt als bekannt, optional NAME|GRUND
 *                          (z. B. aus einer nicht versionierten Bibliothek)
 *   --code-variables PFAD  Code (Datei, Ordner, Muster), dessen gelesene
 *                          Umgebungsvariablen ein geprüftes Dokument nennen muss
 *   --internal-variable NAME|GRUND
 *                          Vom Code gelesen, bewusst nicht dokumentiert
 *   --screenshot UI-CODE|BILDER[|GRUND]
 *                          Hinweis, wenn sich der UI-Code (Datei, Ordner,
 *                          Muster, mehrere mit Komma) nach einem Bild geändert
 *                          hat; nicht gegen das Tagesdatum
 *   --screenshot-exclude BILDER
 *                          Bild, Ordner oder Muster aus --screenshot nur auf
 *                          Vorhandensein prüfen, nicht auf sein Alter
 *   --depends BASIS|ABHÄNGIG|TAGE[|GRUND]
 *                          ABHÄNGIG muss BASIS folgen: Ändert sich die Basis
 *                          später, ist das ein Hinweis, nach TAGE Tagen ein
 *                          Problem (0: im selben Commit). Zeiten aus git;
 *                          uncommittete Änderungen zählen als „jetzt“
 *   --depends-hint EINTRAG Wie --depends, aber auch überfällig nur ein Hinweis
 *   --translation ORIGINAL|ÜBERSETZUNG[|GRUND]
 *                          Sprachfassungen vergleichen: dieselbe Gliederung
 *                          und je Abschnitt dieselben Linkziele, Bilder,
 *                          Inline-Code, Codeblöcke, Hinweisboxen und Absätze
 *   --ack PFAD             Statt der Prüfung: offene Rückstände dieser
 *                          abhängigen Datei oder dieses Ordners quittieren
 *                          (schreibt .docs-check.ack; braucht --allow-write)
 *   --ack-all              Statt der Prüfung: alle offenen Rückstände quittieren
 *   --changes BASE[..HEAD] Statt der Prüfung: Kandidaten für den Doku-Abgleich
 *                          zwischen zwei Ständen (HEAD ohne Angabe: HEAD).
 *                          DATEI|ORDNER sind die Dokumente; gelesen wird nur aus git
 *   --ui-catalog PFAD      Mit --changes: Datei oder Muster mit UI-Texten (i18n)
 *   --json                 Mit --changes: Bericht als JSON
 *   --as PFAD              Späterer Ort einer einzelnen Datei im Repo (Entwurf)
 *   --skill-dir ORDNER     Eine --skill-Ausgabe, von docs-check.sh abgelegt (call,
 *                          reason, exit, output.md, help/<befehl>.txt|.exit): wie
 *                          ein Dokument, Optionen gegen --help, Namen gegen den Code
 *   --known-skill-name EINTRAG
 *                          Ausnahme für --skill-dir: „befehl --option|GRUND“ oder
 *                          „name|GRUND“; ohne Grund Exit-Code 2
 *   --verbose              Auch fehlerfreie Dateien, Zahlenangaben und URLs zeigen
 *
 * DATEI|ORDNER darf auch ein Muster sein (`*` in einem Ordner, `**` beliebig
 * tief, `?` ein Zeichen). Ordner und Muster treffen *.md und *.mdx, die git
 * nicht ignoriert; ein Muster ohne Treffer ist ein Problem. Links gelten relativ zum Ort
 * der Datei. Befehle und Pfade in Code-Formatierung gelten bei einem README
 * relativ zu seinem Verzeichnis (Unterprojekt), sonst relativ zur Wurzel.
 * Befehle werden in dem Verzeichnis geprüft, in dem sie laufen (cd im
 * Codeblock, make -C, npm --prefix; Deno und uv suchen ihre Konfiguration
 * aufwärts).
 *
 * Projektfakten stammen nur aus versionierten Dateien und nie aus sensiblen
 * Dateien (isSensitive: `.env` außer Beispielvarianten, Schlüssel, Zertifikate,
 * Secrets, Token, Zugangs- und Datenbankdateien) – auch nicht über
 * Makefile-Einbindungen.
 *
 * Ausgabe: zuerst jedes geprüfte Dokument mit Ergebnis, dann je Befund
 * Kategorie, Zeilen, was nicht stimmt und was zu tun ist. Kategorien:
 * „Problem“ (Exit-Code 1), „Hinweis“ (ein Mensch entscheidet, kein Fehler), „Ungeprüft“
 * (Befehle eines Ökosystems, das das Skript nicht kennt), „Info“ (nur mit
 * --verbose). --config-name nennt die Config in der Kopfzeile. Farben und
 * Abstände kommen vom Deno-Paket @mmit/clitheme der installierten clitheme-Version; die
 * Import-Map dafür baut clitheme-map.ts (docs-check.sh gibt sie mit --import-map mit).
 *
 * Tests: deno test --allow-read --allow-write --allow-run=git,deno,clitheme --allow-env=TERM tests/deno/docs-check.test.ts
 */

import { plain, type Role, Theme } from "@mmit/clitheme";

const SKIP_DIRS = new Set([
  "node_modules",
  ".git",
  "dist",
  "build",
  "target",
  ".venv",
  "venv",
  "__pycache__",
  ".next",
  ".nuxt",
  "coverage",
  ".cache",
  ".idea",
  ".vscode",
  ".libs",
]);
const DOC_SUFFIXES = new Set([".md", ".mdx"]);
const TEXT_SUFFIXES = new Set([
  ".md",
  ".mdx",
  ".rst",
  ".txt",
  ".xml",
  ".html",
  ".yml",
  ".yaml",
  ".json",
  ".vue",
  ".ts",
  ".tsx",
  ".js",
  ".mjs",
  ".py",
]);
const CODE_SUFFIXES = new Set([
  ".ts",
  ".tsx",
  ".js",
  ".mjs",
  ".cjs",
  ".py",
  ".go",
  ".rs",
  ".sh",
  ".java",
  ".kt",
  ".rb",
  ".php",
]);
// Werkzeuge, die `uv run` / `poetry run` aus der Umgebung starten, ohne Eintrag in pyproject.toml.
const PYTHON_TOOLS = new Set([
  "python",
  "python3",
  "pytest",
  "ruff",
  "mypy",
  "black",
  "pip",
  "uvicorn",
  "gunicorn",
  "flask",
  "alembic",
  "coverage",
  "pre-commit",
  "ipython",
  "jupyter",
]);
// Befehle, für die es keine Prüfung gibt: Sie werden aufgelistet statt stillschweigend durchgelassen.
const UNVERIFIED =
  /^\s*(go\s+(?:run|build|test|install|generate)|mvn|\.\/mvnw|gradle|\.\/gradlew|composer|bundle\s+exec|rake|dotnet|swift\s+(?:run|build|test)|mix|cabal|stack)\b/;
const ENV_EXAMPLES = new Set([".env.example", ".env.sample", ".env.template", "env.example"]);
/**
 * Dateien, die Zugangsdaten, Schlüssel oder persönliche Daten enthalten
 * können. Das Skript öffnet sie nie – weder bei der Suche nach Variablen noch
 * über Makefile-Einbindungen noch als zu prüfendes Dokument. Beispieldateien
 * (ENV_EXAMPLES) bleiben lesbar.
 */
const SENSITIVE_NAME = new RegExp(
  [
    String.raw`^\.env(\..+)?$`,
    String.raw`^env$`,
    String.raw`\.env$`,
    String
      .raw`\.(pem|key|crt|cer|der|p12|pfx|jks|keystore|truststore|asc|gpg|kdbx|ovpn|sec|secrets?|token|tfstate|tfvars|sqlite3?|db)$`,
    String.raw`^id_(rsa|dsa|ecdsa|ed25519)(\.pub)?$`,
    String.raw`^known_hosts$`,
    String.raw`^authorized_keys$`,
    String.raw`^\.(netrc|npmrc|pypirc|git-credentials|htpasswd|dockercfg|pgpass|my\.cnf)$`,
    String
      .raw`^(secrets?|credentials?|auth|token|tokens|service[-_]?account)([-_.].*)?\.(json|ya?ml|toml|ini|txt|env)$`,
    String.raw`^(kubeconfig|wg\d*\.conf)$`,
    String.raw`\.tfstate\.backup$`,
  ].join("|"),
  "i",
);
const SENSITIVE_DIR = /(^|\/)(\.ssh|\.gnupg|\.aws|\.kube|\.docker|secrets?|\.local-data)(\/|$)/i;
const FENCE = /^\s*(```|~~~)/;
const ALERT = /^>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]/gm;
const LINK =
  /!?\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)|<img[^>]+src="([^"]+)"|<a[^>]+href="([^"]+)"|<source[^>]+srcset="([^"\s]+)/g;
const COUNT =
  /\b(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|twenty|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf|\d+)\s+(?:[\p{L}-]+\s+)?\p{L}+\b/giu;
const UNIT =
  /\b(seconds?|minutes?|hours?|days?|weeks?|months?|years?|pixels?|bytes?|lines?|words?|characters?|times|steps?|ports?|versions?|Sekunden|Minuten|Stunden|Tage[n]?|Wochen|Monate[n]?|Jahre[n]?|Pixel|Bytes?|Zeilen|Wörter[n]?|Zeichen|Schritte[n]?|Versionen)\b/iu;

/**
 * Ausdrückliche Lesezugriffe auf Umgebungsvariablen im Code. Zuweisungen und
 * Shell-Variablen (`$X`) zählen nicht: Sie lesen nicht sicher aus der Umgebung.
 */
const ENV_READS = [
  /process\.env\.([A-Z][A-Z0-9_]+)/g,
  /process\.env\[['"]([A-Z][A-Z0-9_]+)/g,
  /import\.meta\.env\.([A-Z][A-Z0-9_]+)/g,
  /Deno\.env\.get\(['"]([A-Z][A-Z0-9_]+)/g,
  // os.environ["X"], .get("X"), .pop("X") — pop liest und entfernt zugleich
  /os\.environ(?:\.get|\.pop)?\(?\[?['"]([A-Z][A-Z0-9_]+)/g,
  // getenv (Python, PHP, C), Getenv/LookupEnv (Go), System.getenv (Java/Kotlin)
  /[Gg]etenv\(['"]([A-Z][A-Z0-9_]+)/g,
  /LookupEnv\(['"]([A-Z][A-Z0-9_]+)/g,
  // Rust: env::var("X"), env::var_os("X")
  /env::var(?:_os)?\(['"]([A-Z][A-Z0-9_]+)/g,
  // Ruby: ENV["X"], ENV.fetch("X")
  /\bENV(?:\.fetch\(|\[)['"]([A-Z][A-Z0-9_]+)/g,
];

/**
 * Felder einer Klasse, die direkt von pydantic `BaseSettings` erbt: pydantic
 * liest jedes aus der Umgebung, als `env_prefix` plus Feldname in
 * Großbuchstaben. Felder sind Zeilen `name: Typ` auf der ersten Einrückung des
 * Klassenkörpers; Docstrings, `model_config` und `ClassVar` zählen nicht.
 */
function settingsVariables(path: string, text: string): string[] {
  if (suffix(path) !== ".py") return [];
  const names: string[] = [];
  const lines = text.split("\n");
  lines.forEach((line, start) => {
    const head = line.match(/^([ \t]*)class\s+\w+\s*\(([^)]*)\)\s*:/);
    if (!head || !/\bBaseSettings\b/.test(head[2])) return;
    const body: string[] = [];
    for (const next of lines.slice(start + 1)) {
      if (next.trim() && next.match(/^[ \t]*/)![0].length <= head[1].length) break;
      body.push(next);
    }
    const code = body.join("\n").replace(/("""|''')[\s\S]*?\1/g, "").split("\n");
    const indent = code.find((next) => next.trim())?.match(/^[ \t]*/)?.[0];
    const prefix = code.join("\n").match(/env_prefix['"]?\s*[=:]\s*['"]([^'"]*)['"]/)?.[1] ?? "";
    for (const next of code) {
      const field = next.match(/^([ \t]*)([A-Za-z]\w*)\s*:(?!=)\s*(\S*)/);
      if (!field || field[1] !== indent || field[2] === "model_config") continue;
      if (/^(typing\.)?ClassVar\b/.test(field[3])) continue;
      names.push(`${prefix}${field[2]}`.toUpperCase());
    }
  });
  return names;
}

/** Testcode: liefert keine Projektfakten und keine Pflicht zur Doku. */
function isTestPath(path: string): boolean {
  return /(^|\/)(tests?|__tests__|spec)(\/|$)|\.(spec|test)\./.test(path);
}

export function isSensitive(path: string): boolean {
  const name = path.slice(path.lastIndexOf("/") + 1);
  if (ENV_EXAMPLES.has(name)) return false;
  return SENSITIVE_NAME.test(name) || SENSITIVE_DIR.test(path);
}

export interface Project {
  root: string;
  files: string[];
}

/** Make-Targets eines Verzeichnisses, samt fest eingebundener Dateien. */
interface MakeDir {
  targets: Set<string>;
  /** Eine Einbindung nutzt Variablen oder fehlt: Unbekannte Targets sind dann nur verdächtig. */
  unresolved: boolean;
}

interface Facts {
  makeTargets: Map<string, MakeDir>;
  npmScripts: Map<string, Set<string>>;
  denoTasks: Map<string, Set<string>>;
  pythonScripts: Map<string, Set<string>>;
  cargoNames: Set<string>;
  variables: Map<string, Set<string>>;
  /** Make-Targets aus der Config (KNOWN_MAKE_TARGETS), unabhängig vom Verzeichnis. */
  knownMakeTargets: Set<string>;
}

/**
 * Ein verbotener Begriff aus der Projekt-Config, mit optionaler Begründung.
 * `term` ist der Text aus der Config; `pattern` ist gesetzt, wenn er als
 * regulärer Ausdruck (`/muster/flags`) angegeben war.
 */
export interface Forbidden {
  term: string;
  reason: string;
  pattern?: RegExp;
}

/**
 * Liest einen Config-Eintrag: `BEGRIFF[|GRUND]` oder `/MUSTER/FLAGS[|GRUND]`.
 * Beim Muster endet der Ausdruck am ersten `/`, dem nur Flags und dann `|`
 * oder das Ende folgen; so darf das Muster selbst `|` enthalten. Ein `/` im
 * Muster wird als `\/` geschrieben.
 */
export function parseForbidden(entry: string): Forbidden | string {
  const regex = entry.match(/^\/(.+?)\/([dimsuv]*)(?:\|(.*))?$/s);
  if (regex) {
    try {
      return {
        term: `/${regex[1]}/${regex[2]}`,
        reason: (regex[3] ?? "").trim(),
        pattern: new RegExp(regex[1], regex[2]),
      };
    } catch (error) {
      return `ungültiger regulärer Ausdruck ${entry}: ${(error as Error).message}`;
    }
  }
  const [term, ...reason] = entry.split("|");
  return term ? { term, reason: reason.join("|").trim() } : `leerer Begriff: ${entry}`;
}

/**
 * Ein Befund. `problem` lässt die Prüfung scheitern; `check` muss ein Mensch
 * ansehen; `unchecked` kann das Skript nicht prüfen; `info` erscheint nur mit
 * --verbose. `message` sagt, was nicht stimmt, `advice`, was zu tun ist.
 */
export interface Finding {
  lines: number[];
  level: "problem" | "check" | "unchecked" | "info";
  message: string;
  advice: string;
}

// ------------------------------------------------------------ Hilfen

function suffix(path: string): string {
  const dot = path.lastIndexOf(".");
  return dot > path.lastIndexOf("/") ? path.slice(dot).toLowerCase() : "";
}

function baseName(path: string): string {
  return path.slice(path.lastIndexOf("/") + 1);
}

/**
 * Der Entwurf (--as) als aufgelöster Pfad, der gelesen wird, oder warum er nicht geprüft
 * wird: Er muss eine lesbare Datei sein, und eine Datei mit Zugangsdaten wird wie im
 * normalen Weg (expandDocuments) nie gelesen, auch nicht über einen Link mit anderem Namen.
 */
function checkedDraft(path: string): { path: string } | { problem: string } {
  let real: string;
  try {
    real = Deno.realPathSync(path);
  } catch {
    return { problem: "Entwurf fehlt" };
  }
  if (!Deno.statSync(real).isFile) return { problem: "Entwurf ist keine Datei" };
  if (isSensitive(path) || isSensitive(real)) {
    return { problem: "Datei mit Zugangsdaten, wird nicht gelesen" };
  }
  try {
    Deno.readTextFileSync(real);
  } catch {
    return { problem: "Entwurf nicht lesbar" };
  }
  return { path: real };
}

function readText(path: string): string {
  try {
    return Deno.readTextFileSync(path);
  } catch {
    return "";
  }
}

/** Prozent-kodierte Linkpfade (z. B. %20) wie der Browser auflösen; kaputte Kodierung bleibt stehen. */
function safeDecode(path: string): string {
  try {
    return decodeURI(path);
  } catch {
    return path;
  }
}

function exists(path: string): boolean {
  try {
    Deno.statSync(path);
    return true;
  } catch {
    return false;
  }
}

function git(root: string, ...args: string[]): string {
  try {
    const output = new Deno.Command("git", {
      args: ["-C", root, ...args],
      stdout: "piped",
      stderr: "null",
    }).outputSync();
    return output.success ? new TextDecoder().decode(output.stdout).trim() : "";
  } catch {
    return "";
  }
}

function normalize(path: string): string {
  const parts: string[] = [];
  for (const part of path.split("/")) {
    if (part === "..") parts.pop();
    else if (part && part !== ".") parts.push(part);
  }
  return parts.join("/");
}

function directoryOf(path: string): string {
  return path.includes("/") ? path.slice(0, path.lastIndexOf("/")) : ".";
}

/** Pfad relativ zu einem Verzeichnis des Repos auflösen; '.' ist die Wurzel. */
function join(directory: string, relative: string): string {
  return normalize(`${directory}/${relative}`) || ".";
}

/**
 * Projektdateien: nur, was git versioniert – unversionierte Dateien können
 * frische Geheimnisse sein, die noch in keinem .gitignore stehen. Ohne git ein
 * begrenzter Lauf ohne Symlinks. Sensible Dateien (isSensitive) fehlen immer.
 */
function listFiles(root: string): string[] {
  const listed = git(root, "ls-files", "--cached");
  if (listed) {
    return [...new Set(listed.split("\n"))]
      .filter((path) => !path.split("/").some((part) => SKIP_DIRS.has(part)) && !isSensitive(path))
      .filter((path) => {
        try {
          const info = Deno.lstatSync(`${root}/${path}`);
          return info.isFile && !info.isSymlink;
        } catch {
          return false;
        }
      })
      .sort();
  }
  const result: string[] = [];
  const walk = (directory: string, depth: number) => {
    for (const entry of Deno.readDirSync(`${root}/${directory}`)) {
      if (entry.isSymlink) continue;
      const path = directory ? `${directory}/${entry.name}` : entry.name;
      if (
        entry.isDirectory && !SKIP_DIRS.has(entry.name) && !entry.name.startsWith(".") &&
        !isSensitive(`${path}/x`) && depth < 4
      ) walk(path, depth + 1);
      else if (entry.isFile && !isSensitive(path)) result.push(path);
    }
  };
  walk("", 0);
  return result.sort();
}

export function loadProject(root = "."): Project {
  const real = Deno.realPathSync(root);
  return { root: real, files: listFiles(real) };
}

/**
 * Targets eines Makefiles und der Dateien, die es einbindet. Ein Pfad mit
 * Variablen (`-include ${LIB}/x.mk`) wird aufgelöst, wenn das Makefile oder
 * eine schon gelesene Einbindung der Variable einen Wert gibt (`LIB ?= lib`);
 * sonst gilt die Einbindung als unsicher. Eingebundene sensible Dateien
 * (z. B. `-include .env`) werden nie geöffnet: Sie enthalten Zugangsdaten und
 * keine Targets.
 */
function readMakefile(
  root: string,
  path: string,
  info: MakeDir,
  seen: Set<string>,
  variables = new Map<string, string>(),
): void {
  if (seen.has(path)) return;
  seen.add(path);
  const text = readText(`${root}/${path}`);
  for (const match of text.matchAll(/^([A-Za-z0-9_.-]+(?:[ \t]+[A-Za-z0-9_.-]+)*)[ \t]*:(?!=)/gm)) {
    for (const target of match[1].split(/\s+/)) info.targets.add(target);
  }
  // `?=` setzt nur, was noch keinen Wert hat; `=`, `:=` und `::=` überschreiben.
  const assignment =
    /^ *(?:export[ \t]+|override[ \t]+)*([A-Za-z_][\w.-]*)[ \t]*(\?|::?)?=[ \t]*(.*)$/gm;
  for (const match of text.matchAll(assignment)) {
    if (match[2] === "?" && variables.has(match[1])) continue;
    variables.set(match[1], match[3].replace(/[ \t]*#.*$/, "").trim());
  }
  for (const match of text.matchAll(/^[ \t]*-?s?include[ \t]+(.+)$/gm)) {
    for (const raw of match[1].trim().split(/\s+/)) {
      const file = expandMakeVariables(raw, variables);
      if (isSensitive(file)) continue;
      if (/[$*?]/.test(file)) {
        info.unresolved = true;
        continue;
      }
      const included = join(directoryOf(path), file);
      if (exists(`${root}/${included}`)) readMakefile(root, included, info, seen, variables);
      else info.unresolved = true;
    }
  }
}

/**
 * Setzt `$(NAME)` und `${NAME}` mit bekannten Werten ein, auch geschachtelt.
 * Was unbekannt bleibt (`$(HOME)`, `$(shell …)`), bleibt mit `$` stehen.
 */
function expandMakeVariables(text: string, variables: Map<string, string>): string {
  let result = text;
  for (let depth = 0; depth < 10 && result.includes("$"); depth++) {
    const next = result.replace(
      /\$(?:\(([A-Za-z_][\w.-]*)\)|\{([A-Za-z_][\w.-]*)\})/g,
      (reference, round, curly) => variables.get(round ?? curly) ?? reference,
    );
    if (next === result) break;
    result = next;
  }
  return result;
}

/** Sehr einfacher TOML-Leser: Schlüssel je Abschnitt, Werte nur als Text. */
function tomlSections(text: string): Map<string, Array<[string, string]>> {
  const sections = new Map<string, Array<[string, string]>>();
  let current = "";
  for (const raw of text.split("\n")) {
    const line = raw.replace(/\s+#.*$/, "").trim();
    const header = line.match(/^\[\[?([^\]]+)\]\]?$/);
    if (header) {
      current = header[1].trim();
      if (!sections.has(current)) sections.set(current, []);
      continue;
    }
    const pair = line.match(/^["']?([\w.-]+)["']?\s*=\s*(.*)$/);
    if (pair) {
      if (!sections.has(current)) sections.set(current, []);
      sections.get(current)!.push([pair[1], pair[2].replace(/^["']|["']$/g, "")]);
    }
  }
  return sections;
}

function collectFacts(project: Project): Facts {
  const makeTargets = new Map<string, MakeDir>();
  const npmScripts = new Map<string, Set<string>>();
  const denoTasks = new Map<string, Set<string>>();
  const pythonScripts = new Map<string, Set<string>>();
  const cargoNames = new Set<string>();
  const variables = new Map<string, Set<string>>();
  const addVariable = (name: string, source: string) => {
    if (!variables.has(name)) variables.set(name, new Set());
    variables.get(name)!.add(source);
  };
  for (const path of project.files) {
    const name = baseName(path);
    const full = `${project.root}/${path}`;
    if (["Makefile", "makefile", "GNUmakefile"].includes(name) || suffix(path) === ".mk") {
      const makefile = readText(full);
      for (const match of makefile.matchAll(/^\s*(?:export\s+)?([A-Z][A-Z0-9_]+)\s*[?:+]?=/gm)) {
        addVariable(match[1], path);
      }
      // Targets je Verzeichnis: `make x` läuft dort, wo das Makefile liegt.
      if (suffix(path) !== ".mk") {
        const directory = directoryOf(path);
        if (!makeTargets.has(directory)) {
          makeTargets.set(directory, { targets: new Set(), unresolved: false });
        }
        readMakefile(project.root, path, makeTargets.get(directory)!, new Set());
      }
    } else if (name === "package.json") {
      try {
        const data = JSON.parse(readText(full));
        npmScripts.set(directoryOf(path), new Set(Object.keys(data.scripts ?? {})));
      } catch { /* kaputtes package.json überspringen */ }
    } else if (name === "deno.json" || name === "deno.jsonc") {
      try {
        const data = JSON.parse(
          readText(full).replace(/^\s*\/\/.*$/gm, "").replace(/\/\*[\s\S]*?\*\//g, ""),
        );
        denoTasks.set(directoryOf(path), new Set(Object.keys(data.tasks ?? {})));
      } catch { /* kaputte deno.json überspringen */ }
    } else if (name === "pyproject.toml") {
      const sections = tomlSections(readText(full));
      const scripts = [
        ...(sections.get("project.scripts") ?? []),
        ...(sections.get("tool.poetry.scripts") ?? []),
      ];
      pythonScripts.set(directoryOf(path), new Set(scripts.map(([key]) => key)));
    } else if (name === "Cargo.toml") {
      const sections = tomlSections(readText(full));
      for (const key of ["package", "bin"]) {
        for (const [field, value] of sections.get(key) ?? []) {
          if (field === "name") cargoNames.add(value);
        }
      }
    } else if (ENV_EXAMPLES.has(name)) {
      for (const match of readText(full).matchAll(/^\s*([A-Z][A-Z0-9_]+)\s*=/gm)) {
        addVariable(match[1], path);
      }
    }
    const isCode = CODE_SUFFIXES.has(suffix(path)) || name.startsWith("Dockerfile") ||
      /(compose|Procfile)/.test(name);
    if (isCode && !isTestPath(path)) {
      const text = readText(full);
      const patterns = [
        ...ENV_READS,
        /^\s*(?:ENV\s+)?([A-Z][A-Z0-9_]+)=/gm,
        /\$\{?([A-Z][A-Z0-9_]{2,})\b/g,
      ];
      for (const pattern of patterns) {
        for (const match of text.matchAll(pattern)) addVariable(match[1], path);
      }
      for (const name of settingsVariables(path, text)) addVariable(name, path);
    }
  }
  return {
    makeTargets,
    npmScripts,
    denoTasks,
    pythonScripts,
    cargoNames,
    variables,
    knownMakeTargets: new Set(),
  };
}

/** Anker, auf die andere Dateien in `target` (Pfad im Repo, z. B. api/README.md) verlinken. */
function inboundAnchors(project: Project, target: string): Map<string, Set<string>> {
  const anchors = new Map<string, Set<string>>();
  const name = baseName(target).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  // Anker mit Umlauten, roh (#prüfen) oder kodiert (#pr%C3%BCfen).
  const pattern = new RegExp(`([\\w./-]*${name})#([\\p{L}\\p{N}_%-]+)`, "gu");
  for (const path of project.files) {
    if (!TEXT_SUFFIXES.has(suffix(path)) || path === target) continue;
    const directory = path.includes("/") ? path.slice(0, path.lastIndexOf("/")) : "";
    for (const match of readText(`${project.root}/${path}`).matchAll(pattern)) {
      if (normalize(directory ? `${directory}/${match[1]}` : match[1]) !== target) continue;
      const anchor = safeDecode(match[2]);
      if (!anchors.has(anchor)) anchors.set(anchor, new Set());
      anchors.get(anchor)!.add(path);
    }
  }
  return anchors;
}

/**
 * GitHub-Anker einer Überschrift: aus dem dargestellten Text, `_` bleibt.
 * Nur `_` am Wortrand außerhalb von Code ist Betonung und fällt weg
 * (`_Betont_` → `betont`, `listing_id` und `` `a_b` `` bleiben).
 */
function slugify(heading: string): string {
  return heading.replace(/<[^>]+>/g, "").trim()
    .split(/(`+[^`]*`+)/)
    .map((part, index) =>
      index % 2 ? part : part.replace(/(^|[^\p{L}\p{N}_])_+|_+(?=[^\p{L}\p{N}_]|$)/gu, "$1")
    )
    .join("")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\-_ ]/gu, "")
    .replace(/ /g, "-");
}

/** Zeilen außerhalb von Codeblöcken, mit Zeilennummer. */
function proseLines(text: string): Array<[number, string]> {
  const result: Array<[number, string]> = [];
  let inFence = false;
  text.split("\n").forEach((line, index) => {
    if (FENCE.test(line)) {
      inFence = !inFence;
      return;
    }
    if (!inFence) result.push([index + 1, line]);
  });
  return result;
}

/**
 * Inline-Code und Codeblöcke – dort stehen Befehle, Variablen und Pfade. Das
 * dritte Feld nennt den Codeblock (Nummer ab 0) oder -1 für Inline-Code; ein
 * `cd` gilt bis zum Ende seines Blocks.
 */
function codeSnippets(text: string): Array<[number, string, number]> {
  const result: Array<[number, string, number]> = [];
  let inFence = false;
  let block = -1;
  text.split("\n").forEach((line, index) => {
    if (FENCE.test(line)) {
      inFence = !inFence;
      if (inFence) block++;
      return;
    }
    if (inFence) result.push([index + 1, line, block]);
    else for (const match of line.matchAll(/`([^`]+)`/g)) result.push([index + 1, match[1], -1]);
  });
  return result;
}

/** Kommt der Name in irgendeiner versionierten Nicht-Markdown-Datei vor? Schwacher, aber echter Beleg. */
function mentionedOutsideDocs(
  name: string,
  project: Project,
  cache: Map<string, string>,
  prefix = false,
): boolean {
  // Ein Präfix (NAME_ aus `NAME_*`) zählt, wenn eine Variable mit ihm beginnt,
  // auch zusammengesetzt (f"NAME_{x}", "NAME_$x"); nur Kleinbuchstaben danach nicht.
  const pattern = new RegExp(`\\b${name}${prefix ? "(?![a-z])" : "\\b"}`);
  for (const path of project.files) {
    if ([".md", ".mdx", ".png", ".jpg", ".svg", ".gif", ".webp", ".ico"].includes(suffix(path))) {
      continue;
    }
    if (!cache.has(path)) cache.set(path, readText(`${project.root}/${path}`));
    if (pattern.test(cache.get(path)!)) return true;
  }
  return false;
}

/** Nächstes Verzeichnis ab `directory` aufwärts, für das eine Karte Einträge hat (wie Deno und uv suchen). */
function upward<T>(map: Map<string, T>, directory: string): [string, T] | undefined {
  for (let current = directory;; current = directoryOf(current)) {
    if (map.has(current)) return [current, map.get(current)!];
    if (current === ".") return undefined;
  }
}

type Report = (level: Finding["level"], message: string, advice: string) => void;

/** Ort eines Befehls in Worten: „in der Wurzel“ oder „in api/“. */
function inDirectory(directory: string): string {
  return directory === "." ? "in der Wurzel" : `in ${directory}/`;
}

/** Muster aus einem Target mit `*` (`tag-*`, `*-patch`): `*` steht für beliebige Zeichen. */
function targetPattern(target: string): RegExp {
  const literal = (part: string) => part.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`^${target.split("*").map(literal).join(".*")}$`);
}

/** Prüft einen einzelnen Befehl gegen das Verzeichnis, in dem er läuft. */
function checkCommand(command: string, directory: string, facts: Facts, report: Report): void {
  const fix = "Befehl korrigieren oder entfernen.";
  // make nur als eigenes Wort, nicht als Teil einer Option (`--make`); ein
  // Wort direkt vor einer Umleitung (`make 2>/dev/null`) ist kein Target. Ein
  // `*` im Target (`make tag-*`) steht für eine Gruppe von Targets.
  for (
    const match of command.matchAll(
      /(?<![\w./-])make\s+(?:-C\s+(\S+)\s+)?([A-Za-z0-9_.*-]+)(?![\w.<>*-])/g,
    )
  ) {
    const target = match[2];
    if (target.includes("=") || target.startsWith("-")) continue;
    const makeDirectory = match[1] ? join(directory, match[1]) : directory;
    const info = facts.makeTargets.get(makeDirectory);
    const pattern = target.includes("*") ? targetPattern(target) : undefined;
    const known = (name: string) => pattern ? pattern.test(name) : name === target;
    // Ein Target aus der Config gilt als vorhanden, wo es ein Makefile gibt.
    if (info && [...facts.knownMakeTargets].some(known)) continue;
    if (!info) {
      report(
        "problem",
        `\`make ${target}\`: Es gibt kein Makefile ${inDirectory(makeDirectory)}.`,
        fix,
      );
    } else if (![...info.targets].some(known)) {
      if (info.unresolved) {
        report(
          "check",
          `\`make ${target}\`: ${
            pattern ? "Kein Target passt auf dieses Muster" : "Das Target steht nicht"
          } im Makefile ${inDirectory(makeDirectory)}. ` +
            "Das Makefile bindet aber Dateien über Variablen ein, die das Skript nicht auflösen kann.",
          `Mit \`make help\` nachsehen, ob es das Target gibt; sonst ${fix.toLowerCase()}`,
        );
      } else {
        report(
          "problem",
          pattern
            ? `\`make ${target}\`: Kein Target im Makefile ${
              inDirectory(makeDirectory)
            } passt auf dieses Muster.`
            : `\`make ${target}\`: Dieses Target gibt es im Makefile ${
              inDirectory(makeDirectory)
            } nicht.`,
          fix,
        );
      }
    }
  }
  for (
    const match of command.matchAll(
      /\bnpm\s+(?:--prefix\s+(\S+)\s+)?run\s+([\w:.-]+)(?:\s+--prefix\s+(\S+))?/g,
    )
  ) {
    const prefix = match[1] ?? match[3];
    const npmDirectory = prefix ? join(directory, prefix) : directory;
    const scripts = facts.npmScripts.get(npmDirectory);
    if (!scripts) {
      report(
        "problem",
        `\`npm run ${match[2]}\`: Es gibt kein package.json ${inDirectory(npmDirectory)}.`,
        fix,
      );
    } else if (!scripts.has(match[2])) {
      report(
        "problem",
        `\`npm run ${match[2]}\`: Dieses Skript steht nicht im package.json ${
          inDirectory(npmDirectory)
        }.`,
        fix,
      );
    }
  }
  for (const match of command.matchAll(/\bdeno\s+task\s+([\w:.-]+)/g)) {
    const found = upward(facts.denoTasks, directory);
    if (!found) {
      report(
        "problem",
        `\`deno task ${match[1]}\`: Es gibt keine deno.json ${
          inDirectory(directory)
        } oder darüber.`,
        fix,
      );
    } else if (!found[1].has(match[1])) {
      report(
        "problem",
        `\`deno task ${match[1]}\`: Dieser Task steht nicht in ${found[0]}/deno.json.`,
        fix,
      );
    }
  }
  for (const match of command.matchAll(/\b(uv|poetry|pdm|hatch)\s+run\s+(?:--\S+\s+)*([\w.-]+)/g)) {
    const name = match[2];
    if (PYTHON_TOOLS.has(name) || /^python\d/.test(name)) continue;
    const found = upward(facts.pythonScripts, directory);
    if (!found || !found[1].has(name)) {
      report(
        "check",
        `\`${match[1]} run ${name}\`: ${name} ist kein Skript in pyproject.toml.`,
        `Prüfen, ob ${name} ein installiertes Werkzeug ist; sonst ${fix.toLowerCase()}`,
      );
    }
  }
  for (
    const match of command.matchAll(/\bcargo\s+run\b[^\n]*?(?:--bin|-p|--package)\s+([\w-]+)/g)
  ) {
    if (!facts.cargoNames.has(match[1])) {
      report(
        "problem",
        `\`cargo run\`: Ein Paket oder Binary „${match[1]}“ gibt es in keiner Cargo.toml.`,
        fix,
      );
    }
  }
  const unverified = command.match(UNVERIFIED);
  if (unverified) {
    const tool = unverified[1].split(/\s+/)[0];
    report(
      "unchecked",
      `\`${
        command.trim().slice(0, 60)
      }\`: ${tool}-Befehle kann das Skript nicht gegen das Projekt prüfen.`,
      "Von Hand prüfen, ob der Befehl noch stimmt.",
    );
  }
}

/** Befehle, Variablen und Repo-Pfade in Code-Formatierung. */
function checkClaims(
  text: string,
  project: Project,
  facts: Facts,
  baseDirectory: string,
  add: (finding: Finding) => void,
): void {
  const cache = new Map<string, string>();
  const topLevel = new Set(project.files.map((path) => path.split("/")[0]));
  const localPrefix = baseDirectory === "." ? "" : `${baseDirectory}/`;
  const localTop = new Set(
    project.files.filter((path) => path.startsWith(localPrefix)).map((path) =>
      path.slice(localPrefix.length).split("/")[0]
    ),
  );
  // Gleiche Meldungen zusammenfassen: ein Befund mit allen Zeilen.
  const byMessage = new Map<string, Finding>();
  const once = (line: number, level: Finding["level"], message: string, advice: string) => {
    const known = byMessage.get(message);
    if (known) {
      if (!known.lines.includes(line)) known.lines.push(line);
      return;
    }
    const finding = { lines: [line], level, message, advice };
    byMessage.set(message, finding);
    add(finding);
  };
  let block = -2;
  let directory: string | undefined = baseDirectory;
  for (const [line, snippet, snippetBlock] of codeSnippets(text)) {
    if (snippetBlock !== block || snippetBlock < 0) {
      block = snippetBlock;
      directory = baseDirectory;
    }
    for (const part of snippet.split(/&&|\|\||;/)) {
      const cd = part.match(/^\s*cd\s+(\S+)\s*$/);
      if (cd) {
        // ~, $VAR, absolute Pfade und `cd -` lassen sich nicht auflösen.
        directory = directory && !/^[~$\/-]/.test(cd[1]) ? join(directory, cd[1]) : undefined;
        continue;
      }
      if (!directory) {
        if (/(?<![\w./-])(make|npm|deno|uv|poetry|cargo)\s/.test(part)) {
          once(
            line,
            "unchecked",
            `\`${
              part.trim().slice(0, 60)
            }\`: Der Befehl läuft nach einem \`cd\` in ein Verzeichnis, ` +
              "das das Skript nicht auflösen kann.",
            "Von Hand prüfen, ob der Befehl noch stimmt.",
          );
        }
        continue;
      }
      checkCommand(
        part,
        directory,
        facts,
        (level, message, advice) => once(line, level, message, advice),
      );
    }
    for (const match of snippet.matchAll(/\b([A-Z][A-Z0-9]*_[A-Z0-9_]+)\b/g)) {
      const name = match[1];
      // `NAME_*` steht für eine Gruppe von Variablen mit diesem Präfix.
      const prefix = name.endsWith("_") && snippet[match.index! + name.length] === "*";
      if (prefix) {
        const known = [...facts.variables.keys()].some((variable) =>
          variable.startsWith(name) && variable.length > name.length
        );
        if (known || mentionedOutsideDocs(name, project, cache, true)) continue;
        once(
          line,
          "check",
          `\`${name}*\`: Keine Variable mit diesem Präfix kommt in einer versionierten Projektdatei vor.`,
          "Prüfen, ob die Gruppe aus einer eingebundenen Bibliothek stammt; sonst ist sie veraltet und gehört raus.",
        );
        continue;
      }
      if (facts.variables.has(name) || mentionedOutsideDocs(name, project, cache)) continue;
      once(
        line,
        "check",
        `\`${name}\`: Diese Variable kommt in keiner versionierten Projektdatei vor.`,
        "Prüfen, ob sie aus einer eingebundenen Bibliothek stammt; sonst ist sie veraltet und gehört raus.",
      );
    }
    // Repo-Pfade dürfen relativ zum Ort des Dokuments oder zur Wurzel stehen.
    const pathLike = snippet.trim();
    const inRepo = pathLike.startsWith("./") || topLevel.has(pathLike.split("/")[0]) ||
      localTop.has(pathLike.split("/")[0]);
    if (inRepo && /^(\.\/)?[\w.-]+(\/[\w.-]+)*\/?$/.test(pathLike) && pathLike.includes("/")) {
      const found = [join(baseDirectory, pathLike), normalize(pathLike)].some((path) =>
        exists(`${project.root}/${path}`)
      );
      if (!found) {
        once(
          line,
          "problem",
          `\`${pathLike}\`: Diesen Pfad gibt es im Repository nicht.`,
          "Pfad korrigieren oder entfernen.",
        );
      }
    }
  }
}

/**
 * Projektregeln aus der Config. Grenzwerte gelten nur, wenn das Projekt sie
 * setzt; das Skript bringt keine eigenen mit.
 */
export interface Rules {
  forbidden: Forbidden[];
  /** Höchstzahl farbiger Hinweisboxen (`> [!WARNING]` usw.) je Dokument. */
  maxAlerts?: number;
  /** Variablen, die als bekannt gelten, obwohl keine versionierte Datei sie nennt. */
  knownVariables?: string[];
  /** Make-Targets, die als vorhanden gelten, etwa aus einer nicht versionierten Bibliothek. */
  knownMakeTargets?: string[];
  /** Nur Links, Bilder und Anker prüfen (interne Doku). */
  linksOnly?: boolean;
  verbose: boolean;
}

/** Gleiche Befunde an mehreren Stellen zu einem Befund mit allen Zeilen zusammenfassen. */
function mergeFindings(findings: Finding[]): Finding[] {
  const merged = new Map<string, Finding>();
  for (const finding of findings) {
    const known = merged.get(`${finding.level}:${finding.message}`);
    if (known) known.lines.push(...finding.lines.filter((line) => !known.lines.includes(line)));
    else merged.set(`${finding.level}:${finding.message}`, finding);
  }
  return [...merged.values()].sort((a, b) => (a.lines[0] ?? 0) - (b.lines[0] ?? 0));
}

/**
 * Prüft ein Dokument. `placement` ist sein Ort im Repo (für einen Entwurf an
 * anderer Stelle der spätere Ort): Links gelten relativ zu diesem Ort,
 * eingehende Anker für genau diese Datei.
 */
export function checkDocument(
  path: string,
  project: Project,
  placement: string,
  rules: Rules = { forbidden: [], verbose: false },
): Finding[] {
  const { forbidden, verbose } = rules;
  const findings: Finding[] = [];
  const add = (finding: Finding) => findings.push(finding);
  const text = readText(path);
  const lines = text.split("\n");
  const prose = proseLines(text);
  const target = normalize(placement);
  const home = directoryOf(target);
  const isReadme = /^readme\.mdx?$/i.test(baseName(target));

  const slugs = new Set<string>();
  for (const [, content] of prose) {
    const match = content.match(/^#{1,6}\s+(.*)$/);
    if (!match) continue;
    const slug = slugify(match[1]);
    let unique = slug;
    for (let index = 1; slugs.has(unique); index++) unique = `${slug}-${index}`;
    slugs.add(unique);
  }
  for (const match of text.matchAll(/<a\s+(?:name|id)="([^"]+)"/g)) slugs.add(match[1]);

  lines.forEach((content, index) => {
    for (const match of content.matchAll(LINK)) {
      const link = match[1] ?? match[2] ?? match[3] ?? match[4];
      if (/^(https?:|mailto:|data:)/.test(link)) continue;
      const [pathPart, rawAnchor] = link.split("#");
      const anchor = rawAnchor && safeDecode(rawAnchor);
      // Absolute Pfade zeigen aus dem Repo heraus und gelten, wie sie dastehen.
      const linked = pathPart.startsWith("/")
        ? safeDecode(pathPart)
        : `${project.root}/${join(home, safeDecode(pathPart))}`;
      if (!pathPart) {
        if (anchor && !slugs.has(anchor)) {
          add({
            lines: [index + 1],
            level: "problem",
            message: `Link auf #${anchor}: Im Dokument gibt es keine Überschrift dazu.`,
            advice: "Link an die Überschrift anpassen oder die Überschrift wiederherstellen.",
          });
        }
      } else if (!exists(linked)) {
        add({
          lines: [index + 1],
          level: "problem",
          message: `${
            /^(!|<img|<source)/.test(match[0]) ? "Bild" : "Link"
          } auf ${link}: Die Datei gibt es nicht.`,
          advice: "Pfad korrigieren, Datei anlegen oder Link entfernen.",
        });
      }
    }
  });

  for (const [anchor, sources] of [...inboundAnchors(project, target)].sort()) {
    if (!slugs.has(anchor)) {
      add({
        lines: [],
        level: "problem",
        message: `Überschrift für #${anchor} fehlt, obwohl ${
          [...sources].sort().slice(0, 3).join(", ")
        } darauf verlinkt.`,
        advice: "Überschrift wiederherstellen oder den Link in der anderen Datei anpassen.",
      });
    }
  }

  if (rules.linksOnly) return mergeFindings(findings);

  // Variablen aus der Config gelten wie solche aus versionierten Dateien.
  const facts = collectFacts(project);
  for (const name of rules.knownVariables ?? []) {
    if (!facts.variables.has(name)) facts.variables.set(name, new Set());
    facts.variables.get(name)!.add("Config");
  }
  for (const target of rules.knownMakeTargets ?? []) facts.knownMakeTargets.add(target);
  // Ein README eines Unterprojekts beschreibt sein Verzeichnis, andere
  // Dokumente (z. B. docs/development.md) beschreiben das Projekt von der Wurzel aus.
  checkClaims(text, project, facts, isReadme ? home : ".", add);

  // Grenze für Hinweisboxen nur, wenn die Projekt-Config eine setzt.
  if (rules.maxAlerts !== undefined) {
    const alerts = [...text.matchAll(ALERT)].map((match) => ({
      line: text.slice(0, match.index).split("\n").length,
      kind: `[!${match[1]}]`,
    }));
    if (alerts.length > rules.maxAlerts) {
      add({
        lines: alerts.map((alert) => alert.line),
        level: "check",
        message: `${alerts.length} farbige Hinweisboxen (${
          alerts.map((alert) => alert.kind).join(", ")
        }); die Config erlaubt höchstens ${rules.maxAlerts} (MAX_ALERTS).`,
        advice: "Nur die wirklich wichtigen behalten oder MAX_ALERTS in der Config anpassen.",
      });
    }
  }

  for (const { term, reason, pattern } of forbidden) {
    // Jeder verschiedene Treffer einzeln, auch mehrere in derselben Zeile.
    const global = pattern
      ? new RegExp(pattern.source, `${pattern.flags.replace("g", "")}g`)
      : undefined;
    const hits = new Map<string, number[]>();
    lines.forEach((content, index) => {
      const found = global
        ? [...content.matchAll(global)].map((match) => match[0]).filter(Boolean)
        : content.includes(term)
        ? [term]
        : [];
      for (const hit of new Set(found)) {
        const hitLines = hits.get(hit) ?? [];
        if (!hitLines.includes(index + 1)) hits.set(hit, [...hitLines, index + 1]);
      }
    });
    for (const [hit, hitLines] of hits) {
      add({
        lines: hitLines,
        level: "problem",
        message: `Verbotener Text „${hit}“${pattern ? ` (Muster ${term})` : ""}${
          reason ? `. Grund: ${reason}` : ""
        }.`,
        advice: "Stelle umformulieren; laut Projekt-Config gehört der Text nicht in diese Doku.",
      });
    }
  }

  lines.forEach((content, index) => {
    if (/\b(TODO|FIXME|TBD|lorem ipsum)\b|<your[ -]|\[insert /i.test(content)) {
      add({
        lines: [index + 1],
        level: "problem",
        message: `Platzhalter: „${content.trim().slice(0, 70)}“.`,
        advice: "Ausfüllen oder entfernen.",
      });
    }
  });

  if (verbose) {
    for (const [line, content] of prose) {
      for (const match of content.matchAll(COUNT)) {
        if (!UNIT.test(match[0])) {
          add({
            lines: [line],
            level: "info",
            message: `Zahlenangabe „${match[0]}“.`,
            advice: "Gegen die Quelle prüfen; Zahlen veralten leicht.",
          });
        }
      }
    }
    for (const url of [...new Set(text.match(/https?:\/\/[^\s)"'>`]+/g) ?? [])].sort()) {
      add({
        lines: [],
        level: "info",
        message: `Externe URL ${url}.`,
        advice: "Prüfen, ob sie noch erreichbar ist.",
      });
    }
  }

  return mergeFindings(findings);
}

/**
 * Markdown-Dateien eines Ordners (relativ zur Wurzel, "" ist die Wurzel),
 * ohne Symlinks und sensible Dateien.
 */
function markdownFiles(root: string, directory: string): string[] {
  const result: string[] = [];
  for (const entry of Deno.readDirSync(`${root}/${directory}`)) {
    const path = directory ? `${directory}/${entry.name}` : entry.name;
    if (entry.isSymlink || isSensitive(path)) continue;
    if (entry.isDirectory && !SKIP_DIRS.has(entry.name)) result.push(...markdownFiles(root, path));
    else if (entry.isFile && DOC_SUFFIXES.has(suffix(entry.name))) result.push(path);
  }
  return result.sort();
}

/**
 * Markdown-Dateien, die Ordner und Muster treffen dürfen: versionierte und
 * neue, aber keine von git ignorierten (erzeugte Vorschauen, lokale Notizen).
 * Ohne git alle Markdown-Dateien auf der Platte.
 */
function candidateDocuments(root: string): string[] {
  const listed = git(root, "ls-files", "--cached", "--others", "--exclude-standard");
  if (!listed) return markdownFiles(root, "");
  return [...new Set(listed.split("\n"))]
    .filter((path) =>
      DOC_SUFFIXES.has(suffix(path)) && !isSensitive(path) &&
      !path.split("/").some((part) => SKIP_DIRS.has(part)) && exists(`${root}/${path}`)
    )
    .sort();
}

/** Enthält der Pfad ein Glob-Muster (`*`, `**`, `?`)? */
function isGlob(path: string): boolean {
  return /[*?]/.test(path);
}

/**
 * Dateien, Ordner und Glob-Muster (relativ zur Wurzel) zu einer Liste von
 * Dokumenten, ohne ausgeschlossene Pfade. Ein Muster trifft Markdown-Dateien
 * auf der Platte; ohne Treffer gilt es wie ein fehlender Pfad. Ein
 * Ausschluss ist ein Pfad (Datei oder Ordner samt Inhalt) oder ein Muster,
 * das die Datei oder einen ihrer Ordner trifft.
 */
export function expandDocuments(
  root: string,
  inputs: string[],
  excludes: string[],
): { documents: string[]; missing: Array<{ input: string; reason: string }> } {
  const excluded = excludes.map((entry) => normalize(entry));
  const isExcluded = (path: string) =>
    excluded.some((entry) => {
      if (!isGlob(entry)) return path === entry || path.startsWith(`${entry}/`);
      const matcher = globToRegExp(entry);
      const parts = path.split("/");
      return parts.some((_, index) => matcher.test(parts.slice(0, index + 1).join("/")));
    });
  const documents: string[] = [];
  const missing: Array<{ input: string; reason: string }> = [];
  let candidates: string[] | undefined;
  const add = (found: string[]) => {
    for (const document of found) {
      if (!isExcluded(document) && !documents.includes(document)) documents.push(document);
    }
  };
  for (const input of inputs) {
    const path = normalize(input);
    if (isGlob(path)) {
      candidates ??= candidateDocuments(root);
      const matcher = globToRegExp(path);
      const found = candidates.filter((document) => matcher.test(document));
      if (!found.length) missing.push({ input, reason: "Muster trifft keine Markdown-Datei" });
      add(found);
      continue;
    }
    let info: Deno.FileInfo;
    try {
      info = Deno.statSync(`${root}/${path}`);
    } catch {
      missing.push({ input, reason: "Datei oder Ordner fehlt" });
      continue;
    }
    if (info.isDirectory) {
      candidates ??= candidateDocuments(root);
      add(candidates.filter((document) => path === "" || document.startsWith(`${path}/`)));
    } else if (!isSensitive(path)) add([path]);
  }
  return { documents, missing };
}

// ------------------------------------------------------------ Pflichtdateien

/** Eine Pflichtdatei aus der Config: Name, Pfad oder Muster, mit optionalem Grund. */
export interface Required {
  entry: string;
  reason: string;
  matcher: RegExp;
}

/** Ergebnis einer Pflichtdatei: gültige Treffer oder warum es keinen gibt. */
export interface RequiredResult {
  required: Required;
  found: string[];
  /** Gesetzt, wenn kein gültiger Treffer existiert. */
  failure?: string;
}

/**
 * Glob als regulärer Ausdruck: `**` beliebig viele Ordner, `*` beliebige
 * Zeichen ohne `/`, `?` ein Zeichen ohne `/`.
 */
function globToRegExp(glob: string): RegExp {
  let pattern = "";
  for (let index = 0; index < glob.length; index++) {
    const char = glob[index];
    if (char === "*" && glob[index + 1] === "*") {
      const slash = glob[index + 2] === "/";
      pattern += slash ? "(?:.*/)?" : ".*";
      index += slash ? 2 : 1;
    } else if (char === "*") pattern += "[^/]*";
    else if (char === "?") pattern += "[^/]";
    else pattern += char.replace(/[.+^${}()|[\]\\]/g, "\\$&");
  }
  return new RegExp(`^${pattern}$`);
}

/**
 * Liest einen Config-Eintrag `NAME|PFAD|MUSTER[|GRUND]`. Ohne `/` gilt der
 * Eintrag für den Dateinamen an beliebiger Stelle im Projekt, mit `/` für den
 * Pfad ab dem Projekt-Root; `./README.md` meint also nur das README im Root.
 */
export function parseRequired(entry: string): Required | string {
  const [raw, ...reason] = entry.split("|");
  const path = raw.trim().replace(/^\.\//, "");
  if (!path) return `leere Pflichtdatei: ${entry}`;
  const anywhere = !raw.trim().includes("/");
  const glob = globToRegExp(path);
  return {
    entry: raw.trim(),
    reason: reason.join("|").trim(),
    matcher: anywhere ? new RegExp(glob.source.replace(/^\^/, "(?:^|/)")) : glob,
  };
}

/**
 * Warum eine vorhandene Datei nicht als Pflichtdatei zählt: leer, oder als
 * Markdown ohne Überschrift. `undefined` heißt gültig.
 */
function invalidReason(project: Project, path: string): string | undefined {
  const text = readText(`${project.root}/${path}`);
  if (!text.trim()) return "ist leer";
  if (
    DOC_SUFFIXES.has(suffix(path)) &&
    !proseLines(text).some(([, line]) => /^#{1,6}\s+\S/.test(line))
  ) {
    return "hat keine Überschrift (z. B. „# Titel“)";
  }
  return undefined;
}

/**
 * Prüft Pflichtdateien gegen die versionierten Dateien des Projekts. Eine
 * Datei, die nur auf der Platte liegt, zählt nicht: Im Repository fehlt sie.
 */
export function checkRequired(project: Project, required: Required[]): RequiredResult[] {
  return required.map((item) => {
    const matches = project.files.filter((path) => item.matcher.test(path));
    if (!matches.length) {
      return {
        required: item,
        found: [],
        failure: "fehlt im Repository (nicht versioniert oder nicht vorhanden)",
      };
    }
    const valid = matches.filter((path) => !invalidReason(project, path));
    if (valid.length) return { required: item, found: valid };
    return {
      required: item,
      found: [],
      failure: `${matches[0]} ${invalidReason(project, matches[0])}`,
    };
  });
}

/** Eine Umgebungsvariable, die der Code liest, und wo die Doku sie nennt. */
export interface CodeVariableResult {
  name: string;
  /** Codedateien, die sie lesen. */
  readIn: string[];
  /** Dokumente, die sie nennen. */
  documentedIn: string[];
  /** Grund aus INTERNAL_VARIABLES, wenn sie bewusst nicht dokumentiert wird. */
  internal?: string;
}

/**
 * Umgebungsvariablen, die der Code in den Einträgen (Datei, Ordner oder
 * Muster; nur versionierte Dateien ohne Tests) liest, mit den Dokumenten, die
 * sie nennen. `staleInternal` sind Einträge aus INTERNAL_VARIABLES, die der
 * Code nicht mehr liest; `missing` Einträge ohne Codedatei.
 */
export function checkCodeVariables(
  project: Project,
  entries: string[],
  internal: Array<{ name: string; reason: string }>,
  documents: string[],
): { results: CodeVariableResult[]; staleInternal: string[]; missing: string[] } {
  const code = project.files.filter((path) =>
    (CODE_SUFFIXES.has(suffix(path)) || baseName(path).startsWith("Dockerfile")) &&
    !isTestPath(path)
  );
  const readIn = new Map<string, Set<string>>();
  const missing: string[] = [];
  for (const entry of entries) {
    const wanted = normalize(entry);
    const matcher = isGlob(wanted) ? globToRegExp(wanted) : undefined;
    const found = code.filter((path) =>
      matcher ? matcher.test(path) : path === wanted || path.startsWith(`${wanted}/`)
    );
    if (!found.length) missing.push(entry);
    for (const path of found) {
      const text = readText(`${project.root}/${path}`);
      for (const pattern of ENV_READS) {
        for (const match of text.matchAll(pattern)) {
          // Eine Zuweisung (os.environ["X"] = …) setzt die Variable für
          // gestartete Prozesse, liest sie aber nicht.
          const end = match.index! + match[0].length;
          if (/^['"]?\]?\s*=(?!=)/.test(text.slice(end, end + 8))) continue;
          if (!readIn.has(match[1])) readIn.set(match[1], new Set());
          readIn.get(match[1])!.add(path);
        }
      }
      for (const name of settingsVariables(path, text)) {
        if (!readIn.has(name)) readIn.set(name, new Set());
        readIn.get(name)!.add(path);
      }
    }
  }
  const texts = documents.map((path) => [path, readText(`${project.root}/${path}`)] as const);
  const results = [...readIn.keys()].sort().map((name) => {
    const word = new RegExp(`(^|[^A-Za-z0-9_])${name}([^A-Za-z0-9_]|$)`);
    return {
      name,
      readIn: [...readIn.get(name)!].sort(),
      documentedIn: texts.filter(([, text]) => word.test(text)).map(([path]) => path),
      internal: internal.find((item) => item.name === name)?.reason,
    };
  });
  const staleInternal = internal.map((item) => item.name).filter((name) => !readIn.has(name));
  return { results, staleInternal, missing };
}

// ------------------------------------------------------------ Änderungen

/**
 * Ein Kandidat für den Doku-Abgleich: ein Bezeichner, den eine Änderung im
 * Code betrifft, und die Doku-Stellen, die ihn nennen. Ob die Doku angepasst
 * werden muss, entscheidet ein Mensch oder Agent; das Skript findet nur die
 * Stellen.
 */
export interface ChangeCandidate {
  kind: "variable" | "make-target" | "npm-script" | "ui-text" | "path" | "feat";
  name: string;
  /** Geänderte Codedateien, in denen der Bezeichner vorkommt (bei feat: Commit). */
  sources: string[];
  /**
   * Doku-Stellen im Ausgangsstand; `changed`, wenn die Änderung die Zeile
   * oder ihre Umgebung (±3 Zeilen) selbst angepasst hat.
   */
  hits: Array<{ file: string; line: number; changed: boolean }>;
  /** Dokumente mit Treffern, die die Änderung selbst mitgeändert hat. */
  changedDocs: string[];
  status: "covered" | "open" | "no-doc";
}

export interface ChangeReport {
  base: string;
  head: string;
  codeFiles: string[];
  changedDocs: string[];
  candidates: ChangeCandidate[];
}

/** Textstellen, die beim Vergleich nicht als UI-Text gelten. */
const UI_TEXT_MIN = 4;

/**
 * Trifft ein Eintrag wie in DOCS oder EXCLUDE den Pfad? Datei, Ordner samt
 * Inhalt oder Muster; ein Muster darf auch einen Ordner treffen.
 */
function matchesPath(path: string, entry: string): boolean {
  const wanted = normalize(entry);
  if (wanted === "" || wanted === ".") return true;
  if (isGlob(wanted)) {
    const matcher = globToRegExp(wanted);
    const parts = path.split("/");
    return parts.some((_, index) => matcher.test(parts.slice(0, index + 1).join("/")));
  }
  return path === wanted || path.startsWith(`${wanted}/`);
}

/** Datei- und Musterauswahl wie bei DOCS, angewandt auf eine Dateiliste. */
function selectPaths(paths: string[], inputs: string[], excludes: string[]): string[] {
  return paths.filter((path) =>
    inputs.some((entry) => matchesPath(path, entry)) &&
    !excludes.some((entry) => matchesPath(path, entry))
  );
}

/** Geänderte Zeilen je Datei aus `git diff -U0`, getrennt nach entfernt und neu. */
function diffLines(
  root: string,
  base: string,
  head: string,
  files: string[],
): Map<string, { removed: string[]; added: string[] }> {
  const result = new Map<string, { removed: string[]; added: string[] }>();
  if (!files.length) return result;
  const diff = git(root, "diff", "-U0", "--no-color", "--no-ext-diff", base, head, "--", ...files);
  let current: { removed: string[]; added: string[] } | undefined;
  for (const line of diff.split("\n")) {
    const header = line.match(/^diff --git a\/(.+) b\/(.+)$/);
    if (header) {
      current = { removed: [], added: [] };
      result.set(header[2], current);
    } else if (current && line.startsWith("-") && !line.startsWith("---")) {
      current.removed.push(line.slice(1));
    } else if (current && line.startsWith("+") && !line.startsWith("+++")) {
      current.added.push(line.slice(1));
    }
  }
  return result;
}

/** npm-Skripte einer package.json in einem Stand, leer ohne Datei. */
function npmScriptsAt(root: string, rev: string, path: string): Set<string> {
  try {
    return new Set(Object.keys(JSON.parse(git(root, "show", `${rev}:${path}`)).scripts ?? {}));
  } catch {
    return new Set();
  }
}

/**
 * Sucht Kandidaten für den Doku-Abgleich zwischen zwei Ständen. Gelesen wird
 * nur aus git (`base` und `head`), nicht aus dem Arbeitsbaum; so lässt sich
 * jeder frühere Merge genauso prüfen wie ein laufender Branch.
 *
 * Bezeichner aus geänderten Codezeilen: gelesene Umgebungsvariablen,
 * Make-Targets, npm-Skripte, alte Texte aus den UI-Katalogen (`uiCatalogs`),
 * Pfade geänderter Dateien und `feat`-Commits. Für jeden Bezeichner die
 * Stellen in den Dokumenten des Ausgangsstands, die ihn nennen.
 */
export function findChangeCandidates(
  root: string,
  base: string,
  head: string,
  docInputs: string[],
  excludes: string[],
  uiCatalogs: string[],
): ChangeReport {
  const changed = git(root, "diff", "--name-only", "--no-renames", base, head).split("\n")
    .filter(Boolean);
  const baseFiles = git(root, "ls-tree", "-r", "--name-only", base).split("\n").filter(Boolean);
  const headFiles = git(root, "ls-tree", "-r", "--name-only", head).split("\n").filter(Boolean);
  const isDoc = (path: string) => DOC_SUFFIXES.has(suffix(path));
  const docsAtBase = selectPaths(baseFiles.filter(isDoc), docInputs, excludes)
    .filter((path) => !isSensitive(path));
  const docsAtHead = selectPaths(headFiles.filter(isDoc), docInputs, excludes);
  const docSet = new Set([...docsAtBase, ...docsAtHead]);
  const changedDocs = changed.filter((path) => docSet.has(path));
  const codeFiles = changed.filter((path) =>
    !isDoc(path) && !isTestPath(path) && !isSensitive(path) &&
    !path.split("/").some((part) => SKIP_DIRS.has(part))
  );
  const catalogs = new Set(uiCatalogs.length ? selectPaths(codeFiles, uiCatalogs, []) : []);

  // Bezeichner sammeln: Art und Name → Quellen.
  const found = new Map<
    string,
    { kind: ChangeCandidate["kind"]; name: string; sources: Set<string> }
  >();
  const note = (kind: ChangeCandidate["kind"], name: string, source: string) => {
    const key = `${kind}:${name}`;
    if (!found.has(key)) found.set(key, { kind, name, sources: new Set() });
    found.get(key)!.sources.add(source);
  };
  const lines = diffLines(root, base, head, codeFiles);
  for (const path of codeFiles) {
    note("path", path, path);
    const { removed, added } = lines.get(path) ?? { removed: [], added: [] };
    const changedText = [...removed, ...added].join("\n");
    for (const pattern of ENV_READS) {
      for (const match of changedText.matchAll(pattern)) note("variable", match[1], path);
    }
    const name = baseName(path);
    if (["Makefile", "makefile", "GNUmakefile"].includes(name) || suffix(path) === ".mk") {
      for (const line of [...removed, ...added]) {
        const target = line.match(/^([A-Za-z0-9][\w.-]*)\s*:(?!=)/);
        if (target && !target[1].startsWith(".")) note("make-target", target[1], path);
      }
    }
    if (name === "package.json") {
      const scripts = new Set([
        ...npmScriptsAt(root, base, path),
        ...npmScriptsAt(root, head, path),
      ]);
      for (const line of [...removed, ...added]) {
        const key = line.match(/^\s*"([^"]+)"\s*:/);
        if (key && scripts.has(key[1])) note("npm-script", key[1], path);
      }
    }
    if (catalogs.has(path)) {
      // Alter Wortlaut eines geänderten oder entfernten Textes: Steht er in
      // der Doku, beschreibt sie die Oberfläche womöglich nicht mehr richtig.
      const after = git(root, "show", `${head}:${path}`);
      for (const line of removed) {
        for (const match of line.matchAll(/(['"`])((?:(?!\1)[^\\]|\\.)+)\1/g)) {
          const text = match[2];
          if (text.length >= UI_TEXT_MIN && /\p{L}/u.test(text) && !after.includes(text)) {
            note("ui-text", text, path);
          }
        }
      }
    }
  }
  for (const line of git(root, "log", "--format=%h%x09%s", `${base}..${head}`).split("\n")) {
    const [hash, subject] = line.split("\t");
    if (subject && /^feat(\(.*\))?!?:/.test(subject)) note("feat", subject, hash);
  }

  // Geänderte Zeilenbereiche je Dokument im Ausgangsstand (aus den Hunk-Köpfen).
  const docRanges = new Map<string, Array<[number, number]>>();
  if (changedDocs.length) {
    const diff = git(
      root,
      "diff",
      "-U0",
      "--no-color",
      "--no-ext-diff",
      base,
      head,
      "--",
      ...changedDocs,
    );
    let file = "";
    for (const line of diff.split("\n")) {
      const header = line.match(/^diff --git a\/(.+) b\/(.+)$/);
      if (header) file = header[1];
      const hunk = line.match(/^@@ -(\d+)(?:,(\d+))? /);
      if (hunk && file) {
        const start = Number(hunk[1]);
        const length = hunk[2] === undefined ? 1 : Number(hunk[2]);
        if (!docRanges.has(file)) docRanges.set(file, []);
        docRanges.get(file)!.push([start, start + Math.max(length, 1) - 1]);
      }
    }
  }
  const NEAR = 3;
  const touchedLine = (file: string, line: number) =>
    (docRanges.get(file) ?? []).some(([from, to]) => line >= from - NEAR && line <= to + NEAR);

  // Doku-Stellen im Ausgangsstand je Bezeichner.
  const docTexts = docsAtBase.map((path) =>
    [path, git(root, "show", `${base}:${path}`).split("\n")] as const
  );
  const escape = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const candidates: ChangeCandidate[] = [...found.values()].map(({ kind, name, sources }) => {
    const hits: Array<{ file: string; line: number; changed: boolean }> = [];
    if (kind !== "feat") {
      const pattern = kind === "ui-text" || kind === "path"
        ? new RegExp(escape(name))
        : kind === "make-target"
        ? new RegExp(`\\bmake\\s+(?:-\\S+\\s+)*${escape(name)}(?![\\w.-])`)
        : kind === "npm-script"
        ? new RegExp(`\\brun\\s+${escape(name)}(?![\\w:.-])|\`${escape(name)}\``)
        : new RegExp(`(^|[^A-Za-z0-9_])${escape(name)}([^A-Za-z0-9_]|$)`);
      for (const [file, text] of docTexts) {
        text.forEach((content, index) => {
          if (pattern.test(content)) {
            hits.push({ file, line: index + 1, changed: touchedLine(file, index + 1) });
          }
        });
      }
    }
    const touched = [...new Set(hits.filter((hit) => hit.changed).map((hit) => hit.file))];
    return {
      kind,
      name,
      sources: [...sources].sort(),
      hits,
      changedDocs: touched,
      status: !hits.length ? "no-doc" : touched.length ? "covered" : "open",
    };
  });
  // Pfade ohne Doku-Stelle sind kein Kandidat: Fast jede Änderung betrifft Dateien.
  return {
    base,
    head,
    codeFiles,
    changedDocs,
    candidates: candidates.filter((candidate) =>
      candidate.kind !== "path" || candidate.hits.length > 0
    ),
  };
}

const KIND_LABELS: Record<ChangeCandidate["kind"], string> = {
  "variable": "Variable",
  "make-target": "Make-Target",
  "npm-script": "npm-Skript",
  "ui-text": "UI-Text",
  "path": "Pfad",
  "feat": "Feature-Commit",
};

/** Gibt den Bericht für Menschen aus. */
function printChangeReport(report: ChangeReport, theme: Theme) {
  const paint: Paint = (role, text) => theme.style(text, role);
  console.log(
    theme.heading(`Doku-Abgleich ${report.base}..${report.head}`) +
      `: ${count(report.codeFiles.length, "Codedatei", "Codedateien")} geändert, ` +
      `${count(report.changedDocs.length, "Dokument", "Dokumente")} geändert` +
      (report.changedDocs.length ? ` (${report.changedDocs.join(", ")})` : ""),
  );
  const order: ChangeCandidate["status"][] = ["open", "no-doc", "covered"];
  const titles = {
    "open": "Offen: Die Doku nennt den Bezeichner, keine dieser Stellen wurde mitgeändert",
    "no-doc": "Ohne Doku-Stelle: Kein Dokument nennt den Bezeichner",
    "covered": "Mitgeändert: Mindestens eine Stelle (±3 Zeilen) wurde in dieser Änderung angepasst",
  };
  for (const status of order) {
    const group = report.candidates.filter((candidate) => candidate.status === status);
    if (!group.length) continue;
    console.log(theme.heading(titles[status]));
    for (const candidate of group) {
      const where = candidate.hits.slice(0, 4).map((hit) =>
        `${hit.file}:${hit.line}${hit.changed ? " (geändert)" : ""}`
      ).join(", ") +
        (candidate.hits.length > 4 ? ` (+${candidate.hits.length - 4})` : "");
      console.log(
        `${theme.values.THEME_INDENT_GROUP}${
          paint(status === "open" ? "WARNING" : "DESC", KIND_LABELS[candidate.kind].padEnd(14))
        } ${candidate.name.slice(0, 70)}` +
          `  ← ${candidate.sources.slice(0, 2).join(", ")}`,
      );
      if (where) {
        console.log(
          paint("HINT", `${theme.values.THEME_INDENT_GROUP}${" ".repeat(14)} Doku: ${where}`),
        );
      }
    }
  }
  const of = (status: ChangeCandidate["status"]) =>
    report.candidates.filter((candidate) => candidate.status === status).length;
  console.log(
    `\nErgebnis: ${count(report.candidates.length, "Kandidat", "Kandidaten")} · ` +
      `${of("open")} offen · ${of("no-doc")} ohne Doku-Stelle · ${of("covered")} mitgeändert`,
  );
  console.log(
    "Kandidaten sind keine Fehler: Ob die Doku angepasst werden muss, entscheidet, wer die Änderung kennt.",
  );
}

const IMAGE_SUFFIXES = new Set([".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg"]);
const DAY_MS = 24 * 60 * 60 * 1000;

/** Letzte Änderung eines Pfads nach git. */
export interface Change {
  /** Millisekunden seit 1970; bei uncommitteten Änderungen der Prüfzeitpunkt. */
  time: number;
  /** Uncommittet, gestagt oder neu: zählt als „jetzt“. */
  pending: boolean;
  /** Letzter Commit, der den Pfad ändert; fehlt bei uncommitteten Änderungen. */
  commit?: string;
}

/** Zerlegt eine Pfadangabe mit Kommas in einzelne Pfade oder Muster. */
function splitPaths(spec: string): string[] {
  return spec.split(",")
    .map((path) => path.trim().replace(/^\.\//, "").replace(/\/+$/, ""))
    .filter(Boolean);
}

/** Pfad oder Muster als git-Pfadangabe; Muster wie in `.gitignore`. */
function pathspec(path: string): string {
  return isGlob(path) ? `:(glob)${path}` : path;
}

/**
 * Wann sich Dateien, Ordner oder Muster (mit Komma getrennt) zuletzt geändert
 * haben. Uncommittete, gestagte und neue, nicht ignorierte Dateien gelten als
 * „jetzt“; sonst zählt die Commit-Zeit des letzten Commits, der einen der
 * Pfade ändert. Das Dateidatum taugt dafür nicht: Klon, Branchwechsel, Merge
 * und Stash setzen es neu. `undefined`, wenn keiner der Pfade da ist oder git
 * ihn nicht kennt.
 */
export function lastChange(root: string, spec: string, now = Date.now()): Change | undefined {
  const paths = splitPaths(spec);
  const specs = paths.map(pathspec);
  const present = paths.some((path, index) =>
    isGlob(path)
      ? git(root, "ls-files", "--cached", "--others", "--exclude-standard", "--", specs[index])
      : exists(`${root}/${path}`)
  );
  if (!present) return undefined;
  if (git(root, "status", "--porcelain", "--untracked-files=all", "--", ...specs)) {
    return { time: now, pending: true };
  }
  const [seconds, commit] = git(root, "log", "-1", "--format=%ct %H", "--", ...specs).split(" ");
  return Number(seconds) ? { time: Number(seconds) * 1000, pending: false, commit } : undefined;
}

/** Kalendertag einer Änderung oder „uncommittet“. */
function changeLabel(change: Change): string {
  return change.pending ? "uncommittet" : new Date(change.time).toISOString().slice(0, 10);
}

/** Datei mit den Quittungen, im Projekt-Root und versioniert. */
export const ACK_FILE = ".docs-check.ack";

/**
 * Quittung: Die abhängige Datei wurde nach einer Änderung der Basis geprüft,
 * es war nichts zu tun. Sie gilt, solange der letzte Commit der Basis derselbe
 * ist.
 */
export interface Ack {
  dependent: string;
  base: string;
  commit: string;
  date: string;
}

/** Liest ACK_FILE (`abhängig|basis|commit|datum` je Zeile); fehlt sie, keine Quittungen. */
export function loadAcks(root: string): Ack[] {
  let text: string;
  try {
    text = Deno.readTextFileSync(`${root}/${ACK_FILE}`);
  } catch {
    return [];
  }
  return text.split("\n")
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith("#"))
    .map((line) => {
      const [dependent = "", base = "", commit = "", date = ""] = line.split("|")
        .map((part) => part.trim());
      return { dependent, base, commit, date };
    })
    .filter((ack) => ack.dependent && ack.base && ack.commit);
}

/** Ein Dokument oder Bild, das einer Basis bald nach deren Änderung folgen muss. */
export interface Dependency {
  /** Datei, Ordner oder Muster, mehrere mit Komma getrennt. */
  base: string;
  dependent: string;
  /**
   * Tage, die die abhängige Datei hinter der Basis liegen darf; 0: derselbe
   * Commit. Ohne Wert (Screenshots) gibt es keine Frist, nur einen Hinweis.
   */
  maxLagDays?: number;
  reason: string;
  /** Aus DEPENDS_HINT oder SCREENSHOTS: auch überfällig nur ein Hinweis. */
  hintOnly: boolean;
}

/**
 * Liest `BASIS|ABHÄNGIG|TAGE[|GRUND]`. Die Basis darf ein Ordner, ein Muster
 * oder eine Liste mit Komma sein, etwa die i18n-Kataloge eines Handbuchs.
 */
export function parseDependency(entry: string, hintOnly: boolean): Dependency | string {
  const [base, dependent, days, ...reason] = entry.split("|").map((part) => part.trim());
  if (!base || !dependent) return `Abhängigkeit braucht BASIS|ABHÄNGIG|TAGE: ${entry}`;
  const maxLagDays = Number(days);
  if (!days || !Number.isInteger(maxLagDays) || maxLagDays < 0) {
    return `Abhängigkeit braucht eine ganze Zahl von Tagen ab 0: ${entry}`;
  }
  return {
    base: splitPaths(base).join(","),
    dependent: splitPaths(dependent).join(","),
    maxLagDays,
    reason: reason.join("|"),
    hintOnly,
  };
}

/** Stand einer Abhängigkeit. */
export interface DependencyResult {
  dependency: Dependency;
  /** Pfad, den es nicht gibt oder den git nicht kennt. */
  missing?: string;
  base?: Change;
  dependent?: Change;
  /** Die Basis hat sich nach der abhängigen Datei geändert. */
  behind: boolean;
  /** Quittung für den aktuellen Stand der Basis. */
  acked?: Ack;
  /** Bis dahin muss die abhängige Datei nachgezogen sein. */
  due?: number;
  /** Frist überschritten; bei `maxLagDays` 0 sofort. */
  overdue: boolean;
}

/** Lässt sich quittieren: Basis committet und keine Pflicht zum selben Commit. */
function ackable(result: DependencyResult): boolean {
  return result.behind && !result.base!.pending && result.dependency.maxLagDays !== 0;
}

/**
 * Vergleicht je Abhängigkeit die letzten Änderungen laut git (lastChange).
 * Ändern sich beide im selben Commit oder sind beide uncommittet, ist die
 * abhängige Datei nachgezogen. Eine Quittung für den letzten Commit der Basis
 * hebt den Rückstand auf.
 */
export function checkDependencies(
  root: string,
  dependencies: Dependency[],
  acks: Ack[] = [],
  now = Date.now(),
): DependencyResult[] {
  return dependencies.map((dependency) => {
    const base = lastChange(root, dependency.base, now);
    const dependent = lastChange(root, dependency.dependent, now);
    if (!base || !dependent) {
      return {
        dependency,
        missing: base ? dependency.dependent : dependency.base,
        base,
        dependent,
        behind: false,
        overdue: false,
      };
    }
    const result: DependencyResult = {
      dependency,
      base,
      dependent,
      behind: base.time > dependent.time,
      overdue: false,
    };
    if (ackable(result)) {
      result.acked = acks.find((ack) =>
        ack.dependent === dependency.dependent && ack.base === dependency.base &&
        ack.commit === base.commit
      );
    }
    if (dependency.maxLagDays !== undefined) {
      result.due = base.time + dependency.maxLagDays * DAY_MS;
      result.overdue = result.behind && !result.acked && now >= result.due;
    }
    return result;
  });
}

/** Scheitert die Prüfung an dieser Abhängigkeit? */
export function dependencyProblem(result: DependencyResult): boolean {
  return result.missing !== undefined || (result.overdue && !result.dependency.hintOnly);
}

/** Offener Hinweis: Basis neuer, nicht quittiert, aber kein Problem. */
export function dependencyOpen(result: DependencyResult): boolean {
  return result.behind && !result.acked && !dependencyProblem(result);
}

/** Screenshots und der Code, den sie zeigen. */
export interface ScreenshotEntry {
  /** UI-Code: Datei, Ordner oder Muster, mehrere mit Komma getrennt. */
  base: string;
  /** Bilder: Datei, Ordner samt Unterordnern oder Muster. */
  images: string;
  reason: string;
}

/** Liest `UI-CODE|BILDER[|GRUND]`. */
export function parseScreenshot(entry: string): ScreenshotEntry | string {
  const [base, images, ...reason] = entry.split("|").map((part) => part.trim());
  if (!base || !images) {
    return `Screenshot-Eintrag braucht UI-CODE|BILDER[|GRUND]; das Alter wird mit dem Code ` +
      `verglichen, den die Bilder zeigen, nicht mit dem Tagesdatum: ${entry}`;
  }
  return { base: splitPaths(base).join(","), images: normalize(images), reason: reason.join("|") };
}

/** Bild aus SCREENSHOTS, das eine Ausnahme von der Altersprüfung ausnimmt. */
export interface UnagedScreenshot {
  path: string;
  entry: ScreenshotEntry;
}

/**
 * Je Bild, das ein Eintrag trifft, eine Abhängigkeit vom UI-Code ohne Frist:
 * Hat sich der Code nach dem Bild geändert, ist das ein Hinweis, bis das Bild
 * neu aufgenommen oder quittiert ist. Gesucht wird unter den Dateien, die git
 * nicht ignoriert. Einträge ohne Bild stehen in `missing`.
 *
 * Bilder, die eine Ausnahme (`excludes`, wie EXCLUDE) trifft, müssen nur da
 * sein; sie stehen in `unaged`. Eine Ausnahme, die kein Bild aus SCREENSHOTS
 * trifft, steht in `missingExcludes`, außer der Eintrag selbst fehlt schon.
 */
export function checkScreenshots(
  project: Project,
  entries: ScreenshotEntry[],
  excludes: string[] = [],
  acks: Ack[] = [],
  now = Date.now(),
): {
  results: DependencyResult[];
  missing: ScreenshotEntry[];
  unaged: UnagedScreenshot[];
  missingExcludes: string[];
} {
  const listed = git(project.root, "ls-files", "--cached", "--others", "--exclude-standard");
  const images = [...new Set(listed ? listed.split("\n") : project.files)]
    .filter((path) => IMAGE_SUFFIXES.has(suffix(path).toLowerCase()) && !isSensitive(path))
    .filter((path) => exists(`${project.root}/${path}`))
    .sort();
  const dependencies: Dependency[] = [];
  const missing: ScreenshotEntry[] = [];
  const unaged: UnagedScreenshot[] = [];
  const hit = new Set<string>();
  for (const entry of entries) {
    const matcher = isGlob(entry.images) ? globToRegExp(entry.images) : undefined;
    const found = images.filter((path) =>
      matcher ? matcher.test(path) : path === entry.images || path.startsWith(`${entry.images}/`)
    );
    if (!found.length) missing.push(entry);
    for (const path of found) {
      // Jede passende Ausnahme gilt als getroffen, auch wenn sich Einträge überlappen.
      const matching = excludes.filter((candidate) => matchesPath(path, candidate));
      if (matching.length) {
        matching.forEach((exclude) => hit.add(exclude));
        unaged.push({ path, entry });
        continue;
      }
      dependencies.push({
        base: entry.base,
        dependent: path,
        reason: entry.reason,
        hintOnly: true,
      });
    }
  }
  const missingExcludes = excludes.filter((exclude) =>
    !hit.has(exclude) && !missing.some((entry) => entry.images === normalize(exclude))
  );
  return {
    results: checkDependencies(project.root, dependencies, acks, now),
    missing,
    unaged,
    missingExcludes,
  };
}

/**
 * Quittiert offene Rückstände: schreibt je Paar den letzten Commit der Basis
 * in ACK_FILE und entfernt überholte Quittungen dieser Paare. `paths` leer:
 * alle. Frist 0 und uncommittete Basen lassen sich nicht quittieren.
 * Rückgabe: Exit-Code, 1 wenn etwas nicht quittiert werden konnte.
 */
export function acknowledge(
  root: string,
  results: DependencyResult[],
  paths: string[],
  existing: Ack[],
  theme: Theme,
  now = Date.now(),
): number {
  const wanted = paths.map(normalize);
  const matches = (path: string, dependent: string) =>
    dependent === path || dependent.startsWith(`${path}/`);
  const candidates = results.filter((result) =>
    result.behind && !result.acked && !result.missing &&
    (!wanted.length || wanted.some((path) => matches(path, result.dependency.dependent)))
  );
  const accepted = candidates.filter(ackable);
  const refused = candidates.filter((result) => !ackable(result));
  const unmatched = wanted.filter((path) =>
    !candidates.some((result) => matches(path, result.dependency.dependent))
  );
  const samePair = (ack: Ack, result: DependencyResult) =>
    ack.dependent === result.dependency.dependent && ack.base === result.dependency.base;

  if (accepted.length) {
    // Behalten: Quittungen fremder Paare und noch gültige; überholte fallen weg.
    const kept = existing.filter((ack) => {
      const result = results.find((candidate) => samePair(ack, candidate));
      return !result || (result.acked === ack && !accepted.includes(result));
    });
    const date = new Date(now).toISOString().slice(0, 10);
    const lines = [
      "# Quittungen von docs-check (docs-check.sh --ack): Die abhängige Datei wurde",
      "# nach einer Änderung der Basis geprüft, es war nichts zu tun. Eine Zeile gilt,",
      "# bis die Basis einen neueren Commit hat. Format: abhängig|basis|commit|datum",
      ...kept.map((ack) => `${ack.dependent}|${ack.base}|${ack.commit}|${ack.date}`),
      ...accepted.map((result) =>
        `${result.dependency.dependent}|${result.dependency.base}|${result.base!.commit}|${date}`
      ),
    ];
    Deno.writeTextFileSync(`${root}/${ACK_FILE}`, `${lines.join("\n")}\n`);
  }
  // Zeilen im Theme wie die Prüfausgabe; Namen bündig über alle drei Gruppen.
  const width = Math.max(
    0,
    ...[...accepted, ...refused].map((result) => result.dependency.dependent.length),
    ...unmatched.map((path) => path.length),
  );
  for (const result of accepted) {
    const stand = `quittiert für Stand ${result.base!.commit!.slice(0, 7)}`;
    const detail = `${stand} von ${result.dependency.base}`;
    console.log(theme.check("✓", "OK", result.dependency.dependent, width, detail));
  }
  for (const result of refused) {
    const why = result.dependency.maxLagDays === 0
      ? "gehört in denselben Commit wie die Basis; neu erzeugen oder anpassen statt quittieren"
      : "Basis ist uncommittet; erst committen, dann quittieren";
    console.log(theme.check("✗", "ERR", result.dependency.dependent, width, why, "DANGER"));
  }
  for (const path of unmatched) {
    console.log(theme.check("?", "WARN", path, width, "nichts zu quittieren", "WARNING"));
  }
  if (!candidates.length && !wanted.length) console.log("Nichts zu quittieren.");
  if (accepted.length) {
    console.log(
      `\n${count(accepted.length, "Quittung", "Quittungen")} in ${ACK_FILE}; mitcommitten.`,
    );
  }
  return refused.length || unmatched.length ? 1 : 0;
}

// ------------------------------------------------------------ Kommandozeile

// ------------------------------------------------------------ Sprachfassungen

/** Ein Paar aus TRANSLATIONS: Original und Übersetzung mit derselben Gliederung. */
export interface Translation {
  original: string;
  translation: string;
  reason: string;
}

export function parseTranslation(entry: string): Translation | string {
  const [original, translation, ...reason] = entry.split("|").map((part) => part.trim());
  if (!original || !translation) return `Sprachfassung braucht ORIGINAL|ÜBERSETZUNG: ${entry}`;
  if (normalize(original) === normalize(translation)) {
    return `Original und Übersetzung sind dieselbe Datei: ${entry}`;
  }
  return {
    original: normalize(original),
    translation: normalize(translation),
    reason: reason.join("|").trim(),
  };
}

/**
 * Was eine Übersetzung unverändert übernehmen muss, je Abschnitt. Abschnitt 0
 * ist alles vor der ersten Überschrift. Links auf die eigene oder die andere
 * Sprachfassung (Sprachzeile) zählen nicht, auch absolut auf dieses Repository; Anker im eigenen Dokument nur als
 * Anzahl, weil ihr Name aus der übersetzten Überschrift entsteht.
 */
export interface Section {
  heading: string;
  level: number;
  line: number;
  links: string[];
  anchors: number;
  code: string[];
  blocks: string[];
  alerts: number;
  paragraphs: number;
}

/**
 * https-Adresse eines Remotes wie `repo-info --url`: SSH wird https, ohne
 * Zugangsdaten, Port und `.git`. Leer für lokale Pfade oder ohne Remote.
 */
export function originUrl(remote: string): string {
  let url = remote.trim();
  const scp = url.match(/^[^/@:]+@([^/:]+):(.+)$/);
  if (scp) url = `https://${scp[1]}/${scp[2]}`;
  else if (url.startsWith("ssh://")) {
    url = "https://" + url.slice(6).replace(/^[^@/]*@/, "").replace(/^([^/:]+)(:\d+)?\//, "$1/");
  } else if (/^https?:\/\//.test(url)) url = url.replace(/^(https?:\/\/)[^/@]*@/, "$1");
  else return "";
  return url.replace(/\/+$/, "").replace(/\.git$/, "");
}

/**
 * Datei im Repository hinter einem absoluten Link auf eine Datei desselben
 * Repositorys (`<repository>/blob/<ref>/<pfad>`, ebenso `raw`); sonst undefined.
 * Ein Ref mit `/` trifft nicht, der Link wird dann wie jeder andere verglichen.
 */
export function repositoryPath(link: string, repository: string): string | undefined {
  if (!repository || !link.toLowerCase().startsWith(`${repository.toLowerCase()}/`)) {
    return undefined;
  }
  const file = link.slice(repository.length + 1).match(/^(?:blob|raw)\/[^/]+\/([^?#]+)/);
  return file ? normalize(safeDecode(file[1])) : undefined;
}

export function outline(text: string, path: string, pair: string[], repository = ""): Section[] {
  const home = directoryOf(path);
  const sections: Section[] = [];
  const open = (heading: string, level: number, line: number) =>
    sections.push({
      heading,
      level,
      line,
      links: [],
      anchors: 0,
      code: [],
      blocks: [],
      alerts: 0,
      paragraphs: 0,
    });
  open("", 0, 1);
  // Links und Inline-Code je Absatz auswerten: Linktext darf umbrechen.
  let paragraph: string[] = [];
  const flush = () => {
    if (!paragraph.length) return;
    const section = sections[sections.length - 1];
    section.paragraphs++;
    const joined = paragraph.join(" ");
    paragraph = [];
    if (/^>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]/.test(joined)) section.alerts++;
    for (const match of joined.matchAll(LINK)) {
      const link = match[1] ?? match[2] ?? match[3] ?? match[4];
      if (link.startsWith("#")) {
        section.anchors++;
        continue;
      }
      // Sprachzeile: relativ oder absolut auf eine Datei dieses Repositorys.
      const linked = /^[a-z][a-z0-9+.-]*:/i.test(link)
        ? repositoryPath(link, repository)
        : join(home, safeDecode(link.split("#")[0]));
      if (linked !== undefined && pair.includes(linked)) continue;
      section.links.push(link);
    }
    for (const match of joined.matchAll(/`([^`]+)`/g)) section.code.push(match[1]);
  };
  let fence: { info: string; lines: string[] } | undefined;
  text.split("\n").forEach((line, index) => {
    const marker = line.match(FENCE);
    if (marker) {
      if (fence) {
        // Diagramme tragen übersetzte Beschriftungen; dort zählt nur, dass es sie gibt.
        const content = /^mermaid\b/i.test(fence.info) ? "" : fence.lines.join("\n").trim();
        sections[sections.length - 1].blocks.push(`${fence.info}\n${content}`);
        fence = undefined;
      } else {
        flush();
        sections[sections.length - 1].paragraphs++;
        fence = { info: line.trim().slice(marker[1].length).trim(), lines: [] };
      }
      return;
    }
    if (fence) {
      fence.lines.push(line);
      return;
    }
    const heading = line.match(/^(#{1,6})\s+(.*)$/);
    if (heading) {
      flush();
      open(heading[2].trim(), heading[1].length, index + 1);
      return;
    }
    if (!line.trim() || line.trim() === ">") flush();
    else paragraph.push(line.trim());
  });
  flush();
  return sections;
}

/** Einträge, die in `left` öfter vorkommen als in `right`. */
function surplus(left: string[], right: string[]): string[] {
  const rest = [...right];
  return left.filter((item) => {
    const index = rest.indexOf(item);
    if (index < 0) return true;
    rest.splice(index, 1);
    return false;
  });
}

export interface TranslationResult {
  translation: Translation;
  /** Datei fehlt oder ist nicht versioniert. */
  missing?: string;
  findings: Finding[];
}

/**
 * Vergleicht eine Übersetzung mit ihrem Original: dieselbe Folge von
 * Überschriftenebenen und je Abschnitt dieselben Linkziele, Bilder,
 * Inline-Code, Codeblöcke, Hinweisboxen und Absätze. Den übersetzten Text
 * selbst prüft das nicht; es findet fehlende oder zusätzliche Teile.
 */
export function checkTranslation(project: Project, translation: Translation): TranslationResult {
  const { original, translation: other } = translation;
  for (const path of [original, other]) {
    if (!project.files.includes(path)) {
      return { translation, missing: path, findings: [] };
    }
  }
  const pair = [original, other];
  const repository = originUrl(git(project.root, "remote", "get-url", "origin"));
  const left = outline(readText(`${project.root}/${original}`), original, pair, repository);
  const right = outline(readText(`${project.root}/${other}`), other, pair, repository);
  const findings: Finding[] = [];
  const levels = (sections: Section[]) => sections.slice(1).map((section) => section.level);
  if (levels(left).join() !== levels(right).join()) {
    // Welcher Abschnitt fehlt, lässt sich bei gleichen Ebenen nicht sicher
    // sagen; beide Gliederungen nebeneinander zeigen es dem Leser.
    const describe = (sections: Section[], path: string) =>
      `${path} (${sections.length - 1}): ${
        sections.slice(1).map((section) => `${"#".repeat(section.level)} ${section.heading}`)
          .join(" · ")
      }`;
    findings.push({
      lines: [],
      level: "problem",
      message: `Gliederung weicht ab: ${describe(left, original)} | ${describe(right, other)}`,
      advice: "Fehlende oder zusätzliche Abschnitte in einer der Fassungen nachziehen.",
    });
    return { translation, findings };
  }
  left.forEach((section, index) => {
    const counterpart = right[index];
    const name = index
      ? `Abschnitt „${section.heading}“ / „${counterpart.heading}“`
      : "Vor der ersten Überschrift";
    const lines = [section.line, counterpart.line];
    const report = (message: string) =>
      findings.push({
        lines: [],
        level: "problem",
        message: `${name} (Zeile ${lines[0]} / ${lines[1]}): ${message}`,
        advice: "Beide Fassungen auf denselben Inhalt bringen; übernommen werden " +
          "Links, Code, Hinweisboxen und Absätze.",
      });
    const compare = (label: string, a: string[], b: string[]) => {
      const onlyLeft = surplus(a, b);
      const onlyRight = surplus(b, a);
      if (onlyLeft.length) report(`${label} nur in ${original}: ${onlyLeft.join(", ")}`);
      if (onlyRight.length) report(`${label} nur in ${other}: ${onlyRight.join(", ")}`);
    };
    compare("Link", section.links, counterpart.links);
    compare(
      "Code",
      section.code.map((code) => `\`${code}\``),
      counterpart.code.map((code) => `\`${code}\``),
    );
    const changed = surplus(section.blocks, counterpart.blocks).length +
      surplus(counterpart.blocks, section.blocks).length;
    if (changed) {
      report(
        `Codeblöcke weichen ab (${section.blocks.length} gegen ${counterpart.blocks.length}; ` +
          "außer Mermaid muss der Inhalt gleich sein)",
      );
    }
    const counts: Array<[string, number, number]> = [
      ["Anker im Dokument", section.anchors, counterpart.anchors],
      ["Hinweisboxen", section.alerts, counterpart.alerts],
      ["Absätze", section.paragraphs, counterpart.paragraphs],
    ];
    for (const [label, a, b] of counts) {
      if (a !== b) report(`${label}: ${a} gegen ${b}`);
    }
  });
  return { translation, findings };
}

// ------------------------------------------------------------ --skill-Ausgaben

/**
 * Eine Ausgabe aus SKILLS, wie docs-check.sh sie ablegt: je Aufruf ein Ordner
 * mit `call`, `reason`, `exit`, `output.md` und `help/<befehl>.txt|.exit`.
 * Gestartet hat sie die Bash-Hülle; hier wird nur gelesen.
 */
export interface SkillRun {
  call: string;
  reason: string;
  exit: number;
  /** Pfad der Ausgabe (stdout des Aufrufs). */
  output: string;
  /** Je Befehl die Ausgabe von `<befehl> --help` und ihr Exit-Code. */
  help: Map<string, { exit: number; text: string }>;
  /**
   * Namen unter „## Bibliotheken … Wichtig:“, von docs-check.sh an der geladenen
   * Bibliothek geprüft (names.tsv): ok, missing (nicht definiert), nofile
   * (Datei nicht im Repo), noload (Laden abgebrochen), known (Bibliothek als
   * Ganzes ausgenommen, nicht geladen) oder link (Link/außerhalb, nicht geladen).
   */
  names: Array<{ line: number; library: string; name: string; state: string }>;
}

/** Überschrift des Befehlsabschnitts einer --skill-Ausgabe, deutsch oder englisch. */
const SKILL_COMMAND_SECTIONS = new Set(["Befehle", "Commands"]);

/** Ort, unter dem eine --skill-Ausgabe als Dokument geprüft wird: Links gelten ab der Wurzel. */
const SKILL_PLACEMENT = "--skill-ausgabe.md";

/**
 * Gibt eine Ausnahme aus KNOWN_SKILL_NAMES als Schlüssel zurück oder die Fehlermeldung:
 * „befehl --option“, ein Name oder der Dateiname einer Bibliothek (alle ihre Namen).
 */
export function parseKnownSkillName(entry: string): string | { key: string } {
  const [name, ...rest] = entry.split("|");
  const key = name.trim().replace(/\s+/g, " ");
  if (!key || !rest.join("|").trim()) {
    return `KNOWN_SKILL_NAMES braucht „<befehl> --option|<grund>“ oder „<name>|<grund>“, nicht „${entry}“`;
  }
  return { key };
}

export function loadSkillRun(dir: string): SkillRun {
  const help = new Map<string, { exit: number; text: string }>();
  for (const entry of Deno.readDirSync(`${dir}/help`)) {
    if (!entry.name.endsWith(".exit")) continue;
    const command = entry.name.slice(0, -".exit".length);
    help.set(command, {
      exit: Number(readText(`${dir}/help/${entry.name}`).trim()),
      text: readText(`${dir}/help/${command}.txt`),
    });
  }
  return {
    call: readText(`${dir}/call`),
    reason: readText(`${dir}/reason`).trim(),
    exit: Number(readText(`${dir}/exit`).trim()),
    output: `${dir}/output.md`,
    help,
    names: readText(`${dir}/names.tsv`).split("\n").filter(Boolean).map((row) => {
      const [line, library, name, state] = row.split("\t");
      return { line: Number(line), library, name, state };
    }),
  };
}

/** Option als Wort im Hilfetext; Farbcodes zählen nicht. */
function helpNames(help: string, option: string): boolean {
  const text = plain(help);
  const escaped = option.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(^|[^\\w-])${escaped}(?![\\w-])`).test(text);
}

/**
 * Optionen hinter einem Befehl in Wörtern eines Shell-Aufrufs: ab dem Befehl
 * bis zum Ende des Abschnitts (`|`, `;`, `&&`, `$(` …). Stehen hinter dem
 * Befehl Unterbefehle, für die es eine eigene Hilfe gibt (`paket befehl`,
 * `paket befehl unterbefehl`), gehören die Optionen danach zum längsten davon.
 * Text in Anführungszeichen zählt nicht.
 */
function optionsAfterCommand(
  code: string,
  commands: Set<string>,
): Array<{ command: string; option: string }> {
  const uses: Array<{ command: string; option: string }> = [];
  const unquoted = code.replace(/"[^"]*"|'[^']*'/g, '""');
  for (const segment of unquoted.split(/\|\||&&|[|;`()]|\$\(/)) {
    const words = segment.trim().split(/\s+/);
    let start = words.findIndex((word) => commands.has(baseName(word)));
    if (start < 0) continue;
    let command = baseName(words[start]);
    // Längster Unterbefehl mit eigener Hilfe; in Frage kommen die Wörter bis zur ersten Option.
    let prefix = command;
    for (
      let index = start + 1;
      index < words.length && /^[A-Za-z0-9._][A-Za-z0-9._-]*$/.test(words[index]);
      index++
    ) {
      prefix = `${prefix} ${words[index]}`;
      if (commands.has(prefix)) {
        command = prefix;
        start = index;
      }
    }
    for (const word of words.slice(start + 1)) {
      if (/^[<>]|^\d?>/.test(word)) break;
      const option = word.match(/^(--?[A-Za-z0-9][A-Za-z0-9_-]*)(=.*)?$/)?.[1];
      if (option) uses.push({ command, option });
    }
  }
  return uses;
}

/**
 * Prüft eine --skill-Ausgabe: wie ein Dokument, dazu jede Option hinter einem
 * Befehl des Pakets gegen dessen `--help` und jeden Namen hinter „Wichtig:“
 * unter „## Bibliotheken“ nach dem Ergebnis, das docs-check.sh an der geladenen
 * Bibliothek ermittelt hat. Befehle sind die, für
 * die docs-check.sh `--help` abgelegt hat (Paket und „## Befehle“, dort auch
 * `paket befehl` als Unterbefehl mit eigener Hilfe). Englische Ausgaben (Paket
 * ohne passende Übersetzung) zählen gleich: „## Commands“, „## Libraries“,
 * „Important:“. Fehlt der Befehlsabschnitt ganz, meldet es einen Hinweis: Sonst
 * bliebe die Ausgabe ungeprüft und hieße trotzdem „in Ordnung“.
 */
export function checkSkill(
  run: SkillRun,
  project: Project,
  rules: Rules,
  known: Set<string>,
): Finding[] {
  const text = readText(run.output);
  if (run.exit !== 0 || !text.trim()) {
    return [{
      lines: [],
      level: "problem",
      message: run.exit !== 0
        ? `\`${run.call}\` endet mit Exit-Code ${run.exit}.`
        : `\`${run.call}\` gibt nichts aus.`,
      advice:
        "Aufruf in SKILLS korrigieren (Stand dieses Checkouts, etwa .venv/bin/<paket> --skill) " +
        "oder den Eintrag entfernen, wenn das Paket kein --skill hat.",
    }];
  }
  const findings = checkDocument(run.output, project, SKILL_PLACEMENT, rules);
  const add = (finding: Finding) => findings.push(finding);
  const commands = new Set(run.help.keys());

  for (const [command, { exit }] of run.help) {
    if (exit === 0) continue;
    add({
      lines: [],
      level: "problem",
      message: `\`${command} --help\` endet mit Exit-Code ${exit}; den Befehl gibt es so nicht.`,
      advice: "Befehl im --skill-Text korrigieren oder den Befehl wiederherstellen.",
    });
  }

  const missingOption = (line: number, command: string, option: string) => {
    const help = run.help.get(command);
    if (!help || help.exit !== 0 || known.has(`${command} ${option}`)) return;
    if (helpNames(help.text, option)) return;
    add({
      lines: [line],
      level: "problem",
      message: `\`${command} ${option}\`: Die Option steht nicht in \`${command} --help\`.`,
      advice: "Option im --skill-Text korrigieren oder mit Grund in KNOWN_SKILL_NAMES aufnehmen.",
    });
  };

  let section = "";
  let fenced = false;
  let commandSection = false;
  text.split("\n").forEach((content, index) => {
    const line = index + 1;
    if (FENCE.test(content)) {
      fenced = !fenced;
      return;
    }
    if (fenced) {
      const command = content.replace(/(^|\s)#.*$/, "");
      for (const use of optionsAfterCommand(command, commands)) {
        missingOption(line, use.command, use.option);
      }
      return;
    }
    const heading = content.match(/^#{1,6}\s+(.*)$/);
    if (heading) {
      section = heading[1].trim();
      if (/^##\s/.test(content) && SKILL_COMMAND_SECTIONS.has(section)) commandSection = true;
      return;
    }
    // Unter „## Befehle“ gehören Optionen ohne Befehl davor zum Befehl der Zeile.
    const lead = SKILL_COMMAND_SECTIONS.has(section)
      ? content.match(/^-\s+`([^`]+)`/)?.[1]
      : undefined;
    const owner = lead && commands.has(lead) ? lead : undefined;
    for (const [, span] of content.matchAll(/`([^`]+)`/g)) {
      const uses = optionsAfterCommand(span, commands);
      for (const use of uses) missingOption(line, use.command, use.option);
      if (!uses.length && owner && /^-/.test(span)) {
        for (const use of optionsAfterCommand(`${owner} ${span}`, commands)) {
          missingOption(line, use.command, use.option);
        }
      }
    }
  });

  // Ein Hinweis, kein Problem: Manche Pakete haben bewusst keine Befehle für
  // Agenten (agent-lessons --skill); englische Ausgaben erkennt commandSection schon.
  if (!commandSection) {
    add({
      lines: [],
      level: "check",
      message: "Die Ausgabe hat keinen Abschnitt „## Befehle“ (englisch „## Commands“); " +
        "Befehle und ihre Optionen bleiben ungeprüft.",
      advice: "Befehle für Agenten unter „## Befehle“ aufführen (Format im tools-Skill); " +
        "hat das Paket keine, ist nichts zu tun.",
    });
  }

  for (const { line, library, name, state } of run.names) {
    // „known“: Bibliothek als Ganzes ausgenommen, docs-check.sh hat sie nicht geladen.
    // Ein Link nach außen bleibt ein Problem, eine Namens-Ausnahme deckt ihn nicht.
    if (state === "ok" || state === "known" || (state !== "link" && known.has(name))) continue;
    add({
      lines: [line],
      level: "problem",
      message: state === "nofile"
        ? `\`${library}\` steht unter „Bibliotheken“, liegt aber nicht versioniert im Repo.`
        : state === "link"
        ? `\`${library}\` ist ein Link oder führt nicht genau auf die versionierte Datei; nicht geladen, \`${name}\` ist ungeprüft.`
        : state === "noload"
        ? `\`${name}\`: \`${library}\` lässt sich nicht laden, der Name ist ungeprüft.`
        : `\`${name}\` steht unter „Bibliotheken“, aber \`${library}\` definiert es nach dem Laden nicht.`,
      advice: "Namen im --skill-Text korrigieren oder mit Grund in KNOWN_SKILL_NAMES aufnehmen.",
    });
  }
  return mergeFindings(findings);
}

interface Options {
  root: string;
  forbidden: Forbidden[];
  required: Required[];
  maxAlerts?: number;
  excludes: string[];
  knownVariables: string[];
  knownMakeTargets: string[];
  linksOnlyInputs: string[];
  screenshots: ScreenshotEntry[];
  /** Bilder aus SCREENSHOTS ohne Altersprüfung, nur auf Vorhandensein geprüft. */
  screenshotExcludes: string[];
  /** Quittieren statt prüfen; leer: alle offenen Rückstände. */
  ack?: string[];
  dependencies: Dependency[];
  translations: Translation[];
  codeVariables: string[];
  internalVariables: Array<{ name: string; reason: string }>;
  /** Ordner mit je einer --skill-Ausgabe (von docs-check.sh angelegt). */
  skillDirs: string[];
  /** Ausnahmen aus KNOWN_SKILL_NAMES: „befehl --option“ oder Name. */
  knownSkillNames: Set<string>;
  changes?: { base: string; head: string };
  uiCatalogs: string[];
  json: boolean;
  placement?: string;
  verbose: boolean;
  configName?: string;
  inputs: string[];
}

function parseArgs(args: string[]): Options | string {
  const options: Options = {
    root: ".",
    forbidden: [],
    required: [],
    excludes: [],
    knownVariables: [],
    knownMakeTargets: [],
    linksOnlyInputs: [],
    screenshots: [],
    screenshotExcludes: [],
    dependencies: [],
    translations: [],
    codeVariables: [],
    internalVariables: [],
    skillDirs: [],
    knownSkillNames: new Set(),
    uiCatalogs: [],
    json: false,
    verbose: false,
    inputs: [],
  };
  for (let index = 0; index < args.length; index++) {
    const arg = args[index];
    const value = () => {
      const next = args[++index];
      if (next === undefined) throw new Error(`${arg} braucht einen Wert`);
      return next;
    };
    try {
      if (arg === "--root") options.root = value();
      else if (arg === "--forbid") {
        const forbidden = parseForbidden(value());
        if (typeof forbidden === "string") return forbidden;
        options.forbidden.push(forbidden);
      } else if (arg === "--exclude") options.excludes.push(value());
      else if (arg === "--as") options.placement = value();
      else if (arg === "--verbose") options.verbose = true;
      else if (arg === "--config-name") options.configName = value();
      else if (arg === "--require") {
        const required = parseRequired(value());
        if (typeof required === "string") return required;
        options.required.push(required);
      } else if (arg === "--max-alerts") {
        const limit = Number(value());
        if (!Number.isInteger(limit) || limit < 0) {
          return "--max-alerts braucht eine ganze Zahl ab 0";
        }
        options.maxAlerts = limit;
      } else if (arg === "--known-variable") {
        const name = value().split("|")[0].trim();
        if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(name)) {
          return `--known-variable braucht einen Variablennamen, nicht „${name}“`;
        }
        options.knownVariables.push(name);
      } else if (arg === "--known-make-target") {
        const target = value().split("|")[0].trim();
        if (!/^[A-Za-z0-9_.-]+$/.test(target)) {
          return `--known-make-target braucht ein Make-Target, nicht „${target}“`;
        }
        options.knownMakeTargets.push(target);
      } else if (arg === "--internal-variable") {
        const [name, ...reason] = value().split("|");
        if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(name.trim())) {
          return `--internal-variable braucht einen Variablennamen, nicht „${name.trim()}“`;
        }
        options.internalVariables.push({ name: name.trim(), reason: reason.join("|").trim() });
      } else if (arg === "--skill-dir") options.skillDirs.push(value());
      else if (arg === "--known-skill-name") {
        const known = parseKnownSkillName(value());
        if (typeof known === "string") return known;
        options.knownSkillNames.add(known.key);
      } else if (arg === "--changes") {
        const [base, head] = value().split("..");
        if (!base) return "--changes braucht einen Stand, z. B. master oder master..HEAD";
        options.changes = { base, head: head || "HEAD" };
      } else if (arg === "--ui-catalog") options.uiCatalogs.push(value());
      else if (arg === "--json") options.json = true;
      else if (arg === "--code-variables") options.codeVariables.push(value());
      else if (arg === "--links-only") options.linksOnlyInputs.push(value());
      else if (arg === "--screenshot") {
        const screenshot = parseScreenshot(value());
        if (typeof screenshot === "string") return screenshot;
        options.screenshots.push(screenshot);
      } else if (arg === "--screenshot-exclude") options.screenshotExcludes.push(value());
      else if (arg === "--ack") (options.ack ??= []).push(value());
      else if (arg === "--ack-all") options.ack ??= [];
      else if (arg === "--depends" || arg === "--depends-hint") {
        const dependency = parseDependency(value(), arg === "--depends-hint");
        if (typeof dependency === "string") return dependency;
        options.dependencies.push(dependency);
      } else if (arg === "--translation") {
        const translation = parseTranslation(value());
        if (typeof translation === "string") return translation;
        options.translations.push(translation);
      } else if (arg === "--max-screenshot-age") {
        return "--max-screenshot-age entfällt: Screenshots werden mit dem UI-Code verglichen, " +
          'den sie zeigen (SCREENSHOTS: "<ui-code>|<bilder>|<grund>")';
      } else if (arg.startsWith("--")) return `unbekannte Option: ${arg}`;
      else options.inputs.push(arg);
    } catch (error) {
      return (error as Error).message;
    }
  }
  if (options.screenshotExcludes.length && !options.screenshots.length) {
    return "--screenshot-exclude braucht Screenshots (Config: SCREENSHOTS)";
  }
  if (options.ack && !options.screenshots.length && !options.dependencies.length) {
    return "--ack braucht Abhängigkeiten oder Screenshots (Config: DEPENDS, DEPENDS_HINT, SCREENSHOTS)";
  }
  if (
    !options.inputs.length && !options.linksOnlyInputs.length && !options.required.length &&
    !options.screenshots.length && !options.dependencies.length && !options.translations.length &&
    !options.skillDirs.length
  ) {
    return "keine Datei, kein Ordner, keine Pflichtdatei, kein Screenshot, keine Abhängigkeit und keine Sprachfassung angegeben";
  }
  if (options.codeVariables.length && !options.inputs.length) {
    return "--code-variables braucht Dokumente, in denen die Variablen stehen (DOCS)";
  }
  if (options.placement && options.inputs.length !== 1) return "--as gilt nur für genau eine Datei";
  return options;
}

const LABELS: Record<Finding["level"], string> = {
  problem: "Problem",
  check: "Hinweis",
  unchecked: "Ungeprüft",
  info: "Info",
};

/** Text in einer Rolle des Themes von clitheme. */
type Paint = (role: Role, text: string) => string;

/** Zahl mit passender Einzahl oder Mehrzahl. */
function count(value: number, one: string, many: string): string {
  return `${value} ${value === 1 ? one : many}`;
}

/** Kurzfassung der Befunde eines Dokuments, z. B. „1 Problem, 2 Hinweise“. */
function tally(findings: Finding[]): string {
  const parts: string[] = [];
  const of = (level: Finding["level"]) =>
    findings.filter((finding) => finding.level === level).length;
  if (of("problem")) parts.push(count(of("problem"), "Problem", "Probleme"));
  if (of("check")) parts.push(count(of("check"), "Hinweis", "Hinweise"));
  if (of("unchecked")) parts.push(`${count(of("unchecked"), "Befehl", "Befehle")} ungeprüft`);
  if (of("info")) parts.push(count(of("info"), "Info", "Infos"));
  return parts.join(", ") || "in Ordnung";
}

function main(args: string[]): number {
  const options = parseArgs(args);
  if (typeof options === "string") {
    console.error(`Fehler: ${options}`);
    console.error(
      "Aufruf: docs-check.ts [--root DIR] [--forbid BEGRIFF|/MUSTER/[|GRUND]] [--exclude PFAD] [--max-alerts N] [--require NAME|PFAD|MUSTER[|GRUND]] [--links-only PFAD] [--known-variable NAME[|GRUND]] [--screenshot UI-CODE|BILDER[|GRUND]] [--screenshot-exclude BILDER] [--depends BASIS|ABHÄNGIG|TAGE[|GRUND]] [--depends-hint BASIS|ABHÄNGIG|TAGE[|GRUND]] [--translation ORIGINAL|ÜBERSETZUNG[|GRUND]] [--ack PFAD | --ack-all] [--code-variables PFAD] [--internal-variable NAME|GRUND] [--changes BASE[..HEAD] [--ui-catalog PFAD] [--json]] [--as PFAD] [--verbose] DATEI|ORDNER...",
    );
    return 2;
  }
  const theme = Theme.load();
  const paint: Paint = (role, text) => theme.style(text, role);
  const rowIndent = theme.values.THEME_INDENT_GROUP;
  /** Prüfzeile im Theme: Zeichen, Name, Detail in seiner Rolle, Zusatz als Hinweis. */
  const row = (
    status: "OK" | "WARN" | "ERR",
    name: string,
    width: number,
    detail: string,
    role: Role = "DESC",
    extra = "",
  ) =>
    console.log(
      theme.check(
        status === "OK" ? "✓" : status === "WARN" ? "?" : "✗",
        status,
        name,
        width,
        detail,
        role,
        extra,
      ),
    );
  /** Handlungshinweis unter der Zeile; ein Befehl zum Kopieren in eigener Zeile. */
  const advise = (text: string, command = "") => console.log(theme.advice(text, command));
  const notice = theme.notice();
  if (notice) console.error(notice);
  if (options.changes) {
    if (!options.inputs.length) {
      console.error(
        "Fehler: --changes braucht die Dokumente (DATEI|ORDNER), in denen gesucht wird",
      );
      return 2;
    }
    const root = Deno.realPathSync(options.root);
    for (const rev of [options.changes.base, options.changes.head]) {
      if (!git(root, "rev-parse", "--verify", "--quiet", `${rev}^{commit}`)) {
        console.error(`Fehler: Stand „${rev}“ gibt es nicht`);
        return 2;
      }
    }
    const report = findChangeCandidates(
      root,
      options.changes.base,
      options.changes.head,
      options.inputs.map((input) => relativeToRoot(root, input)),
      options.excludes,
      options.uiCatalogs,
    );
    if (options.json) console.log(JSON.stringify(report, null, 2));
    else printChangeReport(report, theme);
    return 0;
  }
  const project = loadProject(options.root);
  const acks = loadAcks(project.root);
  if (options.ack) {
    const results = [
      ...checkScreenshots(project, options.screenshots, options.screenshotExcludes, acks)
        .results,
      ...checkDependencies(project.root, options.dependencies, acks),
    ];
    return acknowledge(project.root, results, options.ack, acks, theme);
  }
  // Ein Entwurf (--as) liegt außerhalb des Repos und wird unter seinem aufgelösten Pfad
  // gelesen. Je Ziel: gelesener Pfad, Ort im Repo und ob nur Links geprüft werden.
  const targets: Array<[string, string, boolean]> = [];
  let missing: Array<{ input: string; reason: string }> = [];
  if (options.placement) {
    const draft = checkedDraft(options.inputs[0]);
    if ("problem" in draft) missing.push({ input: options.inputs[0], reason: draft.problem });
    else targets.push([draft.path, options.placement, false]);
  } else {
    const expand = (inputs: string[]) =>
      expandDocuments(
        project.root,
        inputs.map((input) => relativeToRoot(project.root, input)),
        options.excludes,
      );
    const full = expand(options.inputs);
    const linksOnly = expand(options.linksOnlyInputs);
    missing = [...full.missing, ...linksOnly.missing];
    for (const document of full.documents) {
      targets.push([`${project.root}/${document}`, document, false]);
    }
    // Steht eine Datei in beiden Listen, gilt die vollständige Prüfung.
    for (const document of linksOnly.documents.filter((path) => !full.documents.includes(path))) {
      targets.push([`${project.root}/${document}`, document, true]);
    }
  }
  const results = targets.map(([path, placement, linksOnly]) => ({
    name: options.placement
      ? `${normalize(placement)} (Entwurf ${path})`
      : `${normalize(placement)}${linksOnly ? " (nur Links)" : ""}`,
    findings: checkDocument(path, project, placement, { ...options, linksOnly }),
  }));
  // --skill-Ausgaben: Name ist der Aufruf aus SKILLS.
  const skillResults = options.skillDirs.map(loadSkillRun).map((run) => ({
    name: run.call,
    reason: run.reason,
    findings: checkSkill(run, project, { ...options, linksOnly: false }, options.knownSkillNames),
  }));

  // Übersicht: was geprüft wurde, je Dokument mit Ergebnis.
  const source = options.configName ? ` laut ${options.configName}` : "";
  const checksDocuments = options.inputs.length > 0 || options.linksOnlyInputs.length > 0;
  if (checksDocuments) {
    console.log(
      theme.heading(`Dokumentprüfung: ${count(results.length, "Dokument", "Dokumente")}${source}`),
    );
    if (options.excludes.length) {
      const excluded = `Ausgenommen: ${options.excludes.join(", ")}`;
      const column = rowIndent.length;
      console.log(rowIndent + theme.flow([{ text: excluded, role: "HINT" }], column, column + 2));
    }
  }
  const width = Math.max(
    0,
    ...results.map((result) => result.name.length),
    ...missing.map(({ input }) => input.length),
  );
  for (const { input, reason } of missing) row("ERR", input, width, reason, "DANGER");
  for (const { name, findings } of results) {
    const failed = findings.some((finding) => finding.level === "problem");
    const open = findings.some((finding) =>
      finding.level === "check" || finding.level === "unchecked"
    );
    row(
      failed ? "ERR" : open ? "WARN" : "OK",
      name,
      width,
      tally(findings),
      failed ? "DANGER" : open ? "WARNING" : "DESC",
    );
  }

  if (skillResults.length) {
    console.log(theme.heading(`Skill-Ausgaben: ${skillResults.length}${source}`));
    const skillWidth = Math.max(...skillResults.map((result) => result.name.length));
    for (const { name, reason, findings } of skillResults) {
      const failed = findings.some((finding) => finding.level === "problem");
      const open = findings.some((finding) =>
        finding.level === "check" || finding.level === "unchecked"
      );
      row(
        failed ? "ERR" : open ? "WARN" : "OK",
        name,
        skillWidth,
        tally(findings),
        failed ? "DANGER" : open ? "WARNING" : "DESC",
        reason,
      );
    }
  }

  // Pflichtdateien: je Eintrag die gefundenen Dateien oder warum keine zählt.
  const requiredResults = checkRequired(project, options.required);
  if (requiredResults.length) {
    console.log(theme.heading(`Pflichtdateien: ${requiredResults.length}${source}`));
    const entryWidth = Math.max(...requiredResults.map((result) => result.required.entry.length));
    for (const { required, found, failure } of requiredResults) {
      const name = required.entry;
      if (!failure) {
        // Bei einem genauen Pfad nur „vorhanden“, sonst die gefundenen Dateien.
        const exact = found.length === 1 && found[0] === required.entry.replace(/^\.\//, "");
        const shown = exact ? "vorhanden" : found.slice(0, 3).join(", ") +
          (found.length > 3 ? ` (+${found.length - 3} weitere)` : "");
        row("OK", name, entryWidth, shown);
        continue;
      }
      row(
        "ERR",
        name,
        entryWidth,
        failure,
        "DANGER",
        required.reason ? `Grund: ${required.reason}` : "",
      );
      advise(
        failure.startsWith("fehlt")
          ? "Datei anlegen und committen; eine Datei nur auf der Platte zählt nicht."
          : failure.includes("Überschrift")
          ? "Eine Überschrift ergänzen, z. B. „# Titel“."
          : "Inhalt ergänzen.",
      );
    }
  }

  // Screenshots und abhängige Dokumente: Basis später geändert ist ein Hinweis,
  // bei DEPENDS nach der Frist ein Problem; eine Quittung hebt beides auf.
  const screenshots = options.screenshots.length
    ? checkScreenshots(project, options.screenshots, options.screenshotExcludes, acks)
    : { results: [], missing: [], unaged: [], missingExcludes: [] };
  const dependencies = checkDependencies(project.root, options.dependencies, acks);
  const followers = [...screenshots.results, ...dependencies];

  /** Eine Zeile je Paar samt Rat; `label` ist das Bild oder „Basis → abhängig“. */
  const printFollower = (
    result: DependencyResult,
    label: string,
    width: number,
    screenshot: boolean,
  ) => {
    const { dependency, missing, base, dependent, behind, acked, due, overdue } = result;
    const reason = dependency.reason ?? "";
    if (missing !== undefined) {
      row("ERR", label, width, `${missing} fehlt oder ist nicht in git`, "DANGER");
      advise(
        `Datei anlegen und committen oder Eintrag in ${
          screenshot ? "SCREENSHOTS" : "DEPENDS"
        } korrigieren.`,
      );
      return;
    }
    if (acked) {
      row("OK", label, width, `quittiert am ${acked.date}`, "DESC", reason);
      return;
    }
    if (!behind) {
      const state = `${screenshot ? "aktuell" : "nachgezogen"} (${changeLabel(dependent!)})`;
      row("OK", label, width, state, "DESC", reason);
      return;
    }
    const state = screenshot
      ? `Code geändert ${changeLabel(base!)}, Bild ${changeLabel(dependent!)}`
      : `Basis geändert ${changeLabel(base!)}, abhängig ${changeLabel(dependent!)}`;
    const deadline = dependency.maxLagDays === undefined
      ? ""
      : dependency.maxLagDays
      ? ` · ${overdue ? "überfällig, " : ""}Frist ${new Date(due!).toISOString().slice(0, 10)}`
      : " · gehört in denselben Commit";
    const problem = dependencyProblem(result);
    row(
      problem ? "ERR" : "WARN",
      label,
      width,
      state + deadline,
      problem ? "DANGER" : "WARNING",
      reason,
    );
    const changes = base!.pending
      ? `git diff HEAD -- ${dependency.base.replaceAll(",", " ")}`
      : `git log -p --since=${changeLabel(dependent!)} -- ${dependency.base.replaceAll(",", " ")}`;
    advise(
      screenshot
        ? "Prüfen, ob das Bild die aktuelle Oberfläche zeigt; sonst neu aufnehmen."
        : `${dependency.dependent} an ${dependency.base} angleichen und committen.`,
    );
    advise("Änderungen:", changes);
    if (ackable(result)) {
      advise("Nichts zu tun:", `docs-check.sh --ack ${dependency.dependent}`);
    } else if (dependency.maxLagDays !== 0) {
      advise("Nichts zu tun: erst die Basis committen, dann mit --ack quittieren.");
    }
  };

  const shotCount = screenshots.results.length + screenshots.unaged.length;
  if (options.screenshots.length) {
    console.log(theme.heading(`Screenshots: ${shotCount}${source}, verglichen mit dem UI-Code`));
    const shotWidth = Math.max(
      0,
      ...screenshots.results.map((result) => result.dependency.dependent.length),
      ...screenshots.missing.map((entry) => entry.images.length),
      ...screenshots.unaged.map(({ path }) => path.length),
      ...screenshots.missingExcludes.map((exclude) => exclude.length),
    );
    for (const entry of screenshots.missing) {
      row("ERR", entry.images, shotWidth, "trifft kein Bild", "DANGER");
      advise("Eintrag in SCREENSHOTS korrigieren oder entfernen.");
    }
    for (const exclude of screenshots.missingExcludes) {
      row("ERR", exclude, shotWidth, "fehlt oder ist nicht in git", "DANGER");
      advise("Bild anlegen und committen oder Eintrag in SCREENSHOTS_EXCLUDE korrigieren.");
    }
    for (const result of screenshots.results) {
      printFollower(result, result.dependency.dependent, shotWidth, true);
    }
    for (const { path, entry } of screenshots.unaged) {
      row("OK", path, shotWidth, "vorhanden (ohne Altersprüfung)", "DESC", entry.reason ?? "");
    }
  }

  if (dependencies.length) {
    console.log(theme.heading(`Abhängige Dokumente: ${dependencies.length}${source}`));
    const pairs = dependencies.map(({ dependency }) =>
      `${dependency.base} → ${dependency.dependent}`
    );
    const pairWidth = Math.max(0, ...pairs.map((pair) => pair.length));
    dependencies.forEach((result, index) => printFollower(result, pairs[index], pairWidth, false));
  }

  // Sprachfassungen: je Paar dieselbe Gliederung und dieselben übernommenen Teile.
  const translations = options.translations.map((translation) =>
    checkTranslation(project, translation)
  );
  if (translations.length) {
    console.log(theme.heading(`Sprachfassungen: ${translations.length}${source}`));
    const pairs = translations.map(({ translation }) =>
      `${translation.original} ↔ ${translation.translation}`
    );
    const pairWidth = Math.max(0, ...pairs.map((pair) => pair.length));
    translations.forEach(({ translation, missing, findings }, index) => {
      const name = pairs[index];
      const reason = translation.reason ?? "";
      if (missing) {
        row("ERR", name, pairWidth, `${missing} fehlt oder ist nicht in git`, "DANGER");
        advise("Datei anlegen und committen oder Eintrag in TRANSLATIONS korrigieren.");
        return;
      }
      if (!findings.length) {
        row("OK", name, pairWidth, "gleich gegliedert", "DESC", reason);
        return;
      }
      const deviations = count(findings.length, "Abweichung", "Abweichungen");
      row("ERR", name, pairWidth, deviations, "DANGER", reason);
      for (const finding of findings) advise(finding.message);
      advise(findings[0].advice);
    });
  }
  const translationProblems =
    translations.filter((result) => result.missing || result.findings.length).length;

  // Umgebungsvariablen aus dem Code: je Variable, wo die Doku sie nennt.
  const codeVariables = options.codeVariables.length
    ? checkCodeVariables(
      project,
      options.codeVariables,
      options.internalVariables,
      targets.filter(([, , linksOnly]) => !linksOnly).map(([, placement]) => normalize(placement)),
    )
    : { results: [], staleInternal: [], missing: [] };
  const undocumented = codeVariables.results.filter((result) =>
    !result.documentedIn.length && result.internal === undefined
  );
  if (options.codeVariables.length) {
    console.log(
      theme.heading(`Umgebungsvariablen im Code: ${codeVariables.results.length}${source}`),
    );
    const nameWidth = Math.max(
      0,
      ...codeVariables.results.map((result) => result.name.length),
      ...codeVariables.missing.map((entry) => entry.length),
      ...codeVariables.staleInternal.map((name) => name.length),
    );
    for (const entry of codeVariables.missing) {
      row("ERR", entry, nameWidth, "trifft keine Codedatei", "DANGER");
      advise("Eintrag in CODE_VARIABLES korrigieren oder entfernen.");
    }
    for (const { name, readIn, documentedIn, internal } of codeVariables.results) {
      if (documentedIn.length) {
        const shown = documentedIn.slice(0, 3).join(", ") +
          (documentedIn.length > 3 ? ` (+${documentedIn.length - 3} weitere)` : "");
        row("OK", name, nameWidth, `dokumentiert in ${shown}`);
      } else if (internal !== undefined) {
        row("OK", name, nameWidth, `intern${internal ? `: ${internal}` : ""}`);
      } else {
        const where = `gelesen in ${readIn.slice(0, 2).join(", ")}`;
        row("ERR", name, nameWidth, "in keinem Dokument genannt", "DANGER", where);
        advise(
          "In der Nutzer- oder Entwicklerdoku beschreiben oder mit Grund in INTERNAL_VARIABLES aufnehmen.",
        );
      }
    }
    for (const name of codeVariables.staleInternal) {
      const stale = "steht in INTERNAL_VARIABLES, der Code liest sie nicht mehr";
      row("WARN", name, nameWidth, stale, "WARNING");
      advise("Eintrag aus INTERNAL_VARIABLES entfernen.");
    }
  }

  // Einzelheiten je Dokument mit Befunden.
  const colors: Record<Finding["level"], Role> = {
    problem: "DANGER",
    check: "WARNING",
    unchecked: "ACCENT",
    info: "HINT",
  };
  const labelWidth = Math.max(...Object.values(LABELS).map((label) => label.length));
  // Unter dem Text: Einrückung + Kategorie + zwei Leerzeichen.
  const column = rowIndent.length + labelWidth + 2;
  for (const { name, findings } of [...results, ...skillResults]) {
    if (!findings.length) continue;
    console.log(theme.heading(name));
    for (const { lines, level, message, advice } of findings) {
      const where = lines.length
        ? [{
          text: `${lines.length === 1 ? "Zeile" : "Zeilen"} ${lines.join(", ")} ·`,
          role: "HINT" as Role,
        }]
        : [];
      console.log(
        `${rowIndent}${paint(colors[level], LABELS[level].padEnd(labelWidth))}  ${
          theme.flow([...where, { text: message, role: "DESC" }], column, column)
        }`,
      );
      console.log(theme.advice(advice));
    }
  }

  const all = [...results, ...skillResults].flatMap((result) => result.findings);
  const failedRequired = requiredResults.filter((result) => result.failure).length;
  const checked = [
    ...(checksDocuments ? [count(results.length, "Dokument", "Dokumente")] : []),
    ...(requiredResults.length
      ? [count(requiredResults.length, "Pflichtdatei", "Pflichtdateien")]
      : []),
    ...(options.screenshots.length ? [count(shotCount, "Screenshot", "Screenshots")] : []),
    ...(dependencies.length ? [count(dependencies.length, "Abhängigkeit", "Abhängigkeiten")] : []),
    ...(translations.length
      ? [count(translations.length, "Sprachfassung", "Sprachfassungen")]
      : []),
    ...(options.codeVariables.length
      ? [count(codeVariables.results.length, "Code-Variable", "Code-Variablen")]
      : []),
    ...(skillResults.length ? [count(skillResults.length, "Skill-Ausgabe", "Skill-Ausgaben")] : []),
  ];
  const problems = all.filter((finding) => finding.level === "problem").length + missing.length +
    failedRequired + screenshots.missing.length + screenshots.missingExcludes.length +
    codeVariables.missing.length +
    undocumented.length + followers.filter(dependencyProblem).length + translationProblems;
  const open =
    all.filter((finding) => finding.level === "check" || finding.level === "unchecked").length +
    codeVariables.staleInternal.length + followers.filter(dependencyOpen).length;
  const verdict = problems
    ? paint("DANGER", count(problems, "Problem", "Probleme"))
    : paint("SUCCESS", "keine Probleme");
  // Zahlen in VALUE; „Ergebnis:“ bleibt ungefärbt am Zeilenanfang, die Hooks suchen danach.
  const counted = checked.map((text) => text.replace(/^\d+/, (number) => paint("VALUE", number)));
  const checkedText = counted.length > 1
    ? `${counted.slice(0, -1).join(", ")} und ${counted[counted.length - 1]}`
    : counted[0];
  console.log(
    `\nErgebnis: ${checkedText} geprüft · ${verdict}` +
      (open ? ` · ${paint("WARNING", count(open, "Hinweis", "Hinweise"))} zum Ansehen` : ""),
  );
  if (open && !problems) {
    const note =
      "Hinweise sind keine Fehler, die Prüfung ist bestanden. Ob du etwas änderst, entscheidest du.";
    console.log(theme.flow([{ text: note, role: "HINT" }], 0, 0));
  }
  return problems ? 1 : 0;
}

/** Eingabepfad (relativ zum aktuellen Verzeichnis oder absolut) als Pfad relativ zur Wurzel. */
function relativeToRoot(root: string, input: string): string {
  let absolute: string;
  try {
    absolute = Deno.realPathSync(input);
  } catch {
    return input;
  }
  return absolute === root
    ? "."
    : absolute.startsWith(`${root}/`)
    ? absolute.slice(root.length + 1)
    : input;
}

if (import.meta.main) Deno.exit(main([...Deno.args]));
