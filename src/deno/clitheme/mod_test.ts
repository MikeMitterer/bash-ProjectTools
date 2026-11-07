/**
 * Tests des Packages; laufen ohne ProjectTools (deno test in diesem Ordner).
 */
import { loadValues, plain, Theme, type ThemeValues } from "./mod.ts";

/** Werte wie aus `clitheme export --json` für das Theme classic. */
const CLASSIC: ThemeValues = {
  THEME_NAME: "classic",
  THEME_NOTICE: "",
  THEME_COLOR_GROUP: "\x1b[1;38;5;11m",
  THEME_COLOR_TARGET: "\x1b[38;5;33m",
  THEME_COLOR_DESC: "\x1b[38;5;10m",
  THEME_COLOR_VALUE: "\x1b[38;5;10m",
  THEME_COLOR_HINT: "\x1b[2m",
  THEME_COLOR_SUCCESS: "\x1b[38;5;10m",
  THEME_COLOR_WARNING: "\x1b[38;5;208m",
  THEME_COLOR_DANGER: "\x1b[1;38;5;196m",
  THEME_COLOR_SERVER: "\x1b[38;5;13m",
  THEME_INDENT_GROUP: "  ",
  THEME_INDENT_TARGET: "       ",
  THEME_INDENT_HINT: "       ",
  THEME_WIDTH_TARGET: 21,
  THEME_COLUMN_GAP: 2,
  THEME_GROUP_SPACING: 1,
};

function assertEquals(actual: unknown, expected: unknown, message = ""): void {
  if (actual !== expected) {
    throw new Error(
      `${message}\nerwartet: ${JSON.stringify(expected)}\nwar:      ${JSON.stringify(actual)}`,
    );
  }
}

Deno.test("Überschrift: Leerzeile davor, Einrückung der Gruppe, Rolle GROUP", () => {
  const theme = new Theme(CLASSIC, true);
  assertEquals(theme.heading("Links"), "\n  \x1b[1;38;5;11mLinks\x1b[0m");
  assertEquals(new Theme(CLASSIC, false).heading("Links"), "\n  Links");
});

Deno.test("Bezeichnung · Wert: Spalte aus WIDTH_TARGET und COLUMN_GAP, Umlaute zählen als ein Zeichen", () => {
  const theme = new Theme(CLASSIC, false);
  assertEquals(theme.value("Prüfen", "make check"), `       Prüfen${" ".repeat(17)}make check`);
  assertEquals(
    theme.value("eine sehr lange Beschriftung", "x"),
    `       eine sehr lange Beschriftung\n       ${" ".repeat(23)}x`,
  );
});

Deno.test("Statuszeile: Kurzformen OK, WARN, ERR wählen SUCCESS, WARNING, DANGER", () => {
  const theme = new Theme(CLASSIC, true);
  assertEquals(theme.status("✓", "frei", "OK"), "  \x1b[38;5;10m✓ frei\x1b[0m");
  assertEquals(theme.status("✗", "belegt", "ERR"), "  \x1b[1;38;5;196m✗ belegt\x1b[0m");
  assertEquals(new Theme(CLASSIC, false).status("⚠", "alt", "WARN"), "  ⚠ alt");
});

Deno.test("Ohne Farben keine Escape-Folgen, auch nicht aus dem Text selbst", () => {
  const theme = new Theme(CLASSIC, false);
  assertEquals(theme.hint("\x1b[31mmake setup\x1b[0m"), "       make setup");
  assertEquals(plain(theme.row("a", "b")), theme.row("a", "b"));
});

Deno.test("Hinweis von clitheme nur einmal", () => {
  const theme = new Theme({ ...CLASSIC, THEME_NOTICE: "Theme fehlt\nclitheme install" }, false);
  assertEquals(theme.notice(), "  ⚠ Theme fehlt\n       clitheme install");
  assertEquals(theme.notice(), "");
});

Deno.test("loadValues liest das JSON des Exports", () => {
  const values = loadValues([
    "deno",
    "eval",
    `console.log(JSON.stringify(${JSON.stringify({ ...CLASSIC, THEME_NAME: "stub" })}))`,
  ]);
  assertEquals(values.THEME_NAME, "stub");
  assertEquals(values.THEME_WIDTH_TARGET, 21);
});

Deno.test("loadValues meldet ein scheiterndes clitheme", () => {
  let message = "";
  try {
    loadValues(["deno", "eval", "Deno.exit(3)"]);
  } catch (error) {
    message = (error as Error).message;
  }
  assertEquals(message.startsWith("clitheme export --json scheiterte"), true, message);
});
