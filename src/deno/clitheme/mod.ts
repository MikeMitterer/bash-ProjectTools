/**
 * Ausgabe im CLI-Theme von clitheme für Deno.
 *
 * Farben und Abstände kommen aus `clitheme export --json` (CLI_THEME wählt das
 * Theme). Überschrift, Zeile, Bezeichnung · Wert, Statuszeile und Hinweis sehen
 * aus wie die gleichnamigen Helfer in BashLib cli.lib.sh (printThemeHeading,
 * printThemeRow, printThemeValue, printThemeStatus, printThemeHint), die auch
 * make.lib.sh für Makefiles nutzt. Farben nur am Terminal, ohne NO_COLOR und
 * ohne TERM=dumb; sonst die Zeilen ohne Escape-Folgen, mit denselben Abständen.
 *
 * Das Package hängt nur von Deno und clitheme ab und lässt sich so, wie es ist,
 * in ein eigenes Repo auslagern. Berechtigungen: --allow-run=clitheme, für
 * TERM=dumb zusätzlich --allow-env=TERM (ohne gilt TERM als nicht dumb).
 */

/** Farbrollen von clitheme, als THEME_COLOR_<ROLLE> im Export. */
export type Role =
  | "GROUP"
  | "TARGET"
  | "DESC"
  | "VALUE"
  | "HINT"
  | "ACCENT"
  | "SUCCESS"
  | "WARNING"
  | "DANGER"
  | "SERVER";

/** Kurzformen der Statusrollen wie bei printThemeStatus (OK, WARN, ERR). */
export type StatusRole = Role | "OK" | "WARN" | "ERR";

/** Werte aus `clitheme export --json`; Farben als Escape-Folgen, Abstände als Zahlen. */
export interface ThemeValues {
  THEME_NAME: string;
  THEME_NOTICE: string;
  THEME_INDENT_GROUP: string;
  THEME_INDENT_TARGET: string;
  THEME_INDENT_HINT: string;
  THEME_WIDTH_TARGET: number;
  THEME_COLUMN_GAP: number;
  THEME_GROUP_SPACING: number;
  [name: string]: string | number;
}

export interface LoadOptions {
  /** Befehl für den Export, Standard `clitheme export --json` (für Tests ersetzbar). */
  command?: string[];
  /** Farben erzwingen oder abschalten; ohne Angabe wie BashLib (Terminal, NO_COLOR, TERM). */
  color?: boolean;
}

