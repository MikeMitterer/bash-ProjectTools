/// <reference lib="dom" />
/**
 * screenshots.ts — Anleitungsbilder einer laufenden App nach der Config des Projekts aufnehmen.
 *
 * Was aufgenommen wird, steht nur in der Config (`.screenshots.conf.json` im Projekt-Root):
 * Adresse, Zielordner, Fenster, Vorbelegung und die geordneten Aufnahmen samt Schritten. Der
 * Code kennt keine App. Aufgerufen wird es über src/bash/screenshots.sh; das Skript prüft
 * zuerst mit --plan die Config und setzt daraus die Deno-Rechte des eigentlichen Laufs.
 *
 * Aufruf (die Rechte setzt screenshots.sh aus der Ausgabe von --plan):
 *   deno run --allow-read --allow-env=CHROME_PATH screenshots.ts --plan --config DATEI
 *   deno run --allow-read --allow-env --allow-sys=homedir,osRelease,cpus
 *     --allow-run=<chrome>,clitheme --allow-write=<arbeitsordner>,<zielordner>
 *     --allow-net=<host:port> screenshots.ts --run|--doctor --config DATEI --workdir DIR
 *
 * Optionen:
 *   --plan            Config prüfen, dann Zielordner, Herkunft und Chrome zeilenweise
 *                     als NAME<Tab>WERT ausgeben (für die Rechte des Laufs)
 *   --run             Alle Aufnahmen machen; in den Zielordner kommen sie nur, wenn
 *                     alle gelingen
 *   --doctor          Ohne Aufnahme prüfen: Chrome startet, Hauptmonitor, Fensterlage,
 *                     Basis- und Health-Adresse antworten
 *   --config DATEI    Config (JSON); ihr Ordner ist der Projekt-Root
 *   --credentials DATEI  Zugangsdatei statt login.credentials der Config
 *   --workdir DIR     Arbeitsordner für Browserprofil, Zwischenbilder und Fehlerbilder
 *   --verbose         Jeden Schritt melden
 *
 * Rechte (gemessen mit Deno 2.9, playwright-core 1.63, Chrome 158; T-112 r-1):
 *   --allow-run       nur Chrome und clitheme (Theme der Ausgabe)
 *   --allow-write     nur Arbeitsordner und Zielordner, mit Anmeldung dazu die Zugangsdatei
 *                     und DATEI.partial; TMPDIR zeigt auf den Arbeitsordner, dort legt
 *                     Playwright Profil und Zwischendateien ab
 *   --allow-net       nur Host und Port der Basisadresse (Health- und Doctor-Abfrage); Chrome
 *                     selbst hängt über eine Pipe am Prozess, nicht über das Netz
 *   --allow-env       ohne Liste: playwright-core liest beim Import die ganze Umgebung
 *                     (Object.keys(process.env)); screenshots.sh startet Deno darum mit einer
 *                     festen, kleinen Umgebung
 *   --allow-sys       homedir, osRelease, cpus (playwright-core beim Start)
 *   --allow-read      lesen ohne Liste: Config, npm-Cache und Chrome
 * Die Seiten lädt Chrome; Anfragen an andere Herkünfte als die Basisadresse und
 * allowedOrigins bricht das Routing ab, und der Lauf scheitert. Antworten ab 400 beenden den
 * Lauf, außer sie stehen mit Status und Adresse in expectedErrors.
 *
 * Exit-Codes: 0 alles aufgenommen bzw. alles in Ordnung, 1 Config ungültig, ein Schritt oder
 * eine Prüfung gescheitert (Bild und Schritt stehen in der Meldung), 2 falscher Aufruf.
 *
 * Tests: deno test --allow-read --allow-write --allow-run=bash,deno --allow-net=127.0.0.1
 *   tests/deno/screenshots.test.ts
 */

// playwright-core erst beim Browserstart laden: Beim Import liest es die ganze Umgebung,
// --plan kommt so mit --allow-env=CHROME_PATH aus.
const PLAYWRIGHT = "npm:playwright-core@1.63.0";
// Feste Version direkt am Import: Das Skript läuft auch aus dem pipx-Paket, dort gibt es
// kein deno.json mit einer Import-Map für npm-Pakete.
// deno-lint-ignore no-import-prefix
import type { Browser, BrowserContext, Page } from "npm:playwright-core@1.63.0";
import { Theme } from "@mmit/clitheme";

// ─── Config ──────────────────────────────────────────────────────────────────

/** Ein Schritt vor der Aufnahme; genau eine Aktion je Schritt. */
export type Step =
  | { goto: string }
  | { click: string }
  | { fill: string; value: string }
  | { waitFor: string }
  | { submit: string }
  | { login: string };

export interface Shot {
  name: string;
  steps: Step[];
  element?: string;
  fullPage?: boolean;
}

/** Klassen von Zeichen, aus denen ein neues Passwort mindestens je eines enthält. */
export type CharClass = "lower" | "upper" | "digit" | "symbol";

/**
 * Anmeldung: Schritte mit {username} und {password}, Merkmal „angemeldet“ und optional der
 * erzwungene Passwortwechsel mit {newPassword}. Die Zugangsdatei hat je Konto
 * { "username": …, "password": … }; das Werkzeug liest sie nur beim Schritt login.
 */
export interface Login {
  credentials: string;
  steps: Step[];
  done: string;
  change?: { detect: string; steps: Step[] };
  rule: { length: number; require: CharClass[]; symbols: string };
}

/**
 * Fehlerantwort, die bei der App normal ist (etwa 401 vor der Anmeldung): Status und Adresse
 * relativ zu baseUrl, `*` steht für einen Pfadabschnitt. `pattern` ist daraus gebaut.
 */
