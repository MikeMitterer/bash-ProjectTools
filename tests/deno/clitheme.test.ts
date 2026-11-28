/**
 * docs-check gibt über das Deno-Paket @mmit/clitheme der installierten clitheme-Version
 * dieselben Zeilen aus wie cli.lib.sh von CLITheme im selben Theme, so wie die Bash-Werkzeuge
 * daneben; Einrückung und Abstände nimmt es aus dem Theme.
 *
 * Braucht clitheme ab 0.14.0 samt Bash-Libs (CLI_LIBS, im Makefile aus .tools/); Voraussetzung.
 */
import { clithemeModule, importMap } from "../../src/deno/clitheme-map.ts";

// Dasselbe Paket, das docs-check über die Import-Map bekommt.
const { Theme } = await import(clithemeModule());
const IMPORT_MAP = importMap();

function assertEquals(actual: unknown, expected: unknown, message = ""): void {
  if (actual !== expected) {
    throw new Error(
      `${message}\nerwartet: ${JSON.stringify(expected)}\nwar:      ${JSON.stringify(actual)}`,
    );
  }
}

/** Dieselben Zeilen über cli.lib.sh; `pty` führt sie in einem Terminal aus (Farben an). */
function viaCliLib(pty: boolean): string {
  const script = [
    '. "${CLI_LIBS}/cli.lib.sh"',
    'printThemeHeading "Links"',
    'printThemeValue "Repository" "https://example.org/repo"',
    'printThemeValue "Prüfen" "make check"',
    'printThemeRow "eine sehr lange Beschriftung" "Beschreibung"',
    'printThemeStatus "✓" "Port frei" OK',
    'printThemeStatus "⚠" "Hinweis" WARN',
    'printThemeStatus "✗" "Problem" ERR',
    'printThemeHint "make setup"',
  ].join("\n");
  const command = pty
    // NO_COLOR aus der Umgebung des Prüflaufs darf die Farben im Terminal nicht abschalten.
    ? new Deno.Command("script", {
      args: ["-q", "/dev/null", "env", "-u", "NO_COLOR", "bash", "-c", script],
    })
    : new Deno.Command("bash", { args: ["-c", script], env: { NO_COLOR: "1" } });
  const output = command.outputSync();
  if (!output.success) throw new Error(new TextDecoder().decode(output.stderr));
  // script schreibt CRLF und am Anfang das Echo des Dateiendes (^D und zwei Backspaces).
  const text = new TextDecoder().decode(output.stdout).replaceAll("\r\n", "\n");
  return text.startsWith("^D\b\b") ? text.slice(4) : text;
}

/** Dieselben Zeilen über das Deno-Package. */
function viaPackage(color: boolean): string {
  const theme = Theme.load({ color });
  return [
    theme.heading("Links"),
    theme.value("Repository", "https://example.org/repo"),
    theme.value("Prüfen", "make check"),
    theme.row("eine sehr lange Beschriftung", "Beschreibung"),
    theme.status("✓", "Port frei", "OK"),
    theme.status("⚠", "Hinweis", "WARN"),
    theme.status("✗", "Problem", "ERR"),
    theme.hint("make setup"),
  ].join("\n") + "\n";
}

Deno.test("ohne Farben: byte-gleich mit cli.lib.sh von CLITheme", () => {
  assertEquals(viaPackage(false), viaCliLib(false));
});

Deno.test("mit Farben (Terminal): byte-gleich mit cli.lib.sh von CLITheme", () => {
  assertEquals(viaPackage(true), viaCliLib(true));
});

const DOCS_CHECK = new URL("../../src/deno/docs-check.ts", import.meta.url).pathname;
const REPO = new URL("../../", import.meta.url).pathname;