const RESET = "\x1b[0m";
// deno-lint-ignore no-control-regex -- Escape-Folgen sind genau, was hier entfernt wird.
const ANSI = /\x1b\[[0-9;]*m/g;

/** Text ohne Farb-Escape-Folgen. */
export function plain(text: string): string {
  return text.replace(ANSI, "");
}

/** Farben wie themeStyle in BashLib: nur am Terminal, ohne NO_COLOR, ohne TERM=dumb. */
export function colorWanted(): boolean {
  if (!Deno.stdout.isTerminal() || Deno.noColor) return false;
  const term = Deno.permissions.querySync({ name: "env", variable: "TERM" }).state === "granted"
    ? Deno.env.get("TERM")
    : undefined;
  return term !== "dumb";
}

/** Liest das Theme mit `clitheme export --json`; clitheme ist Voraussetzung. */
export function loadValues(command = ["clitheme", "export", "--json"]): ThemeValues {
  let output: Deno.CommandOutput;
  try {
    output = new Deno.Command(command[0], { args: command.slice(1), stderr: "piped" })
      .outputSync();
  } catch (error) {
    throw new Error(`clitheme fehlt oder ist nicht ausführbar: ${(error as Error).message}`);
  }
  if (!output.success) {
    const reason = new TextDecoder().decode(output.stderr).trim();
    throw new Error(`clitheme export --json scheiterte${reason ? `: ${reason}` : ""}`);
  }
  return JSON.parse(new TextDecoder().decode(output.stdout)) as ThemeValues;
}

/** Ausgabe im Theme; jede Methode liefert eine fertige Zeile ohne abschließenden Zeilenumbruch. */
export class Theme {
  readonly values: ThemeValues;
  readonly color: boolean;
  #noticeShown = false;

  constructor(values: ThemeValues, color: boolean) {
    this.values = values;
    this.color = color;
  }

  /** Theme aus clitheme; `color` wie BashLib, wenn nicht angegeben. */
  static load(options: LoadOptions = {}): Theme {
    return new Theme(loadValues(options.command), options.color ?? colorWanted());
  }

  /** Escape-Folge einer Rolle; leer, wenn das Theme keine Farbe dafür hat. */
  code(role: Role): string {
    const value = this.values[`THEME_COLOR_${role}`];
    return typeof value === "string" ? value : "";
  }

  /** Text in einer Rolle (themeStyle); ohne Farben ohne Escape-Folgen. */
  style(text: string, role: Role): string {
    const code = this.code(role);
    return this.color && code ? `${code}${text}${RESET}` : plain(text);
  }

  /** Teil eines farbigen Texts (themeInline): Rolle, danach zurück zu `back`. */
  inline(text: string, role: Role, back = ""): string {
    const code = this.code(role);
    return this.color && code ? `${code}${text}${RESET}${back}` : text;
  }

  /** Markierung wie [Maintainer] (themeMark). */
  mark(text: string, back: Role = "DESC"): string {
    return this.inline(text, "SERVER", this.color ? this.code(back) : "");
  }

  /** Überschrift (printThemeHeading): Leerzeilen davor aus THEME_GROUP_SPACING. */
  heading(text: string): string {
    const spacing = Math.max(0, Number(this.values.THEME_GROUP_SPACING) || 0);
    return "\n".repeat(spacing) + this.values.THEME_INDENT_GROUP + this.style(text, "GROUP");
  }

  /** Zeile Beschriftung · Beschreibung (printThemeRow); `extra` verbreitert die erste Spalte. */
  row(label: string, text: string, extra = 0, role: Role = "DESC"): string {
    const width = Number(this.values.THEME_WIDTH_TARGET) + extra;
    const gap = Math.max(1, Number(this.values.THEME_COLUMN_GAP) || 0);
    const indent = this.values.THEME_INDENT_TARGET;
    const length = [...plain(label)].length;
    const head = indent + this.style(label, "TARGET");
    const padding = length > width
      ? `\n${indent}${" ".repeat(width + gap)}`
      : " ".repeat(width - length + gap);
    return head + padding + this.style(text, role);
  }

  /** Zeile Bezeichnung · Wert (printThemeValue); der Wert in der Rolle VALUE. */
  value(label: string, value: string): string {
    return this.row(label, value, 0, "VALUE");
  }

  /** Statuszeile „✓ Text“ (printThemeStatus) in der Rolle, etwa OK, WARN oder ERR. */
  status(symbol: string, message: string, role: StatusRole): string {
    const resolved: Role = role === "OK"
      ? "SUCCESS"
      : role === "WARN"
      ? "WARNING"
      : role === "ERR"
      ? "DANGER"
      : role;
    return this.values.THEME_INDENT_GROUP + this.style(`${symbol} ${message}`, resolved);
  }

  /** Hinweiszeile (printThemeHint), etwa der nächste Befehl. */
  hint(text: string): string {
    return this.values.THEME_INDENT_HINT + this.style(text, "HINT");
  }

  /**
   * Meldung von clitheme (THEME_NOTICE) einmal, wie themeNotice: erste Zeile mit ⚠,
   * der Rest als Hinweis. Leer, wenn es keine gibt oder sie schon gezeigt wurde.
   */
  notice(): string {
    const notice = this.values.THEME_NOTICE;
    if (!notice || this.#noticeShown) return "";
    this.#noticeShown = true;
    const [first, ...rest] = notice.split("\n");
    return `${this.values.THEME_INDENT_GROUP}⚠ ${first}\n${this.values.THEME_INDENT_HINT}${
      rest.join("\n")
    }`;
  }
}