export interface ExpectedError {
  status: number;
  url: string;
  pattern: RegExp;
}

export interface Config {
  root: string;
  baseUrl: URL;
  healthUrl?: URL;
  outputDir: string;
  chrome?: string;
  viewport: { width: number; height: number };
  locale: string;
  colorScheme: "light" | "dark" | "no-preference";
  localStorage: Record<string, string>;
  settle: { delayMs: number; mouse: [number, number] };
  timeoutMs: number;
  allowedOrigins: string[];
  expectedErrors: ExpectedError[];
  login?: Login;
  shots: Shot[];
}

/** Fehler im Lauf mit einem Hinweis, der als eigene Zeile erscheint (ohne Geheimnisse). */
class HintedError extends Error {
  constructor(message: string, readonly hint: string) {
    super(message);
  }
}

/** Fehler in der Config; die Meldung nennt Aufnahme und Schritt, wo es sie gibt. */
export class ConfigError extends Error {}

const STEP_ACTIONS = ["goto", "click", "fill", "waitFor", "submit", "login"] as const;
const CHAR_CLASSES: CharClass[] = ["lower", "upper", "digit", "symbol"];
const PLACEHOLDERS = /\{(username|password|newPassword)\}/g;
const TOP_KEYS = [
  "baseUrl",
  "healthUrl",
  "outputDir",
  "chrome",
  "viewport",
  "locale",
  "colorScheme",
  "localStorage",
  "settle",
  "timeoutMs",
  "allowedOrigins",
  "expectedErrors",
  "login",
  "shots",
];
const NAME = /^[A-Za-z0-9][A-Za-z0-9._-]*\.png$/;

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function text(value: unknown, where: string): string {
  if (typeof value !== "string" || value === "") {
    throw new ConfigError(`${where}: Text erwartet`);
  }
  return value;
}

function count(value: unknown, where: string, fallback: number): number {
  if (value === undefined) return fallback;
  if (typeof value !== "number" || !Number.isInteger(value) || value < 0) {
    throw new ConfigError(`${where}: ganze Zahl ab 0 erwartet`);
  }
  return value;
}

function shotLabel(index: number, name: unknown): string {
  return `Aufnahme ${index + 1}${typeof name === "string" ? ` (${name})` : ""}`;
}

function parseStep(raw: unknown, where: string): Step {
  if (!isObject(raw)) throw new ConfigError(`${where}: Objekt erwartet`);
  const actions = Object.keys(raw).filter((key) => key !== "value");
  if (actions.length !== 1) {
    throw new ConfigError(`${where}: genau eine Aktion erwartet (${STEP_ACTIONS.join(", ")})`);
  }
  const action = actions[0];
  if (!(STEP_ACTIONS as readonly string[]).includes(action)) {
    throw new ConfigError(`${where}: unbekannter Schritt „${action}“`);
  }
  if (action !== "fill" && "value" in raw) {
    throw new ConfigError(`${where}: „value“ gibt es nur bei fill`);
  }
  const target = text(raw[action], `${where}, ${action}`);
  if (action === "fill") {
    if (typeof raw.value !== "string") throw new ConfigError(`${where}: fill braucht „value“`);
    return { fill: target, value: raw.value };
  }
  return { [action]: target } as Step;
}

function parseShot(raw: unknown, index: number): Shot {
  const label = shotLabel(index, isObject(raw) ? raw.name : undefined);
  if (!isObject(raw)) throw new ConfigError(`${label}: Objekt erwartet`);
  for (const key of Object.keys(raw)) {
    if (!["name", "steps", "element", "fullPage"].includes(key)) {
      throw new ConfigError(`${label}: unbekannter Schlüssel „${key}“`);
    }
  }
  const name = text(raw.name, `${label}, name`);
  if (!NAME.test(name)) {
    throw new ConfigError(`${label}: name ist ein Dateiname auf .png ohne Ordner`);
  }
  if (!Array.isArray(raw.steps)) throw new ConfigError(`${label}: steps fehlt (Liste)`);
  const steps = raw.steps.map((step, i) => parseStep(step, `${label}, Schritt ${i + 1}`));
  const shot: Shot = { name, steps };
  if (raw.element !== undefined) shot.element = text(raw.element, `${label}, element`);
  if (raw.fullPage !== undefined) {
    if (typeof raw.fullPage !== "boolean") {
      throw new ConfigError(`${label}: fullPage ist true/false`);
    }
    if (shot.element) throw new ConfigError(`${label}: element und fullPage schließen sich aus`);
    shot.fullPage = raw.fullPage;
  }
  return shot;
}

/**
 * Platzhalter in den Werten von fill: nur die genannten, nur im Abschnitt login. Ein
 * Platzhalter in einer Aufnahme würde sonst wörtlich ins Feld getippt.
 */
function checkPlaceholders(steps: Step[], allowed: string[], where: string): void {
  steps.forEach((step, i) => {
    if (!("fill" in step)) return;
    for (const [, name] of step.value.matchAll(PLACEHOLDERS)) {
      if (!allowed.includes(name)) {
        throw new ConfigError(
          `${where}, Schritt ${i + 1}: Platzhalter {${name}} gibt es hier nicht`,
        );
      }
    }
  });
}

function parseSteps(raw: unknown, where: string): Step[] {
  if (!Array.isArray(raw)) throw new ConfigError(`${where}: steps fehlt (Liste)`);
  const steps = raw.map((step, i) => parseStep(step, `${where}, Schritt ${i + 1}`));
  steps.forEach((step, i) => {
    if ("login" in step) throw new ConfigError(`${where}, Schritt ${i + 1}: login hier nicht`);
  });
  return steps;
}

/**
 * Abschnitt expectedErrors: je Eintrag status (400 bis 599) und url. Die Adresse wird wie goto
 * gegen baseUrl aufgelöst; `*` passt auf beliebige Zeichen außer `/`, `?` und `#`.
 */
