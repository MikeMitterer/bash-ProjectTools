/**
 * Tests für src/deno/screenshots.ts über den Einstieg src/bash/screenshots.sh, also mit den
 * Deno-Rechten wie im Einsatz. Eine lokale Testseite (Deno.serve auf 127.0.0.1) liefert eine
 * Seite mit offener SSE-Verbindung, eine Health-Adresse und Seiten mit Fehlern; Chrome
 * startet echt und sichtbar.
 *
 * Aufruf: deno test --allow-read --allow-write --allow-run=bash,deno --allow-net=127.0.0.1
 *   tests/deno/screenshots.test.ts
 */

const SCRIPT = new URL("../../src/bash/screenshots.sh", import.meta.url).pathname;

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(message);
}

const PAGE = `<!doctype html><html><head><title>Test</title></head><body style="margin:0">
<main><h1>Start</h1><button id="open">Details</button>
<section id="detail" hidden style="width:320px;height:180px;background:#5b2a86;color:#fff">Detail</section>
</main>
<script>
  document.getElementById("open").onclick = () => document.getElementById("detail").hidden = false;
  new EventSource("/events").onmessage = (event) => document.title = event.data;
  document.body.dataset.locale = localStorage.getItem("demo.locale") || "";
</script></body></html>`;

/** Testseite: /, /events (SSE, bleibt offen), /health und Seiten mit je einem Fehler. */
function serve(): { origin: string; close: () => Promise<void> } {
  const encoder = new TextEncoder();
  const server = Deno.serve({ hostname: "127.0.0.1", port: 0, onListen() {} }, (request) => {
    const { pathname } = new URL(request.url);
    const html = (body: string) => new Response(body, { headers: { "content-type": "text/html" } });
    if (pathname === "/events") {
      let timer: ReturnType<typeof setInterval> | undefined;
      const body = new ReadableStream({
        start(controller) {
          timer = setInterval(
            () => controller.enqueue(encoder.encode(`data: ${Date.now()}\n\n`)),
            100,
          );
        },
        cancel() {
          clearInterval(timer);
        },
      });
      return new Response(body, { headers: { "content-type": "text/event-stream" } });
    }
    if (pathname === "/health") return new Response("ok");
    if (pathname === "/console") return html("<p>x</p><script>console.error('kaputt')</script>");
    if (pathname === "/missing") return html('<img src="/nope.png">');
    if (pathname === "/foreign") {
      const port = new URL(request.url).port;
      return html(`<img src="http://localhost:${port}/fremd.png">`);
    }
    if (pathname === "/") return html(PAGE);
    return new Response("nicht da", { status: 404 });
  });
  return { origin: `http://127.0.0.1:${server.addr.port}`, close: () => server.shutdown() };
}

interface Project {
  root: string;
  out: string;
}

function project(config: Record<string, unknown>): Project {
  const root = Deno.realPathSync(Deno.makeTempDirSync({ prefix: "screenshots-test-" }));
  Deno.mkdirSync(`${root}/docs/images`, { recursive: true });
  Deno.writeTextFileSync(`${root}/.screenshots.conf.json`, JSON.stringify(config, null, 2));
  return { root, out: `${root}/docs/images` };
}

async function run(root: string, ...args: string[]): Promise<{ output: string; code: number }> {
  const result = await new Deno.Command("bash", {
    args: [SCRIPT, ...args],
    cwd: root,
    env: { TMPDIR: root, NO_COLOR: "1" },
    stdout: "piped",
    stderr: "piped",
  }).output();
  const decoder = new TextDecoder();
  return {
    output: decoder.decode(result.stdout) + decoder.decode(result.stderr),
    code: result.code,
  };
}

/** Breite und Höhe aus dem IHDR-Block einer PNG-Datei. */
function pngSize(path: string): [number, number] {
  const view = new DataView(Deno.readFileSync(path).buffer);
  return [view.getUint32(16), view.getUint32(20)];
}

function base(origin: string, shots: unknown[], extra: Record<string, unknown> = {}) {
  return {
    baseUrl: origin,
    outputDir: "docs/images",
    viewport: { width: 800, height: 600 },
    settle: { delayMs: 100 },
    timeoutMs: 3000,
    shots,
    ...extra,
  };
}

