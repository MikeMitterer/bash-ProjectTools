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
    if (pathname === "/wrong-status") return html('<script>fetch("/api/data/broken")</script>');
    if (pathname === "/api/data/broken") return new Response("kaputt", { status: 500 });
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
    ...([
      [
        { status: 404, url: "/x", method: "GET" },
        "expectedErrors 1: unbekannter Schlüssel „method“",
      ],
      [{ status: 302, url: "/x" }, "expectedErrors 1, status: ganze Zahl von 400 bis 599 erwartet"],
      [{ status: 404 }, "expectedErrors 1, url: Text erwartet"],
    ] as [unknown, string][]).map(([entry, message]): [Record<string, unknown>, string] => [
      base("http://127.0.0.1:9", [{ name: "a.png", steps: [] }], { expectedErrors: [entry] }),
      message,
    ]),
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
    [[{ name: "a.png", steps: [{ goto: "/missing" }] }], "HTTP 404: "],
    // Adresse passt auf einen Eintrag, der Status nicht.
    [[{ name: "a.png", steps: [{ goto: "/wrong-status" }] }], "HTTP 500: "],
    [[{ name: "a.png", steps: [{ goto: "/foreign" }] }], "Anfrage an fremde Herkunft"],
  ];
  try {
    for (const [shots, message] of cases) {
      // Erwartete Fehlerantworten ändern nichts an anderen Fehlern.
      const { root, out } = project(base(site.origin, [
        { name: "ok.png", steps: [{ goto: "/" }] },
        ...shots,
      ] as unknown[], { expectedErrors: [{ status: 404, url: "/api/data/*" }] }));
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

// ─── Anmeldung ───────────────────────────────────────────────────────────────

/**
 * Testseite mit Anmeldung: ein Konto, das beim ersten Anmelden ein neues Passwort verlangt.
 * Formulare ohne Skript; die Sitzung steht in einem Cookie. password() nennt den Stand. Wie
 * StockPortfolio fragt die Seite vor der Anmeldung die Sitzung ab (401) und das Dashboard
 * eines frischen Kontos seine Daten (404).
 */
function serveLogin(start: string) {
  let password = start;
  let mustChange = true;
  const page = (body: string) =>
    new Response(`<!doctype html><html><body>${body}</body></html>`, {
      headers: { "content-type": "text/html" },
    });
  const redirect = (to: string, cookie?: string) =>
    new Response(null, {
      status: 303,
      headers: { location: to, ...(cookie ? { "set-cookie": `session=${cookie}; Path=/` } : {}) },
    });
  const server = Deno.serve({ hostname: "127.0.0.1", port: 0, onListen() {} }, async (request) => {
    const { pathname } = new URL(request.url);
    const session = request.headers.get("cookie")?.match(/session=(\w+)/)?.[1];
    if (request.method === "POST" && pathname === "/login") {
      const form = await request.formData();
      if (form.get("u") !== "admin" || form.get("p") !== password) return redirect("/?falsch");
      return redirect(mustChange ? "/change" : "/", mustChange ? "pending" : "ok");
    }
    if (request.method === "POST" && pathname === "/change" && session === "pending") {
      password = String((await request.formData()).get("p"));
      mustChange = false;
      return redirect("/", "ok");
    }
    if (pathname === "/change") {
      return page(
        '<form id="change" method="post" action="/change"><input name="p" type="password">' +
          "<button>Save password</button></form>",
      );
    }
    if (pathname === "/api/auth/session") {
      return new Response(null, { status: session === "ok" ? 204 : 401 });
    }
    if (pathname === "/" && session === "ok") {
      return page(
        '<main class="dash"><h1>Dashboard</h1></main><script>const id = crypto.randomUUID();' +
          "for (const path of [`allowlist/${id}`, `snapshots/${id}`, 'settings/current']) " +
          "fetch(`/api/data/${path}`);</script>",
      );
    }
    if (pathname === "/") {
      return page(
        '<form id="login" method="post" action="/login"><input name="u" type="text">' +
          '<input name="p" type="password"><button type="submit">Sign in</button></form>' +
          '<script>fetch("/api/auth/session")</script>',
      );
    }
    return new Response("nicht da", { status: 404 });
  });
  return {
    origin: `http://127.0.0.1:${server.addr.port}`,
    password: () => password,
    close: () => server.shutdown(),
  };
}

/** Erwartete Fehlerantworten wie bei StockPortfolio (T-115). */
const EXPECTED_ERRORS = [
  { status: 401, url: "/api/auth/session" },
  { status: 404, url: "/api/data/allowlist/*" },
  { status: 404, url: "/api/data/snapshots/*" },
  { status: 404, url: "/api/data/settings/current" },
];

function loginConfig(origin: string) {
  return base(origin, [
    { name: "login.png", steps: [{ goto: "/" }, { waitFor: "#login" }] },
    { name: "dash.png", steps: [{ login: "admin" }, { waitFor: "main.dash" }] },
  ], {
    expectedErrors: EXPECTED_ERRORS,
    login: {
      credentials: "accounts.json",
      steps: [
        { goto: "/" },
        { fill: "#login [name=u]", value: "{username}" },
        { fill: "#login [name=p]", value: "{password}" },
        { submit: "#login" },
      ],
      done: "main.dash",
      passwordChange: {
        detect: "#change",
        steps: [{ fill: "#change [name=p]", value: "{newPassword}" }, {
          click: "text=Save password",
        }],
      },
      passwordRule: { length: 24 },
    },
  });
}

const CANARY = "Kanarie-7f3a9c";

Deno.test("Anmeldung: erzwungener Wechsel schreibt ein neues Passwort atomar mit 0600 zurück", async () => {
  const site = serveLogin(CANARY);
  const { root, out } = project(loginConfig(site.origin));
  const accounts = `${root}/accounts.json`;
  Deno.writeTextFileSync(
    accounts,
    JSON.stringify({ admin: { username: "admin", password: CANARY } }),
  );
  try {
    const first = await run(root, "--run", "--verbose");
    assert(first.code === 0, `Exit 0 erwartet, war ${first.code}:\n${first.output}`);
    assert(
      Deno.statSync(`${out}/login.png`).isFile && Deno.statSync(`${out}/dash.png`).isFile,
      "Bilder fehlen",
    );
    const next = JSON.parse(Deno.readTextFileSync(accounts)).admin.password as string;
    assert(next !== CANARY && next === site.password(), "neues Passwort in Datei und App");
    assert(next.length === 24, `Länge 24 erwartet, war ${next.length}`);
    for (const pattern of [/[a-z]/, /[A-Z]/, /[0-9]/, /[-_.!#%+]/]) {
      assert(pattern.test(next), `Passwort ohne ${pattern}`);
    }
    assert((Deno.statSync(accounts).mode! & 0o777) === 0o600, "Zugangsdatei mit 0600");
    const leftover = [...Deno.readDirSync(root)].filter((e) => e.name.endsWith(".partial"));
    assert(leftover.length === 0, "kein .partial übrig");
    for (const secret of [CANARY, next]) {
      assert(!first.output.includes(secret), `Passwort in der Ausgabe:\n${first.output}`);
    }
    // Zweiter Lauf: kein Wechsel mehr, die Datei bleibt, wie sie ist.
    const before = Deno.readTextFileSync(accounts);
    const second = await run(root, "--run");
    assert(
      second.code === 0,
      `zweiter Lauf Exit 0 erwartet, war ${second.code}:\n${second.output}`,
    );
    assert(
      Deno.readTextFileSync(accounts) === before,
      "zweiter Lauf ändert die Zugangsdatei nicht",
    );
  } finally {
    await site.close();
    Deno.removeSync(root, { recursive: true });
  }
});

Deno.test("Anmeldung: scheitert das Schreiben, bleiben Zugangsdatei und Passwort der App alt", async () => {
  const site = serveLogin(CANARY);
  const { root } = project(loginConfig(site.origin));
  const accounts = `${root}/accounts.json`;
  const original = JSON.stringify({ admin: { username: "admin", password: CANARY } });
  Deno.writeTextFileSync(accounts, original);
  Deno.mkdirSync(`${accounts}.partial`);
  try {
    const { output, code } = await run(root, "--run");
    assert(code === 1, `Exit 1 erwartet, war ${code}:\n${output}`);
    assert(
      output.includes("Aufnahme 2 (dash.png)") && output.includes("Zugangsdatei nicht geschrieben"),
      `Meldung:\n${output}`,
    );
    assert(Deno.readTextFileSync(accounts) === original, "Zugangsdatei unverändert");
    assert(site.password() === CANARY, "Passwort der App unverändert");
    assert(!output.includes(CANARY), `Passwort in der Ausgabe:\n${output}`);
  } finally {
    await site.close();
    Deno.removeSync(root, { recursive: true });
  }
});

Deno.test("Anmeldung: Config-Fehler ohne Chrome", async () => {
  const cases: [Record<string, unknown>, string][] = [
    [
      base("http://127.0.0.1:9", [{ name: "a.png", steps: [{ login: "admin" }] }]),
      "Aufnahme 1 (a.png), Schritt 1: login braucht den Abschnitt „login“",
    ],
    [
      {
        ...loginConfig("http://127.0.0.1:9"),
        shots: [{ name: "a.png", steps: [{ fill: "#x", value: "{password}" }] }],
      },
      "Aufnahme 1 (a.png), Schritt 1: Platzhalter {password} gibt es hier nicht",
    ],
  ];
  for (const [config, message] of cases) {
    const { root } = project(config);
    Deno.writeTextFileSync(`${root}/accounts.json`, "{}");
    try {
      const { output, code } = await run(root, "--run");
      assert(
        code === 1 && output.includes(message),
        `„${message}“ erwartet (Exit ${code}):\n${output}`,
      );
    } finally {
      Deno.removeSync(root, { recursive: true });
    }
  }
});

Deno.test("Anmeldung: scheitert ein Schritt nach dem Speichern, bleibt das neue Passwort in .partial", async () => {
  const site = serveLogin(CANARY);
  const config = loginConfig(site.origin) as unknown as Record<string, unknown> & {
    login: { passwordChange: { steps: unknown[] } };
  };
  // Die App übernimmt das Passwort beim Klick; die Bestätigung danach erscheint nie.
  config.login.passwordChange.steps.push({ waitFor: "#bestaetigt" });
  const { root } = project(config);
  const accounts = `${root}/accounts.json`;
  const original = JSON.stringify({ admin: { username: "admin", password: CANARY } });
  Deno.writeTextFileSync(accounts, original);
  try {
    const first = await run(root, "--run");
    assert(first.code === 1, `Exit 1 erwartet, war ${first.code}:\n${first.output}`);
    const partial = `${accounts}.partial`;
    const kept = JSON.parse(Deno.readTextFileSync(partial)).admin.password as string;
    assert(kept === site.password() && kept !== CANARY, ".partial hält das Passwort der App");
    assert((Deno.statSync(partial).mode! & 0o777) === 0o600, ".partial mit 0600");
    assert(Deno.readTextFileSync(accounts) === original, "Zugangsdatei unverändert");
    assert(
      first.output.includes(`Neues Passwort in ${partial}`),
      `Hinweis fehlt:\n${first.output}`,
    );
    for (const secret of [CANARY, kept]) {
      assert(!first.output.includes(secret), `Passwort in der Ausgabe:\n${first.output}`);
    }
    // Nächster Lauf: stoppt am liegenden .partial und sagt, was zu tun ist.
    const second = await run(root, "--run");
    assert(
      second.code === 1,
      `zweiter Lauf Exit 1 erwartet, war ${second.code}:\n${second.output}`,
    );
    assert(
      second.output.includes("von einem früheren Lauf liegt noch"),
      `Meldung:\n${second.output}`,
    );
    assert(Deno.readTextFileSync(partial).includes(kept), ".partial bleibt erhalten");
  } finally {
    await site.close();
    Deno.removeSync(root, { recursive: true });
  }
});
