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
  THEME_COLOR_ACCENT: "\x1b[38;5;14m",
  THEME_COLOR_SUCCESS: "\x1b[38;5;10m",
  THEME_COLOR_WARNING: "\x1b[38;5;208m",
  THEME_COLOR_DANGER: "\x1b[1;38;5;196m",
  THEME_COLOR_SERVER: "\x1b[38;5;13m",
  THEME_INDENT_GROUP: "  ",
  THEME_INDENT_TARGET: "       ",
  THEME_INDENT_HINT: "       ",
  THEME_WIDTH_TARGET: 21,
  THEME_COLUMN_GAP: 2,
  THEME_WIDTH_HELP: 120,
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
  assertEquals(
    theme.value("Prüfen", "make check"),
    `       Prüfen${" ".repeat(17)}make check`,
  );
  assertEquals(
    theme.value("eine sehr lange Beschriftung", "x"),
    `       eine sehr lange Beschriftung\n       ${" ".repeat(23)}x`,
  );
});

Deno.test("Statuszeile: Kurzformen OK, WARN, ERR wählen SUCCESS, WARNING, DANGER", () => {
  const theme = new Theme(CLASSIC, true);
  assertEquals(theme.status("✓", "frei", "OK"), "  \x1b[38;5;10m✓ frei\x1b[0m");
  assertEquals(
    theme.status("✗", "belegt", "ERR"),
    "  \x1b[1;38;5;196m✗ belegt\x1b[0m",
  );
  assertEquals(new Theme(CLASSIC, false).status("⚠", "alt", "WARN"), "  ⚠ alt");
});

Deno.test("Prüfzeile: Zeichen in der Statusrolle, Name in TARGET, Detail in seiner Rolle, Zusatz in HINT", () => {
  const theme = new Theme(CLASSIC, true);
  assertEquals(
    theme.check("✓", "OK", "README.md", 12, "in Ordnung", "DESC", "Vorlage"),
    "  \x1b[38;5;10m✓\x1b[0m \x1b[38;5;33mREADME.md\x1b[0m      " +
      "\x1b[38;5;10min Ordnung\x1b[0m · \x1b[2mVorlage\x1b[0m",
  );
  assertEquals(
    new Theme(CLASSIC, false).check("✗", "ERR", "a.md", 6, "fehlt", "DANGER"),
    "  ✗ a.md     fehlt",
  );
});

Deno.test("Prüfzeile: zu breit, dann Zusatz in eigener Zeile und Wörter umbrochen unter der Detailspalte, keine Zeile breiter als THEME_WIDTH_HELP", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 40 }, false);
  const text = theme.check(
    "?",
    "WARN",
    "a.md → b.md",
    11,
    "Basis geändert 2026-11-12",
    "WARNING",
    "Beschreibung der Abhängigkeit",
  );
  const lines = text.split("\n");
  assertEquals(lines[0], "  ? a.md → b.md   Basis geändert", text);
  assertEquals(lines[2], `${" ".repeat(18)}Beschreibung der`, text);
  for (const line of lines.slice(1)) {
    assertEquals(line.startsWith(" ".repeat(18)), true, text);
  }
  for (const line of lines) assertEquals([...line].length <= 40, true, text);
  assertEquals(
    lines.join(" ").replace(/\s+/g, " ").trim(),
    "? a.md → b.md Basis geändert 2026-11-12 Beschreibung der Abhängigkeit",
  );
});

Deno.test("Handlungshinweis: Pfeil unter der Zeile in HINT, Befehl ungebrochen in eigener Zeile in ACCENT", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 30 }, true);
  assertEquals(
    theme.advice(
      "Nichts zu tun:",
      "docs-check.sh --ack docs/ein-langer-pfad.md",
    ),
    "       \x1b[2m→ Nichts zu tun:\x1b[0m\n" +
      "         \x1b[38;5;14mdocs-check.sh --ack docs/ein-langer-pfad.md\x1b[0m",
  );
  assertEquals(
    new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 30 }, false).advice(
      "Datei anlegen und committen oder Eintrag korrigieren.",
    ),
    "       → Datei anlegen und\n         committen oder\n         Eintrag korrigieren.",
  );
});

Deno.test("Prüfzeile: neben dem Namen keine 20 Spalten, dann Detail eingerückt in der Zeile darunter", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 30 }, false);
  assertEquals(
    theme.check("✓", "OK", "ein/sehr/langer/pfad.md", 23, "in Ordnung"),
    "  ✓ ein/sehr/langer/pfad.md\n      in Ordnung",
  );
});

Deno.test("Fließtext: ein Pfad länger als die Zeile bricht nach „/“, keine Zeile breiter als THEME_WIDTH_HELP", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 40 }, false);
  const path = "docs/handbuch/kapitel-zwei/abschnitte/einrichtung/ueberblick.md";
  const text = theme.check("✓", "OK", path, 0, "in Ordnung");
  const lines = text.split("\n");
  for (const line of lines) assertEquals([...line].length <= 40, true, text);
  assertEquals(lines[0], "  ✓ docs/handbuch/kapitel-zwei/", text);
  assertEquals(lines.slice(0, -1).map((line) => line.trim()).join("").slice(2), path, text);
  assertEquals(lines[lines.length - 1], "      in Ordnung", text);
});

Deno.test("Fließtext: ein Wort ohne „/“ und „,“ wird mitten im Wort geteilt", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 20 }, false);
  assertEquals(
    theme.flow([{ text: "a".repeat(50) }], 0, 0),
    `${"a".repeat(20)}\n${"a".repeat(20)}\n${"a".repeat(10)}`,
  );
});

Deno.test("Überschrift: zu breit, dann umbrochen unter der Einrückung der Gruppe", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 30 }, false);
  assertEquals(
    theme.heading("Abhängige Dokumente: 16 laut .docs-check.conf.sh"),
    "\n  Abhängige Dokumente: 16 laut\n  .docs-check.conf.sh",
  );
});

Deno.test("Ohne wrap bleibt jede Prüfzeile eine Zeile, auch über THEME_WIDTH_HELP", () => {
  const theme = new Theme({ ...CLASSIC, THEME_WIDTH_HELP: 20 }, false, false);
  assertEquals(
    theme.check("✓", "OK", "a.md", 4, "eine lange Beschreibung ohne Umbruch"),
    "  ✓ a.md   eine lange Beschreibung ohne Umbruch",
  );
});

Deno.test("Ohne Farben keine Escape-Folgen, auch nicht aus dem Text selbst", () => {
  const theme = new Theme(CLASSIC, false);
  assertEquals(theme.hint("\x1b[31mmake setup\x1b[0m"), "       make setup");
  assertEquals(plain(theme.row("a", "b")), theme.row("a", "b"));
});

Deno.test("Hinweis von clitheme nur einmal", () => {
  const theme = new Theme({
    ...CLASSIC,
    THEME_NOTICE: "Theme fehlt\nclitheme install",
  }, false);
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
