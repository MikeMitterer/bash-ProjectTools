/**
 * Import-Map für das Deno-Paket @mmit/clitheme der installierten clitheme-Version.
 *
 * docs-check.ts und screenshots.ts importieren "@mmit/clitheme"; wo mod.ts liegt, nennt `clitheme export --deno`
 * (ab clitheme 0.14.0). Der Pfad wird zur Datei-URL, damit Zeichen wie #, % oder Leerzeichen
 * zum Pfad gehören, und die Map kommt als data:-URL in Base64, ohne temporäre Datei. Die
 * einzige Stelle dafür: docs-check.sh und screenshots.sh rufen dieses Modul auf, die Tests
 * importieren es.
 *
 * Aufruf: deno run --quiet --allow-run=clitheme src/deno/clitheme-map.ts
 * Ausgabe: die data:-URL für deno run --import-map=…; Exit 1 mit leerem stdout, wenn
 * clitheme fehlt, nicht starten darf oder export --deno nicht kennt.
 */

import { pathToFileURL } from "node:url";

/** Datei-URL von mod.ts aus `clitheme export --deno`; wirft, wenn das nicht geht. */
export function clithemeModule(command = ["clitheme", "export", "--deno"]): string {
  const result = new Deno.Command(command[0], { args: command.slice(1), stderr: "piped" })
    .outputSync();
  const path = new TextDecoder().decode(result.stdout).trim();
  if (!result.success || path === "") {
    throw new Error(`${command.join(" ")} scheiterte (clitheme ab 0.14.0 nötig)`);
  }
  return pathToFileURL(path).href;
}

/** Import-Map als data:-URL, die @mmit/clitheme auf module lenkt. */
export function importMap(module = clithemeModule()): string {
  // Die Datei-URL ist kodiert und damit reines ASCII, wie btoa es verlangt.
  const json = JSON.stringify({ imports: { "@mmit/clitheme": module } });
  return `data:application/json;base64,${btoa(json)}`;
}

if (import.meta.main) {
  try {
    console.log(importMap());
  } catch {
    Deno.exit(1);
  }
}
