/**
 * Ausgabe im CLI-Theme von clitheme für Deno.
 *
 * Farben und Abstände kommen aus `clitheme export --json` (CLI_THEME wählt das
 * Theme). Überschrift, Zeile, Bezeichnung · Wert, Statuszeile und Hinweis sehen
 * aus wie die gleichnamigen Helfer in BashLib cli.lib.sh (printThemeHeading,
 * printThemeRow, printThemeValue, printThemeStatus, printThemeHint), die auch
 * make.lib.sh für Makefiles nutzt. Dazu Prüfzeile und Handlungshinweis für
 * Prüfwerkzeuge wie docs-check; sie brechen Wörter um, damit keine Zeile breiter
 * wird als THEME_WIDTH_HELP. Farben nur am Terminal, ohne NO_COLOR und ohne
 * TERM=dumb; sonst die Zeilen ohne Escape-Folgen, mit denselben Abständen.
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
  THEME_WIDTH_HELP: number;
  THEME_GROUP_SPACING: number;
  [name: string]: string | number;
}

export interface LoadOptions {
  /** Befehl für den Export, Standard `clitheme export --json` (für Tests ersetzbar). */
  command?: string[];
  /** Farben erzwingen oder abschalten; ohne Angabe wie BashLib (Terminal, NO_COLOR, TERM). */
  color?: boolean;
  /** Lange Zeilen umbrechen; ohne Angabe nur am Terminal, damit Pipes jede Meldung am Stück sehen. */
  wrap?: boolean;
}