function parseExpectedErrors(raw: unknown, baseUrl: URL): ExpectedError[] {
  if (raw === undefined) return [];
  if (!Array.isArray(raw)) throw new ConfigError("expectedErrors: Liste erwartet");
  return raw.map((entry, i) => {
    const where = `expectedErrors ${i + 1}`;
    if (!isObject(entry)) throw new ConfigError(`${where}: Objekt mit status und url erwartet`);
    for (const key of Object.keys(entry)) {
      if (!["status", "url"].includes(key)) {
        throw new ConfigError(`${where}: unbekannter Schlüssel „${key}“`);
      }
    }
    const status = entry.status;
    if (typeof status !== "number" || !Number.isInteger(status) || status < 400 || status > 599) {
      throw new ConfigError(`${where}, status: ganze Zahl von 400 bis 599 erwartet`);
    }
    const url = text(entry.url, `${where}, url`);
    let href: string;
    try {
      href = new URL(url, baseUrl).href;
    } catch {
      throw new ConfigError(`${where}, url: keine gültige Adresse`);
    }
    const escaped = href.split("*").map((part) => part.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
    return { status, url, pattern: new RegExp(`^${escaped.join("[^/?#]*")}$`) };
  });
}

/** Abschnitt login; die Zugangsdatei relativ zum Projekt-Root, `override` relativ zum CWD. */
function parseLogin(raw: unknown, root: string, override?: string): Login {
  if (!isObject(raw)) throw new ConfigError("login: Objekt erwartet");
  for (const key of Object.keys(raw)) {
    if (!["credentials", "steps", "done", "passwordChange", "passwordRule"].includes(key)) {
      throw new ConfigError(`login: unbekannter Schlüssel „${key}“`);
    }
  }
  const given = override ?? text(raw.credentials, "login.credentials");
  const absolute = given.startsWith("/")
    ? given
    : normalize(`${override ? Deno.cwd() : root}/${given}`);
  let credentials: string;
  try {
    credentials = Deno.realPathSync(absolute);
  } catch {
    throw new ConfigError(`login.credentials: Zugangsdatei fehlt: ${given}`);
  }
  if (!Deno.statSync(credentials).isFile) {
    throw new ConfigError(`login.credentials: keine Datei: ${given}`);
  }
  const steps = parseSteps(raw.steps, "login");
  checkPlaceholders(steps, ["username", "password"], "login");
  const login: Login = {
    credentials,
    steps,
    done: text(raw.done, "login.done"),
    rule: { length: 20, require: [...CHAR_CLASSES], symbols: "-_.!#%+" },
  };
  if (raw.passwordChange !== undefined) {
    const change = raw.passwordChange;
    if (!isObject(change)) throw new ConfigError("login.passwordChange: Objekt erwartet");
    const changeSteps = parseSteps(change.steps, "login.passwordChange");
    checkPlaceholders(changeSteps, ["username", "password", "newPassword"], "login.passwordChange");
    login.change = {
      detect: text(change.detect, "login.passwordChange.detect"),
      steps: changeSteps,
    };
  }
  if (raw.passwordRule !== undefined) {
    const rule = raw.passwordRule;
    if (!isObject(rule)) throw new ConfigError("login.passwordRule: Objekt erwartet");
    const length = count(rule.length, "login.passwordRule.length", 20);
    if (length < 12 || length > 128) {
      throw new ConfigError("login.passwordRule.length: 12 bis 128 Zeichen");
    }
    const require = rule.require ?? CHAR_CLASSES;
    if (
      !Array.isArray(require) || require.length === 0 ||
      !require.every((entry) => CHAR_CLASSES.includes(entry as CharClass))
    ) {
      throw new ConfigError(`login.passwordRule.require: Liste aus ${CHAR_CLASSES.join(", ")}`);
    }
    const symbols = rule.symbols === undefined
      ? login.rule.symbols
      : text(rule.symbols, "login.passwordRule.symbols");
    if (require.length > length) throw new ConfigError("login.passwordRule: zu kurz für require");
    login.rule = { length, require: require as CharClass[], symbols };
  }
  return login;
}

/** Liegt `path` in `root` (beide absolut, ohne Links aufgelöst)? */
function inside(root: string, path: string): boolean {
  return path === root || path.startsWith(root.endsWith("/") ? root : `${root}/`);
}

function normalize(path: string): string {
  const parts: string[] = [];
  for (const part of path.split("/")) {
    if (part === "" || part === ".") continue;
    if (part === "..") parts.pop();
    else parts.push(part);
  }
  return `/${parts.join("/")}`;
}

/** Liest und prüft die Config; jeder Fehler ist ein ConfigError mit Ort. */
export function loadConfig(file: string, credentials?: string): Config {
  let raw: unknown;
  try {
    raw = JSON.parse(Deno.readTextFileSync(file));
  } catch (error) {
    if (error instanceof Deno.errors.NotFound) throw new ConfigError(`Config fehlt: ${file}`);
    throw new ConfigError(`Config ist kein gültiges JSON: ${(error as Error).message}`);
  }
  if (!isObject(raw)) throw new ConfigError("Config: Objekt erwartet");
  for (const key of Object.keys(raw)) {
    if (!TOP_KEYS.includes(key)) throw new ConfigError(`unbekannter Schlüssel „${key}“`);
  }
  const root = Deno.realPathSync(
    file.includes("/") ? file.slice(0, file.lastIndexOf("/")) || "/" : ".",
  );

  let baseUrl: URL;
  try {
    baseUrl = new URL(text(raw.baseUrl, "baseUrl"));
  } catch (error) {
    if (error instanceof ConfigError) throw error;
    throw new ConfigError("baseUrl: keine gültige Adresse");
  }
  if (!["http:", "https:"].includes(baseUrl.protocol)) {
    throw new ConfigError("baseUrl: nur http oder https");
  }
  let healthUrl: URL | undefined;
  if (raw.healthUrl !== undefined) {
    try {
      healthUrl = new URL(text(raw.healthUrl, "healthUrl"), baseUrl);
    } catch (error) {
      if (error instanceof ConfigError) throw error;
      throw new ConfigError("healthUrl: keine gültige Adresse");
    }
    if (healthUrl.origin !== baseUrl.origin) {
      throw new ConfigError("healthUrl: muss auf derselben Herkunft wie baseUrl liegen");
    }
  }

  const relative = text(raw.outputDir, "outputDir");
  if (relative.startsWith("/")) {
    throw new ConfigError("outputDir: relativ zum Projekt-Root angeben");
  }
  const target = normalize(`${root}/${relative}`);
  if (!inside(root, target)) throw new ConfigError("outputDir: liegt außerhalb des Projekt-Roots");
  let outputDir: string;
  try {
    outputDir = Deno.realPathSync(target);
  } catch {
    throw new ConfigError(`outputDir: Zielordner fehlt: ${relative}`);
  }
  if (!inside(root, outputDir)) {
    throw new ConfigError("outputDir: zeigt aus dem Projekt-Root hinaus");
  }
  if (!Deno.statSync(outputDir).isDirectory) {
    throw new ConfigError(`outputDir: kein Ordner: ${relative}`);
  }

  const viewport = isObject(raw.viewport) ? raw.viewport : raw.viewport === undefined ? {} : null;
  if (viewport === null) throw new ConfigError("viewport: Objekt mit width und height erwartet");
  const width = count(viewport.width, "viewport.width", 1440);
  const height = count(viewport.height, "viewport.height", 1000);
  if (width < 200 || height < 200) throw new ConfigError("viewport: mindestens 200 × 200");

  const colorScheme = raw.colorScheme ?? "light";
  if (!["light", "dark", "no-preference"].includes(colorScheme as string)) {
    throw new ConfigError("colorScheme: light, dark oder no-preference");
  }

  const storage: Record<string, string> = {};
  if (raw.localStorage !== undefined) {
    if (!isObject(raw.localStorage)) throw new ConfigError("localStorage: Objekt erwartet");
    for (const [key, value] of Object.entries(raw.localStorage)) {
      if (typeof value !== "string") throw new ConfigError(`localStorage.${key}: Text erwartet`);
      storage[key] = value;
    }
  }

  const settleRaw = raw.settle === undefined ? {} : raw.settle;
  if (!isObject(settleRaw)) throw new ConfigError("settle: Objekt erwartet");
  const mouse = settleRaw.mouse ?? [0, height - 1];
  if (
    !Array.isArray(mouse) || mouse.length !== 2 ||
    !mouse.every((n) => Number.isInteger(n) && n >= 0)
  ) {
    throw new ConfigError("settle.mouse: [x, y] erwartet");
  }

  const origins: string[] = [];
  if (raw.allowedOrigins !== undefined) {
    if (!Array.isArray(raw.allowedOrigins)) throw new ConfigError("allowedOrigins: Liste erwartet");
    raw.allowedOrigins.forEach((entry, i) => {
      try {
        origins.push(new URL(text(entry, `allowedOrigins ${i + 1}`)).origin);
      } catch (error) {
        if (error instanceof ConfigError) throw error;
        throw new ConfigError(`allowedOrigins ${i + 1}: keine gültige Adresse`);
      }
    });
  }

  if (!Array.isArray(raw.shots) || raw.shots.length === 0) {
    throw new ConfigError("shots: Liste mit mindestens einer Aufnahme erwartet");
  }
  const shots = raw.shots.map(parseShot);
  const login = raw.login === undefined ? undefined : parseLogin(raw.login, root, credentials);
  shots.forEach((shot, i) => {
    checkPlaceholders(shot.steps, [], shotLabel(i, shot.name));
    shot.steps.forEach((step, n) => {
      if ("login" in step && !login) {
        throw new ConfigError(
          `${shotLabel(i, shot.name)}, Schritt ${n + 1}: login braucht den Abschnitt „login“`,
        );
      }
    });
  });
  const seen = new Set<string>();
  shots.forEach((shot, i) => {
    if (seen.has(shot.name)) throw new ConfigError(`${shotLabel(i, shot.name)}: Name doppelt`);
    seen.add(shot.name);
  });

  return {
    root,
    baseUrl,
    healthUrl,
    outputDir,
    chrome: raw.chrome === undefined ? undefined : text(raw.chrome, "chrome"),
    viewport: { width, height },
    locale: raw.locale === undefined ? "en-US" : text(raw.locale, "locale"),
    colorScheme: colorScheme as Config["colorScheme"],
    localStorage: storage,
    settle: {
      delayMs: count(settleRaw.delayMs, "settle.delayMs", 500),
      mouse: mouse as [number, number],
    },
    timeoutMs: count(raw.timeoutMs, "timeoutMs", 10000),
    allowedOrigins: [baseUrl.origin, ...origins],
    expectedErrors: parseExpectedErrors(raw.expectedErrors, baseUrl),
    login,
    shots,
  };
}

// ─── Chrome ──────────────────────────────────────────────────────────────────

// Suchliste wie TSTools src/svg2png.ts (findChrome)
const CHROME_CANDIDATES = [
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/Applications/Chromium.app/Contents/MacOS/Chromium",
  "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
  "/usr/bin/google-chrome",
  "/usr/bin/google-chrome-stable",
  "/usr/bin/chromium-browser",
  "/usr/bin/chromium",
];

function isFile(path: string): boolean {
  try {
    return Deno.statSync(path).isFile;
  } catch {
    return false;
  }
}

/** Chrome: CHROME_PATH vor dem Config-Wert vor der Suchliste. */
export function findChrome(config: Config): string {
  const custom = Deno.env.get("CHROME_PATH") || config.chrome;
  if (custom) {
    if (isFile(custom)) return custom;
    throw new ConfigError(`Chrome nicht gefunden unter: ${custom}`);
  }
  const found = CHROME_CANDIDATES.find(isFile);
  if (found) return found;
  throw new ConfigError("Chrome nicht gefunden: Chrome installieren oder CHROME_PATH setzen");
}

// ─── Browser ─────────────────────────────────────────────────────────────────

/** Ein Fehler beim Lauf; `where` nennt Aufnahme und Schritt. */
class RunError extends Error {
  constructor(readonly where: string, message: string) {
    super(message);
  }
}

/** Konsolenfehler, den Chrome zu jeder Antwort ab 400 meldet; Adresse in location().url. */
const FAILED_RESOURCE = /^Failed to load resource: the server responded with a status of (\d{3})\b/;

/**
 * Fail-closed: sammelt Konsolen- und Seitenfehler, HTTP ≥ 400 und fremde Herkünfte. Eine
 * erwartete Fehlerantwort und Chromes Konsolenfehler dazu zählen nicht.
 */
class Collector {
  readonly problems: string[] = [];

  constructor(readonly allowed: string[], readonly expected: ExpectedError[]) {}

  /** Passt Status und Adresse (ohne #Anker) auf einen Eintrag aus expectedErrors? */
  isExpected(status: number, url: string): boolean {
    const address = url.split("#")[0];
    return this.expected.some((entry) => entry.status === status && entry.pattern.test(address));
  }

  async attach(context: BrowserContext): Promise<void> {
    await context.route("**/*", (route) => {
      const url = new URL(route.request().url());
      if (
        ["data:", "blob:", "about:"].includes(url.protocol) || this.allowed.includes(url.origin)
      ) {
        return route.continue();
      }
      this.problems.push(`Anfrage an fremde Herkunft: ${url.origin}`);
      return route.abort("blockedbyclient");
    });
    context.on("page", (page) => this.watch(page));
  }

  watch(page: Page): void {
    page.on("console", (message) => {
      if (message.type() !== "error") return;
      const failed = FAILED_RESOURCE.exec(message.text());
      if (failed && this.isExpected(Number(failed[1]), message.location().url)) return;
      this.problems.push(`Konsolenfehler: ${message.text()}`);
    });
    page.on("pageerror", (error) => this.problems.push(`Seitenfehler: ${error.message}`));
    page.on("response", (response) => {
      if (response.status() >= 400 && !this.isExpected(response.status(), response.url())) {
        this.problems.push(`HTTP ${response.status()}: ${response.url()}`);
      }
    });
  }

  /** Wirft, wenn seit dem letzten Aufruf etwas gesammelt wurde. */
  check(where: string): void {
    if (this.problems.length > 0) throw new RunError(where, this.problems.splice(0).join("; "));
  }
}

interface Screen {
  label: string;
  left: number;
  top: number;
  detected: boolean;
}

/**
 * Hauptmonitor über getScreenDetails (Freigabe window-management für genau diesen Kontext,
 * wie StockPortfolio live-sync-smoke.mjs); ohne die Freigabe wartet die Abfrage endlos,
 * darum nach 5 s window.screen. Keine Größe: Mit gesetztem viewport bildet Playwright für den
 * Bildschirm des Fensters Größe und Lage nach (Breite und Höhe des viewports, Lage 0, 0). Die
 * Lage stimmt trotzdem, denn der Hauptmonitor beginnt bei 0, 0, und das Fenster startet dort.
 */
async function primaryScreen(page: Page): Promise<Screen> {
  const session = await page.context().newCDPSession(page);
  const { targetInfo } = await session.send("Target.getTargetInfo");
  await session.send("Browser.setPermission", {
    permission: { name: "window-management" },
    setting: "granted",
    origin: new URL(page.url()).origin,
    browserContextId: (targetInfo as { browserContextId?: string }).browserContextId,
  }).catch(() => undefined);
  return await page.evaluate(async () => {
    try {
      // deno-lint-ignore no-explicit-any
      const api = (globalThis as any).getScreenDetails;
      if (typeof api !== "function") throw new Error("ohne getScreenDetails");
      const timeout = new Promise((_, reject) =>
        setTimeout(() => reject(new Error("timeout")), 5000)
      );
      // deno-lint-ignore no-explicit-any
      const details: any = await Promise.race([api.call(globalThis), timeout]);
      // deno-lint-ignore no-explicit-any
      const screen = details.screens.find((entry: any) => entry.isPrimary) ?? details.currentScreen;
      return {
        label: String(screen.label || "Hauptmonitor"),
        left: screen.availLeft,
        top: screen.availTop,
        detected: true,
      };
    } catch {
      return {
        label: "Bildschirm des Fensters",
        left: 0,
        top: 0,
        detected: false,
      };
    }
  });
}

const DOCK_SPACE = 100;

/** Fenster auf den Hauptmonitor, links 100 px frei; danach die Lage prüfen. */
async function placeWindow(page: Page, screen: Screen): Promise<void> {
  const session = await page.context().newCDPSession(page);
  const { windowId } = await session.send("Browser.getWindowForTarget");
  const left = screen.left + DOCK_SPACE;
  await session.send("Browser.setWindowBounds", { windowId, bounds: { windowState: "normal" } });
  await session.send("Browser.setWindowBounds", { windowId, bounds: { left, top: screen.top } });
  await page.waitForTimeout(200);
  const { bounds } = await session.send("Browser.getWindowBounds", { windowId });
  const x = await page.evaluate(() => globalThis.screenX);
  if (bounds.left !== left || x !== left) {
    throw new RunError(
      "Fenster",
      `Fenster steht bei x=${x}, erwartet x=${left} auf ${screen.label}`,
    );
  }
}

interface Session {
  browser: Browser;
  context: BrowserContext;
  page: Page;
  collector: Collector;
  screen: Screen;
}

async function openBrowser(config: Config, chrome: string): Promise<Session> {
  const { chromium } = await import(PLAYWRIGHT);
  const browser: Browser = await chromium.launch({
    executablePath: chrome,
    headless: false,
    args: ["--no-first-run", "--no-default-browser-check", `--window-position=${DOCK_SPACE},0`],
  });
  try {
    const context = await browser.newContext({
      viewport: config.viewport,
      locale: config.locale,
      colorScheme: config.colorScheme,
      reducedMotion: "reduce",
    });
    context.setDefaultTimeout(config.timeoutMs);
    // Vorbelegung nur auf der Herkunft der Basisadresse, vor jedem Skript der Seite.
    await context.addInitScript(
      ({ origin, entries }) => {
        if (location.origin !== origin) return;
        for (const [key, value] of Object.entries(entries)) localStorage.setItem(key, value);
      },
      { origin: config.baseUrl.origin, entries: config.localStorage },
    );
    const collector = new Collector(config.allowedOrigins, config.expectedErrors);
    await collector.attach(context);
    const page = await context.newPage();
    await page.goto(config.baseUrl.href, { waitUntil: "load" });
    const screen = await primaryScreen(page);
    await placeWindow(page, screen);
    return { browser, context, page, collector, screen };
  } catch (error) {
    await browser.close();
    throw error;
  }
}

// Der Wert eines fill-Schritts steht nie in einer Meldung: Er kann ein Passwort sein.
function stepLabel(step: Step): string {
  if ("goto" in step) return `goto ${step.goto}`;
  if ("click" in step) return `click ${step.click}`;
  if ("fill" in step) return `fill ${step.fill}`;
  if ("submit" in step) return `submit ${step.submit}`;
  if ("login" in step) return `login ${step.login}`;
  return `waitFor ${step.waitFor}`;
}

async function runStep(page: Page, config: Config, step: Step): Promise<void> {
  if ("goto" in step) {
    await page.goto(new URL(step.goto, config.baseUrl).href, { waitUntil: "load" });
  } else if ("click" in step) {
    await page.locator(step.click).first().click();
  } else if ("fill" in step) {
    await page.locator(step.fill).first().fill(step.value);
  } else if ("submit" in step) {
    // Wie form.requestSubmit(): mit Prüfung des Formulars und submit-Ereignis.
    await page.locator(step.submit).first().evaluate((form) =>
      (form as HTMLFormElement).requestSubmit()
    );
  } else if ("login" in step) {
    await logIn(page, config, step.login);
  } else {
    await page.locator(step.waitFor).first().waitFor({ state: "visible" });
  }
}

// ─── Anmeldung ───────────────────────────────────────────────────────────────

/** Passwörter dieses Laufs; redact entfernt sie aus jeder Meldung. */
const SECRETS = new Set<string>();

function redact(message: string): string {
  let result = message;
  for (const secret of SECRETS) result = result.split(secret).join("***");
  return result;
}

const ALPHABETS: Record<Exclude<CharClass, "symbol">, string> = {
  lower: "abcdefghijklmnopqrstuvwxyz",
  upper: "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
  digit: "0123456789",
};

/** Zufälliger Index in [0, n) ohne Verzerrung (crypto.getRandomValues). */
function randomIndex(n: number): number {
  const limit = Math.floor(0x100000000 / n) * n;
  const buffer = new Uint32Array(1);
  do crypto.getRandomValues(buffer); while (buffer[0] >= limit);
  return buffer[0] % n;
}

/** Neues Passwort nach der Regel: Länge, aus jeder verlangten Klasse mindestens ein Zeichen. */
export function newPassword(rule: Login["rule"]): string {
  const sets = rule.require.map((kind) => kind === "symbol" ? rule.symbols : ALPHABETS[kind]);
  const all = sets.join("");
  const chars = sets.map((set) => set[randomIndex(set.length)]);
  while (chars.length < rule.length) chars.push(all[randomIndex(all.length)]);
  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomIndex(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join("");
}

function fillIn(step: Step, values: Record<string, string>): Step {
  if (!("fill" in step)) return step;
  return { ...step, value: step.value.replace(PLACEHOLDERS, (_, name) => values[name] ?? "") };
}

function exists(path: string): boolean {
  try {
    Deno.lstatSync(path);
    return true;
  } catch {
    return false;
  }
}

function stalePartial(partial: string, credentials: string): HintedError {
  return new HintedError(
    `Zugangsdatei nicht geschrieben, von einem früheren Lauf liegt noch ${partial}`,
    `Hat die App das Passwort daraus übernommen, ${partial} nach ${credentials} verschieben; ` +
      "sonst löschen",
  );
}

type Accounts = Record<string, unknown>;

/** Zugangsdatei lesen; Meldungen nennen nie ihren Inhalt. */
function readAccounts(path: string): Accounts {
  let raw: unknown;
  try {
    raw = JSON.parse(Deno.readTextFileSync(path));
  } catch {
    throw new Error(`Zugangsdatei nicht lesbar oder kein gültiges JSON: ${path}`);
  }
  if (!isObject(raw)) throw new Error(`Zugangsdatei: Objekt mit Konten erwartet: ${path}`);
  return raw;
}

/**
 * Anmelden mit dem Konto aus der Zugangsdatei. Verlangt die App einen neuen Passwortwechsel,
 * steht das neue Passwort zuerst in DATEI.partial (neu angelegt, 0600); scheitert schon das,
 * ändert sich in der App nichts. Nach den Schritten des Wechsels ersetzt die Datei die alte
 * per rename. Scheitert ein Schritt, bleibt DATEI.partial stehen und die Meldung nennt es:
 * Die App kann das neue Passwort schon übernommen haben.
 */
async function logIn(page: Page, config: Config, account: string): Promise<void> {
  const login = config.login!;
  const partial = `${login.credentials}.partial`;
  // Ein liegendes .partial kann das Passwort halten, das die App inzwischen hat: dann scheiterte
  // schon die Anmeldung mit der Zugangsdatei. Darum vor dem ersten Schritt stoppen.
  if (exists(partial)) throw stalePartial(partial, login.credentials);
  const accounts = readAccounts(login.credentials);
  const entry = accounts[account];
  if (
    !isObject(entry) || typeof entry.username !== "string" || typeof entry.password !== "string"
  ) {
    throw new Error(`Konto „${account}“ fehlt in der Zugangsdatei oder hat kein username/password`);
  }
  SECRETS.add(entry.password);
  const values = { username: entry.username, password: entry.password };
  for (const step of login.steps) await runStep(page, config, fillIn(step, values));
  const done = page.locator(login.done).first();
  if (login.change) {
    const detect = page.locator(login.change.detect).first();
    await Promise.any([
      done.waitFor({ state: "visible" }),
      detect.waitFor({ state: "visible" }),
    ]).catch(() => {
      throw new Error(
        `nach der Anmeldung erschien weder ${login.done} noch ${login.change!.detect}`,
      );
    });
    if (await detect.isVisible()) {
      const next = newPassword(login.rule);
      SECRETS.add(next);
      try {
        Deno.writeTextFileSync(
          partial,
          JSON.stringify({ ...accounts, [account]: { ...entry, password: next } }, null, 2) + "\n",
          { createNew: true, mode: 0o600 },
        );
      } catch (error) {
        if (error instanceof Deno.errors.AlreadyExists) {
          throw stalePartial(partial, login.credentials);
        }
        throw new Error(`Zugangsdatei nicht geschrieben (${(error as Error).name}): ${partial}`);
      }
      try {
        for (const step of login.change.steps) {
          await runStep(page, config, fillIn(step, { ...values, newPassword: next }));
        }
      } catch (error) {
        // Bleibt stehen: Die App kann das Passwort schon übernommen haben (etwa beim Klick).
        throw new HintedError(
          (error as Error).message.split("\n")[0],
          `Neues Passwort in ${partial}, falls die App es übernommen hat`,
        );
      }
      Deno.renameSync(partial, login.credentials);
    }
  }
  await done.waitFor({ state: "visible" });
}

/**
 * Ruhephase vor der Aufnahme: Maus aus dem Bild, Schriften geladen, kurze Wartezeit.
 * Ohne networkidle: Offene SSE-Ströme hielten es sonst unbestimmt hin.
 */
async function settle(page: Page, config: Config): Promise<void> {
  await page.mouse.move(...config.settle.mouse);
  await page.evaluate(() => document.fonts.ready.then(() => undefined));
  await page.waitForTimeout(config.settle.delayMs);
}

async function capture(page: Page, shot: Shot, path: string): Promise<void> {
  if (shot.element) {
    await page.locator(shot.element).first().screenshot({ path, animations: "disabled" });
  } else {
    await page.screenshot({ path, fullPage: shot.fullPage ?? false, animations: "disabled" });
  }
}

// ─── Ausgabe ─────────────────────────────────────────────────────────────────

class Out {
  constructor(readonly theme: Theme) {}
  ok(message: string): void {
    console.log(this.theme.status("✓", redact(message), "OK"));
  }
  fail(message: string): void {
    console.error(this.theme.status("✗", redact(message), "ERR"));
  }
  hint(message: string): void {
    console.error(this.theme.hint(redact(message)));
  }
}

async function health(url: URL): Promise<string | undefined> {
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(5000) });
    await response.body?.cancel();
    return response.status < 400 ? undefined : `antwortet mit HTTP ${response.status}`;
  } catch (error) {
    return `antwortet nicht (${(error as Error).message})`;
  }
}