Deno.test("nimmt Ganzseite und Ausschnitt auf, auch bei offener SSE-Verbindung", async () => {
  const site = serve();
  const { root, out } = project(base(site.origin, [
    // waitFor gelingt nur mit der Vorbelegung aus localStorage.
    { name: "start.png", steps: [{ goto: "/" }, { waitFor: 'body[data-locale="en"]' }] },
    {
      name: "detail.png",
      steps: [{ click: "#open" }, { waitFor: "#detail" }],
      element: "#detail",
    },
  ], { healthUrl: "/health", localStorage: { "demo.locale": "en" } }));
  try {
    const { output, code } = await run(root, "--run");
    assert(code === 0, `Exit 0 erwartet, war ${code}:\n${output}`);
    const [width, height] = pngSize(`${out}/start.png`);
    assert(width === 800 && height === 600, `start.png 800×600 erwartet, war ${width}×${height}`);
    const [w, h] = pngSize(`${out}/detail.png`);
    // Ausschnitt des Elements; liegt es auf einer halben Pixelkante, rundet Chrome um 1 px.
    assert(
      Math.abs(w - 320) <= 1 && Math.abs(h - 180) <= 1,
      `detail.png etwa 320×180 (Element) erwartet, war ${w}×${h}`,
    );
    assert(output.includes("start.png →"), `Erfolgszeile fehlt:\n${output}`);
    const left = [...Deno.readDirSync(root)].filter((e) => e.name.startsWith("screenshots."));
    assert(left.length === 0, "Arbeitsordner nach Erfolg entfernt");
  } finally {
    await site.close();
    Deno.removeSync(root, { recursive: true });
  }
});

Deno.test("Doctor: meldet Chrome, Hauptmonitor und Adressen; Exit 1 ohne erreichbare App", async () => {
  const site = serve();
  const { root } = project(base(site.origin, [{ name: "a.png", steps: [] }], {
    healthUrl: "/health",
  }));
  try {
    const ok = await run(root, "--doctor");
    assert(ok.code === 0, `Doctor Exit 0 erwartet, war ${ok.code}:\n${ok.output}`);
    for (const text of ["Chrome startet", "Hauptmonitor:", "Basisadresse", "Health-Adresse"]) {
      assert(ok.output.includes(text), `Doctor nennt „${text}“:\n${ok.output}`);
    }
    // Die Größe des Monitors bildet Playwright nach dem viewport nach; sie steht nicht da.
    assert(!/Hauptmonitor:.*×/.test(ok.output), `Hauptmonitor ohne Größe:\n${ok.output}`);
  } finally {
    await site.close();
  }
  try {
    const down = await run(root, "--doctor");
    assert(down.code === 1, `ohne App Exit 1 erwartet, war ${down.code}:\n${down.output}`);
    assert(down.output.includes("antwortet nicht"), `Grund fehlt:\n${down.output}`);
  } finally {
    Deno.removeSync(root, { recursive: true });
  }
});

Deno.test("ungültige Config: Exit 1 mit Aufnahme und Schritt, ohne Chrome", async () => {
  const cases: [Record<string, unknown>, string][] = [
    [
      base("http://127.0.0.1:9", [{ name: "a.png", steps: [{ goto: "/" }, { hover: "h1" }] }]),
      "Aufnahme 1 (a.png), Schritt 2: unbekannter Schritt „hover“",
    ],
    [base("http://127.0.0.1:9", [{ steps: [] }]), "Aufnahme 1, name: Text erwartet"],
    [
      { ...base("http://127.0.0.1:9", [{ name: "a.png", steps: [] }]), healthUrl: "http://[" },
      "healthUrl: keine gültige Adresse",
    ],
    [
      { ...base("http://127.0.0.1:9", [{ name: "a.png", steps: [] }]), outputDir: "fehlt" },
      "outputDir: Zielordner fehlt: fehlt",
    ],
    [
      { ...base("http://127.0.0.1:9", [{ name: "a.png", steps: [] }]), outputDir: "../draussen" },
      "outputDir: liegt außerhalb des Projekt-Roots",
    ],
  ];
  for (const [config, message] of cases) {
    const { root } = project(config);
    try {
      const { output, code } = await run(root, "--run");
      assert(code === 1, `Exit 1 erwartet für „${message}“, war ${code}:\n${output}`);
      assert(output.includes(message), `Meldung „${message}“ fehlt:\n${output}`);
    } finally {
      Deno.removeSync(root, { recursive: true });
    }
  }
});