Deno.test("docs-check.ts hat keine festen ANSI-Codes mehr, nur Rollen des Themes", () => {
  const source = Deno.readTextFileSync(DOCS_CHECK);
  const found = [/\\x1b/, /\\u001b/, /paint\("\d/, /\[[0-9;]+m/].filter((pattern) =>
    pattern.test(source)
  );
  assertEquals(found.map(String).join(" "), "", "feste Escape-Folgen in docs-check.ts");
});

// Einrückungen des Stubs: nur Leerzeichen, wie clitheme sie annimmt, aber breiter als classic.
const GROUP = " ".repeat(5);
const HINT = " ".repeat(11);

/** Startet docs-check mit einem clitheme-Stub, der GROUP und HINT als Einrückung meldet. */
function docsCheckWithStub(...args: string[]): string {
  const stubs = Deno.makeTempDirSync({ prefix: "clitheme-stub-" });
  try {
    Deno.writeTextFileSync(
      `${stubs}/clitheme`,
      `#!/bin/sh\necho '${
        JSON.stringify({
          THEME_NAME: "stub",
          THEME_NOTICE: "",
          THEME_INDENT_GROUP: GROUP,
          THEME_INDENT_TARGET: "    ",
          THEME_INDENT_HINT: HINT,
          THEME_WIDTH_TARGET: 21,
          THEME_COLUMN_GAP: 2,
          THEME_GROUP_SPACING: 0,
        })
      }'\n`,
    );
    Deno.chmodSync(`${stubs}/clitheme`, 0o755);
    const output = new Deno.Command("deno", {
      args: [
        "run",
        `--import-map=${IMPORT_MAP}`,
        "--allow-read",
        "--allow-run=git,clitheme",
        "--allow-env=TERM",
        DOCS_CHECK,
        "--root",
        REPO,
        ...args,
      ],
      env: { PATH: `${stubs}:${Deno.env.get("PATH")}` },
    }).outputSync();
    return new TextDecoder().decode(output.stdout);
  } finally {
    Deno.removeSync(stubs, { recursive: true });
  }
}

Deno.test("docs-check nimmt Einrückung und Abstand aus clitheme (Stub statt Theme-Datei)", () => {
  const text = docsCheckWithStub("--require", "./fehlt-hier.md", "README.md");
  assertEquals(text.startsWith(`${GROUP}Dokumentprüfung: 1 Dokument`), true, text);
  assertEquals(text.includes(`\n${GROUP}✓ README.md`), true, text);
  // Der Rat steht unter seiner Zeile, eingerückt mit THEME_INDENT_HINT des Themes (T-70).
  const lines = text.split("\n");
  const row = lines.find((line) => line.startsWith(`${GROUP}✗ ./fehlt-hier.md`)) ?? "";
  const advice = lines[lines.indexOf(row) + 1] ?? "";
  assertEquals(advice.startsWith(`${HINT}→ Datei anlegen`), true, text);
});

Deno.test("Ratschläge zu Befunden im Dokument rücken mit THEME_INDENT_HINT ein", () => {
  const text = docsCheckWithStub("--forbid", "ProjectTools", "README.md");
  const lines = text.split("\n");
  const finding = lines.findIndex((line) => line.startsWith(`${GROUP}Problem `));
  assertEquals(finding >= 0, true, text);
  assertEquals(lines[finding + 1].startsWith(`${HINT}→ `), true, text);
});

Deno.test("docs-check --ack rückt wie die übrigen Statuszeilen aus dem Theme ein", () => {
  const text = docsCheckWithStub("--depends-hint", "README.md|README.de.md|30", "--ack", "nix.md");
  assertEquals(text.includes(`${GROUP}? nix.md   nichts zu quittieren`), true, text);
});

Deno.test("Import-Map findet das Paket auch in einem Ordner mit #, % und Leerzeichen", () => {
  const root = Deno.makeTempDirSync({ prefix: "clitheme-map-" });
  try {
    // Kopie des installierten Pakets an einem Ort, wie ihn pipx unter einem solchen Home anlegt.
    const source = new URL(".", clithemeModule()).pathname;
    const target = `${root}/install #1 %20 "q"`;
    Deno.mkdirSync(target);
    for (const entry of Deno.readDirSync(source)) {
      if (entry.isFile) Deno.copyFileSync(`${source}${entry.name}`, `${target}/${entry.name}`);
    }
    const app = `${root}/app.ts`;
    Deno.writeTextFileSync(
      app,
      'import { plain } from "@mmit/clitheme";\nconsole.log(plain("ok"));\n',
    );
    // Dasselbe wie `clitheme export --deno`, nur mit dem Pfad der Kopie.
    const map = importMap(
      clithemeModule(["bash", "-c", 'printf "%s\\n" "$0"', `${target}/mod.ts`]),
    );
    const output = new Deno.Command("deno", {
      args: ["run", "--no-remote", `--import-map=${map}`, app],
    }).outputSync();
    const log = new TextDecoder().decode(output.stdout) + new TextDecoder().decode(output.stderr);
    assertEquals(log, "ok\n", log);
  } finally {
    Deno.removeSync(root, { recursive: true });
  }
});