// ─── Modi ────────────────────────────────────────────────────────────────────

async function runShots(
  config: Config,
  chrome: string,
  workdir: string,
  out: Out,
  verbose: boolean,
) {
  if (config.healthUrl) {
    const problem = await health(config.healthUrl);
    if (problem) throw new RunError("Health", `${config.healthUrl.href} ${problem}`);
  }
  const staging = `${workdir}/shots`;
  Deno.mkdirSync(staging, { recursive: true });
  let session: Session;
  try {
    session = await openBrowser(config, chrome);
  } catch (error) {
    const where = error instanceof RunError ? error.where : "Start";
    throw new RunError(where, (error as Error).message.split("\n")[0]);
  }
  const { page, collector } = session;
  let current = { shot: "Start", step: "" };
  try {
    collector.check("Start");
    for (const [index, shot] of config.shots.entries()) {
      for (const [i, step] of shot.steps.entries()) {
        current = {
          shot: shotLabel(index, shot.name),
          step: `Schritt ${i + 1} (${stepLabel(step)})`,
        };
        if (verbose) out.ok(`${current.shot}, ${current.step}`);
        await runStep(page, config, step);
        collector.check(`${current.shot}, ${current.step}`);
      }
      current = { shot: shotLabel(index, shot.name), step: "Aufnahme" };
      await settle(page, config);
      collector.check(`${current.shot}, Aufnahme`);
      await capture(page, shot, `${staging}/${shot.name}`);
      collector.check(`${current.shot}, Aufnahme`);
    }
  } catch (error) {
    const failed = `${workdir}/failed-${current.shot.replace(/[^A-Za-z0-9._-]+/g, "_")}.png`;
    await page.screenshot({ path: failed }).catch(() => undefined);
    const where = error instanceof RunError ? error.where : `${current.shot}, ${current.step}`;
    const message = (error as Error).message.split("\n")[0];
    const hint = error instanceof HintedError ? `\n  ${error.hint}` : "";
    await session.browser.close();
    throw new RunError(where, `${message}${hint}\n  Fehlerbild: ${failed}`);
  }
  await session.browser.close();

  // Ganzer Satz oder nichts: erst jetzt in den Zielordner, je Datei über einen Zwischennamen.
  for (const shot of config.shots) {
    const partial = `${config.outputDir}/.${shot.name}.partial`;
    Deno.copyFileSync(`${staging}/${shot.name}`, partial);
    Deno.renameSync(partial, `${config.outputDir}/${shot.name}`);
  }
  for (const shot of config.shots) out.ok(`${shot.name} → ${config.outputDir}`);
}