Deno.test("fail-closed: Fehler im Lauf lassen den Zielordner unverändert und legen ein Fehlerbild ab", async () => {
  const site = serve();
  const cases: [unknown[], string][] = [
    [
      [{ name: "a.png", steps: [{ goto: "/" }, { waitFor: "#gibt-es-nicht" }] }],
      "Schritt 2 (waitFor",
    ],
    [[{ name: "a.png", steps: [{ goto: "/console" }] }], "Konsolenfehler: kaputt"],
    [[{ name: "a.png", steps: [{ goto: "/missing" }] }], "HTTP 404"],
    [[{ name: "a.png", steps: [{ goto: "/foreign" }] }], "Anfrage an fremde Herkunft"],
  ];
  try {
    for (const [shots, message] of cases) {
      const { root, out } = project(base(site.origin, [
        { name: "ok.png", steps: [{ goto: "/" }] },
        ...shots,
      ] as unknown[]));
      Deno.writeTextFileSync(`${out}/ok.png`, "alt");
      try {
        const { output, code } = await run(root, "--run");
        assert(code === 1, `Exit 1 erwartet für „${message}“, war ${code}:\n${output}`);
        assert(output.includes("Aufnahme 2 (a.png)"), `Meldung nennt das Bild:\n${output}`);
        assert(output.includes(message), `Meldung „${message}“ fehlt:\n${output}`);
        const failed = output.match(/Fehlerbild: (\S+)/)?.[1] ?? "";
        assert(failed !== "" && Deno.statSync(failed).isFile, `Fehlerbild fehlt:\n${output}`);
        const names = [...Deno.readDirSync(out)].map((e) => e.name).sort();
        assert(names.join(",") === "ok.png", `Zielordner verändert: ${names.join(",")}`);
        assert(Deno.readTextFileSync(`${out}/ok.png`) === "alt", "ok.png überschrieben");
      } finally {
        Deno.removeSync(root, { recursive: true });
      }
    }
  } finally {
    await site.close();
  }
});

Deno.test("Rechte: schreiben nur in Arbeits- und Zielordner", async () => {
  const { root, out } = project(base("http://127.0.0.1:9", [{ name: "a.png", steps: [] }]));
  try {
    // --verbose zeigt die Rechte; der Lauf selbst scheitert an der fehlenden App.
    const { output } = await run(root, "--run", "--verbose");
    const rights = output.split("\n").map((line) => line.trim()).filter((line) =>
      line.startsWith("--allow-") || line === "--no-prompt"
    );
    assert(rights.some((r) => r.startsWith("--allow-write=")), `Rechte fehlen:\n${output}`);
    const probe = `${root}/probe.ts`;
    Deno.writeTextFileSync(
      probe,
      `for (const path of Deno.args) {
        try { Deno.writeTextFileSync(path, "x"); console.log("geschrieben", path); }
        catch (error) { console.log(error.name, path); }
      }`,
    );
    const outside = `${root}/ausserhalb.txt`;
    const result = new Deno.Command("deno", {
      args: ["run", ...rights, probe, outside, `${out}/innen.txt`],
      stdout: "piped",
      stderr: "piped",
    }).outputSync();
    const text = new TextDecoder().decode(result.stdout);
    assert(text.includes(`NotCapable ${outside}`), `Schreiben außerhalb verweigert:\n${text}`);
    assert(text.includes(`geschrieben ${out}/innen.txt`), `Schreiben im Zielordner:\n${text}`);
  } finally {
    Deno.removeSync(root, { recursive: true });
  }
});