const RESET = "\x1b[0m";
// deno-lint-ignore no-control-regex -- Escape-Folgen sind genau, was hier entfernt wird.
const ANSI = /\x1b\[[0-9;]*m/g;

/** Teil einer Zeile; ohne Rolle ungefärbt. */
export interface Piece {
  text: string;
  role?: Role;
}

/** Wort in einer Zeile; `glue`: Teil des vorigen Worts, ohne Leerzeichen davor. */
interface Word extends Piece {
  glue: boolean;
}

/**
 * Teilt ein Wort in Stücke von höchstens `room` Zeichen, bevorzugt nach „/“ oder „,“
 * (Pfade, Pfadlisten), sonst mitten im Wort.
 */
function splitWord(word: string, room: number): string[] {
  const parts: string[] = [];
  for (const segment of word.match(/[^/,]*[/,]|[^/,]+$/g) ?? [word]) {
    const chars = [...segment];
    for (let at = 0; at < chars.length; at += room) parts.push(chars.slice(at, at + room).join(""));
  }
  return parts;
}

/** Breite ohne Escape-Folgen, Umlaute und Pfeile als ein Zeichen. */
function visible(text: string): number {
  return [...plain(text)].length;
}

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
  readonly wrap: boolean;
  #noticeShown = false;

  constructor(values: ThemeValues, color: boolean, wrap = true) {
    this.values = values;
    this.color = color;
    this.wrap = wrap;
  }

  /** Theme aus clitheme; `color` wie BashLib, wenn nicht angegeben. */
  static load(options: LoadOptions = {}): Theme {
    return new Theme(
      loadValues(options.command),
      options.color ?? colorWanted(),
      options.wrap ?? Deno.stdout.isTerminal(),
    );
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

  /** Überschrift (printThemeHeading): Leerzeilen davor aus THEME_GROUP_SPACING; bricht um wie flow. */
  heading(text: string): string {
    const spacing = Math.max(0, Number(this.values.THEME_GROUP_SPACING) || 0);
    const indent = this.values.THEME_INDENT_GROUP;
    return "\n".repeat(spacing) + indent +
      this.flow([{ text, role: "GROUP" }], indent.length, indent.length);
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
    return this.values.THEME_INDENT_GROUP +
      this.style(`${symbol} ${message}`, Theme.statusRole(role));
  }

  /** Rolle einer Statuskurzform: OK, WARN und ERR wie bei printThemeStatus. */
  static statusRole(role: StatusRole): Role {
    return role === "OK"
      ? "SUCCESS"
      : role === "WARN"
      ? "WARNING"
      : role === "ERR"
      ? "DANGER"
      : role;
  }

  /** Größte Zeilenbreite: THEME_WIDTH_HELP, am Terminal höchstens dessen Spalten; ohne wrap unbegrenzt. */
  lineWidth(): number {
    if (!this.wrap) return Infinity;
    const help = Number(this.values.THEME_WIDTH_HELP) || 120;
    if (!Deno.stdout.isTerminal()) return help;
    try {
      return Math.min(help, Deno.consoleSize().columns);
    } catch {
      return help;
    }
  }

  /**
   * Teile ab Spalte `start` als Fließtext; was nicht mehr in die Zeile passt, kommt in
   * Folgezeilen ab Spalte `follow`. Gebrochen wird an Leerzeichen; ein Wort, das auch in
   * einer Folgezeile keinen Platz hat (etwa ein langer Pfad), wird nach „/“ oder „,“
   * geteilt, notfalls mitten im Wort. Jede Zeile färbt gleiche Rollen am Stück.
   */
  flow(pieces: Piece[], start: number, follow: number): string {
    const width = this.lineWidth();
    const room = Math.max(1, width - follow);
    const lines: Word[][] = [[]];
    let column = start;
    for (const { text, role } of pieces) {
      for (const word of plain(text).split(" ").filter(Boolean)) {
        const parts = visible(word) > room ? splitWord(word, room) : [word];
        parts.forEach((part, index) => {
          const line = lines[lines.length - 1];
          const glue = index > 0;
          const need = (line.length && !glue ? 1 : 0) + visible(part);
          if (line.length && column + need > width) {
            lines.push([{ text: part, role, glue: false }]);
            column = follow + visible(part);
            return;
          }
          line.push({ text: part, role, glue });
          column += need;
        });
      }
    }
    return lines.map((line) => this.#runs(line)).join(`\n${" ".repeat(follow)}`);
  }

  /** Wörter einer Zeile, gleiche Rollen am Stück gefärbt; geteilte Wörter ohne Leerzeichen. */
  #runs(words: Word[]): string {
    let text = "";
    let run = "";
    let role: Role | undefined;
    const flush = () => {
      text += role ? this.style(run, role) : run;
      run = "";
    };
    words.forEach((word, index) => {
      const gap = index === 0 || word.glue ? "" : " ";
      if (index > 0 && word.role !== role) {
        flush();
        text += gap;
        run = word.text;
      } else run += gap + word.text;
      role = word.role;
    });
    flush();
    return text;
  }

  /**
   * Prüfzeile „✓ Name   Detail · Zusatz“: Zeichen in der Statusrolle, Name in TARGET auf
   * `width` Zeichen aufgefüllt, Detail in `role`, Zusatz in HINT. Passt das nicht in eine
   * Zeile, steht der Zusatz ohne „·“ in einer eigenen Zeile unter dem Detail, und zu langes
   * Detail bricht um. Bleiben neben dem Namen keine 20 Spalten, beginnt das Detail in der
   * Zeile darunter, eingerückt unter dem Namen.
   */
  check(
    symbol: string,
    status: StatusRole,
    name: string,
    width: number,
    detail: string,
    role: Role = "DESC",
    extra = "",
  ): string {
    const indent = this.values.THEME_INDENT_GROUP;
    const nameColumn = indent.length + visible(symbol) + 1;
    const column = nameColumn + Math.max(width, visible(name)) + 3;
    const narrow = this.lineWidth() - column < 20;
    const start = narrow ? nameColumn + 2 : column;
    const symbolText = `${indent}${this.style(symbol, Theme.statusRole(status))} `;
    const head = narrow
      ? symbolText + this.flow([{ text: name, role: "TARGET" }], nameColumn, start) +
        `\n${" ".repeat(start)}`
      : symbolText + this.style(name, "TARGET") +
        " ".repeat(column - nameColumn - visible(name));
    const whole = start + visible(detail) + (extra ? 3 + visible(extra) : 0);
    if (!extra || whole <= this.lineWidth()) {
      const pieces: Piece[] = [{ text: detail, role }];
      if (extra) pieces.push({ text: "·" }, { text: extra, role: "HINT" });
      return head + this.flow(pieces, start, start);
    }
    return head + this.flow([{ text: detail, role }], start, start) + "\n" +
      " ".repeat(start) + this.flow([{ text: extra, role: "HINT" }], start, start);
  }

  /**
   * Handlungshinweis „→ Text“ in HINT, eingerückt mit THEME_INDENT_HINT oder `indent`;
   * ein Befehl zum Kopieren steht ungebrochen in der Zeile darunter, in ACCENT.
   */
  advice(
    text: string,
    command = "",
    indent = this.values.THEME_INDENT_HINT,
  ): string {
    const follow = indent.length + 2;
    const advice = indent +
      this.flow([{ text: `→ ${text}`, role: "HINT" }], indent.length, follow);
    return command ? `${advice}\n${" ".repeat(follow)}${this.style(command, "ACCENT")}` : advice;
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