async function doctor(config: Config, chrome: string, out: Out): Promise<boolean> {
  let healthy = true;
  out.ok(`Config: ${config.shots.length} Aufnahmen nach ${config.outputDir}`);
  out.ok(`Chrome: ${chrome}`);
  const base = await health(config.baseUrl);
  if (base) {
    out.fail(`Basisadresse ${config.baseUrl.href} ${base}`);
    healthy = false;
  } else out.ok(`Basisadresse ${config.baseUrl.href} antwortet`);
  if (config.healthUrl) {
    const problem = await health(config.healthUrl);
    if (problem) {
      out.fail(`Health-Adresse ${config.healthUrl.href} ${problem}`);
      healthy = false;
    } else out.ok(`Health-Adresse ${config.healthUrl.href} antwortet`);
  }
  if (!healthy) return false;
  try {
    const session = await openBrowser(config, chrome);
    const { screen } = session;
    out.ok(`Chrome startet: ${session.browser.version()}`);
    if (screen.detected) {
      out.ok(`Hauptmonitor: ${screen.label}`);
    } else {
      out.fail(`Hauptmonitor nicht ermittelt (getScreenDetails), genommen: ${screen.label}`);
      healthy = false;
    }
    out.ok(`Fenster auf dem Hauptmonitor, links ${DOCK_SPACE} px frei`);
    await session.browser.close();
  } catch (error) {
    out.fail(`Chrome: ${(error as Error).message.split("\n")[0]}`);
    healthy = false;
  }
  return healthy;
}

// ─── Aufruf ──────────────────────────────────────────────────────────────────

interface Options {
  mode: "plan" | "run" | "doctor";
  config: string;
  workdir?: string;
  credentials?: string;
  verbose: boolean;
}

function parseArgs(args: string[]): Options | string {
  let mode: Options["mode"] | undefined;
  let config: string | undefined;
  let workdir: string | undefined;
  let credentials: string | undefined;
  let verbose = false;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === "--plan" || arg === "--run" || arg === "--doctor") {
      if (mode) return "nur einer von --plan, --run, --doctor";
      mode = arg.slice(2) as Options["mode"];
    } else if (arg === "--config" || arg === "--workdir" || arg === "--credentials") {
      const value = args[++i];
      if (!value) return `${arg} braucht einen Wert`;
      if (arg === "--config") config = value;
      else if (arg === "--workdir") workdir = value;
      else credentials = value;
    } else if (arg === "--verbose") verbose = true;
    else return `unbekannte Option: ${arg}`;
  }
  if (!mode) return "--plan, --run oder --doctor fehlt";
  if (!config) return "--config fehlt";
  if (mode !== "plan" && !workdir) return "--workdir fehlt";
  return { mode, config, workdir, credentials, verbose };
}

export async function main(args: string[]): Promise<number> {
  const options = parseArgs(args);
  if (typeof options === "string") {
    console.error(`Fehler: ${options}`);
    console.error(
      "Aufruf: screenshots.ts --plan|--run|--doctor --config DATEI [--workdir DIR] [--credentials DATEI]",
    );
    return 2;
  }
  let config: Config;
  let chrome: string;
  try {
    config = loadConfig(options.config, options.credentials);
    chrome = findChrome(config);
  } catch (error) {
    if (!(error instanceof ConfigError)) throw error;
    if (options.mode === "plan") console.error(`  ✗ ${error.message}`);
    else new Out(Theme.load()).fail(error.message);
    return 1;
  }
  if (options.mode === "plan") {
    const port = config.baseUrl.port || (config.baseUrl.protocol === "https:" ? "443" : "80");
    console.log(`output\t${config.outputDir}`);
    console.log(`net\t${config.baseUrl.hostname}:${port}`);
    console.log(`chrome\t${chrome}`);
    if (config.login) console.log(`credentials\t${config.login.credentials}`);
    return 0;
  }
  const out = new Out(Theme.load());
  const notice = out.theme.notice();
  if (notice) console.error(notice);
  if (options.mode === "doctor") return (await doctor(config, chrome, out)) ? 0 : 1;
  try {
    await runShots(config, chrome, options.workdir!, out, options.verbose);
    return 0;
  } catch (error) {
    if (!(error instanceof RunError)) throw error;
    const [first, ...rest] = error.message.split("\n");
    out.fail(`${error.where}: ${first}`);
    for (const line of rest) out.hint(line.trim());
    out.hint(`Zielordner unverändert: ${config.outputDir}`);
    return 1;
  }
}

if (import.meta.main) Deno.exit(await main([...Deno.args]));
