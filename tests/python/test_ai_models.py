"""ai-models über die echte CLI gegen einen lokalen Server, der die drei Anbieter spielt.

Der Server antwortet nur mit dem richtigen Schlüssel und schreibt jede Anfrage mit; so
belegen die Tests, welcher Anbieter abgefragt wurde und mit welchem Schlüssel. Die
.env der Test-Projekte enthält Kanarienwerte, die nie in der Ausgabe stehen dürfen."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import threading
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import pytest

SOURCE = Path(__file__).resolve().parents[2] / "src/python"
ANTHROPIC_KEY = "sk-ant-kanarie-0001"
OPENAI_KEY = "sk-kanarie-oai-0002"
OTHER_SECRET = "geheim-kanarie-0003"
CANARIES = (ANTHROPIC_KEY, OPENAI_KEY, OTHER_SECRET, "kanarie")

# Anthropic in zwei Seiten, neueste zuerst; OpenAI und OpenRouter ungeordnet mit created.
ANTHROPIC_PAGES = {
    "": {
        "data": [
            {"id": "claude-opus-5-5", "display_name": "Claude Opus 5.5", "max_tokens": 128000},
            {"id": "claude-sonnet-5-5", "display_name": "Claude Sonnet 5.5", "max_tokens": 64000},
        ],
        "has_more": True,
        "last_id": "claude-sonnet-5-5",
    },
    "claude-sonnet-5-5": {
        "data": [
            {"id": "claude-haiku-4-5-20251001", "display_name": "Claude Haiku 4.5"},
        ],
        "has_more": False,
        "last_id": "claude-haiku-4-5-20251001",
    },
}
OPENAI_MODELS = {
    "data": [
        {"id": "gpt-4o", "created": 1715000000},
        {"id": "gpt-5.2", "created": 1765000000},
        {"id": "gpt-4o-mini", "created": 1721000000},
        # Feinabstimmung: gelistet, aber ohne die übliche Form einer OpenAI-ID.
        {"id": "ft:gpt-4o-mini:synthetic:demo:123", "created": 1700000000},
        {"id": "gpt-9 #x\nFOO=1", "created": 1799999999},
    ]
}
OPENROUTER_MODELS = {
    "data": [
        {"id": "anthropic/claude-sonnet-4.5", "name": "Sonnet 4.5", "created": 1759000000},
        # Steuerzeichen im Namen; ein Name mit dem Schlüssel des Projekts.
        {
            "id": "anthropic/claude-sonnet-5.5",
            "name": "Sonnet\u001b[31m 5.5",
            "created": 1766000000,
        },
        {"id": "x/leak", "name": "Leak or-kanarie", "created": 1},
    ]
}


class Provider(BaseHTTPRequestHandler):
    log: list[dict] = []

    def do_GET(self) -> None:  # noqa: N802 - Name aus http.server
        url = urlparse(self.path)
        self.log.append({"path": url.path, "headers": dict(self.headers)})
        if url.path == "/anthropic/v1/models":
            if self.headers.get("x-api-key") != ANTHROPIC_KEY:
                return self.answer(401, {"error": {"message": f"bad key {ANTHROPIC_KEY}"}})
            after = parse_qs(url.query).get("after_id", [""])[0]
            return self.answer(200, ANTHROPIC_PAGES[after])
        if url.path == "/openai/v1/models":
            if self.headers.get("Authorization") != f"Bearer {OPENAI_KEY}":
                return self.answer(401, {"error": {"message": "bad key"}})
            return self.answer(200, OPENAI_MODELS)
        if url.path == "/openrouter/api/v1/models":
            return self.answer(200, OPENROUTER_MODELS)
        if url.path == "/redirect":
            # Eine Weiterleitung auf eine andere Adresse: Dorthin darf kein Schlüssel gehen.
            self.send_response(302)
            self.send_header("Location", "/capture")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return None
        return self.answer(404, {})

    def answer(self, status: int, body: dict) -> None:
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *arguments: object) -> None:
        pass


@pytest.fixture(scope="module")
def server() -> Iterator[str]:
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), Provider)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{httpd.server_address[1]}"
    httpd.shutdown()


@pytest.fixture
def requests(server: str) -> list[dict]:
    Provider.log.clear()
    return Provider.log


def ai_models(server: str, *arguments: str, **env: str) -> subprocess.CompletedProcess[str]:
    """Startet ai-models wie der Befehl des Pakets; Schlüssel der Shell gelten nicht."""
    environment = {
        name: value
        for name, value in os.environ.items()
        if not name.endswith("_API_KEY") and not name.startswith("AI_MODELS_")
    }
    environment.update(
        NO_COLOR="1",
        PYTHONPATH=str(SOURCE),
        AI_MODELS_ANTHROPIC_URL=f"{server}/anthropic/v1/models",
        AI_MODELS_OPENAI_URL=f"{server}/openai/v1/models",
        AI_MODELS_OPENROUTER_URL=f"{server}/openrouter/api/v1/models",
    )
    environment.update(env)
    return subprocess.run(
        [
            sys.executable,
            "-c",
            "import sys; from projecttools.ai_models import main; sys.exit(main())",
            *arguments,
        ],
        capture_output=True,
        text=True,
        env=environment,
        check=False,
    )


def assert_no_secret(result: subprocess.CompletedProcess[str]) -> None:
    for canary in CANARIES:
        assert canary not in result.stdout + result.stderr, canary


def project(tmp_path: Path, env: str, example: str | None = None) -> Path:
    root = tmp_path / "app"
    root.mkdir()
    (root / ".env").write_bytes(env.encode())
    (root / ".env").chmod(0o640)
    if example is not None:
        (root / ".env.example").write_text(example, encoding="utf-8")
    return root


KEYS = f"ANTHROPIC_API_KEY={ANTHROPIC_KEY}\nOPENAI_API_KEY=\"{OPENAI_KEY}\"\n"


def test_list_newest_first_with_keys_from_project(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    root = project(tmp_path, KEYS + f"DATABASE_PASSWORD={OTHER_SECRET}\n")
    result = ai_models(server, "--list", str(root))
    assert result.returncode == 0, result.stderr
    out = result.stdout
    # Beide Seiten von Anthropic, OpenAI nach created absteigend, OpenRouter nicht genutzt.
    assert out.index("claude-opus-5-5") < out.index("claude-haiku-4-5-20251001")
    assert "Claude Opus 5.5, bis 128000 Tokens Ausgabe" in out
    assert out.index("gpt-5.2") < out.index("gpt-4o-mini") < out.index("gpt-4o ")
    assert "OpenRouter" not in out
    assert "gpt-9" not in out
    assert {r["path"] for r in requests} == {"/anthropic/v1/models", "/openai/v1/models"}
    assert_no_secret(result)


def test_list_without_keys_names_them_and_asks_nobody(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    root = project(tmp_path, "APP_NAME=demo\n")
    result = ai_models(server, "--list", str(root))
    assert result.returncode == 0, result.stderr
    assert "Anthropic nicht abgefragt: ANTHROPIC_API_KEY fehlt" in result.stdout
    assert "OpenAI nicht abgefragt: OPENAI_API_KEY fehlt" in result.stdout
    assert requests == []


def test_openrouter_listed_when_project_uses_it_without_sending_a_key(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    root = project(tmp_path, "OPENROUTER_API_KEY=or-kanarie\n")
    result = ai_models(server, "--list", "--provider", "openrouter", str(root))
    assert result.returncode == 0, result.stderr
    assert result.stdout.index("anthropic/claude-sonnet-5.5") < result.stdout.index(
        "anthropic/claude-sonnet-4.5"
    )
    assert "Authorization" not in requests[0]["headers"]
    assert "Sonnet[31m 5.5" in result.stdout and "\x1b" not in result.stdout
    # Ohne Hinweis im Projekt erscheint OpenRouter nicht, mit openrouter in package.json schon.
    plain = tmp_path / "plain"
    plain.mkdir()
    (plain / ".env").write_text(KEYS, encoding="utf-8")
    assert "OpenRouter" not in ai_models(server, "--list", str(plain)).stdout
    (plain / "package.json").write_text('{"dependencies": {"@openrouter/sdk": "1"}}')
    assert "OpenRouter (3)" in ai_models(server, "--list", str(plain)).stdout
    assert_no_secret(result)


ENV = (
    "# Modelle der App\n"
    + KEYS
    + f"DATABASE_PASSWORD={OTHER_SECRET}\n"
    + "ANTHROPIC_MODEL=claude-sonnet-5-5\n"
    + "CLAUDE_SMALL_MODEL=claude-haiku-4-5  # Alias\n"
    + "export OPENAI_MODEL=\"gpt-4o-2024-11-20\"  # alt\n"
    + "OPENROUTER_MODEL='anthropic/claude-3.5-sonnet'\n"
    + "CLAUDE_VISION_MODEL=claude-instant-1.2\n"
    + "SECRET_MODEL_TOKEN=claude-kanarie-token\n"
    + "OPENAI_ALT_MODEL=sk-kanarie-im-modell\n"
    # Derselbe Wert wie ein Passwort: hat die Form einer ID, erscheint aber nicht.
    + "DB_PASSWORD=claude-kanarie-pw\n"
    + "CLAUDE_BACKUP_MODEL=claude-kanarie-pw\n"
    # Mehrzeiliger Wert: Die mittlere Zeile ist Text, keine Einstellung.
    + 'APP_TEXT="Zeile eins\nOPENAI_MODEL=gpt-1\nende"\n'
).replace("\n", "\r\n")
EXAMPLE = "OPENAI_MODEL=gpt-4o-2024-11-20\nOPENAI_API_KEY=\n"


def test_check_reports_each_setting_and_update_writes_successors(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    root = project(tmp_path, ENV, EXAMPLE)
    result = ai_models(server, "--check", str(root))
    assert result.returncode == 1
    out = result.stdout
    assert "✓ claude-sonnet-5-5 verfügbar" in out
    assert "✓ claude-haiku-4-5 verfügbar (Alias für claude-haiku-4-5-20251001)" in out
    assert "✗ gpt-4o-2024-11-20 unbekannt oder zurückgezogen; Nachfolger: gpt-5.2" in out
    assert "Nachfolger: anthropic/claude-sonnet-5.5" in out
    assert "✗ claude-instant-1.2 unbekannt oder zurückgezogen; kein Nachfolger gefunden" in out
    assert "OPENAI_ALT_MODEL" in out and "CLAUDE_BACKUP_MODEL" in out
    assert out.count("Modell-ID erkannt, nicht geprüft") == 2
    assert "SECRET_MODEL_TOKEN" not in out and "gpt-1" not in out
    assert ".env.example" not in out
    assert (root / ".env").read_bytes() == ENV.encode()
    assert_no_secret(result)

    result = ai_models(server, "--check", "--update", "--example", str(root))
    # claude-instant hat keinen Nachfolger und bleibt offen.
    assert result.returncode == 1
    assert_no_secret(result)
    expected = (
        ENV.replace('"gpt-4o-2024-11-20"', '"gpt-5.2"')
        .replace("'anthropic/claude-3.5-sonnet'", "'anthropic/claude-sonnet-5.5'")
    )
    # Byte für Byte: nur die beiden Werte, CRLF und der mehrzeilige Wert bleiben.
    assert (root / ".env").read_bytes() == expected.encode()
    assert (root / ".env").stat().st_mode & 0o777 == 0o640
    assert (root / ".env.example").read_text(encoding="utf-8") == EXAMPLE.replace(
        "gpt-4o-2024-11-20", "gpt-5.2"
    )
    assert sorted(path.name for path in root.iterdir()) == [".env", ".env.example"]


def test_check_passes_with_key_from_environment(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    root = project(tmp_path, "ANTHROPIC_MODEL=claude-opus-5-5\n")
    result = ai_models(server, "--check", str(root), ANTHROPIC_API_KEY=ANTHROPIC_KEY)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "✓ claude-opus-5-5 verfügbar" in result.stdout
    assert_no_secret(result)


def test_unverifiable_settings_count_as_open(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    root = project(
        tmp_path,
        "ANTHROPIC_MODEL=claude-opus-5-5\n"
        "DEFAULT_MODEL=tippfehler\n"
        "OPENAI_MODEL=bad model\n"
        "GENERIC_MODEL=anthropic/claude-sonnet-5.5\n"
        "OPENAI_FT_MODEL=ft:gpt-4o-mini:synthetic:demo:123\n"
        "MODEL_PATH=/models\n",
    )
    result = ai_models(
        server, "--check", str(root), ANTHROPIC_API_KEY=ANTHROPIC_KEY, OPENAI_API_KEY=OPENAI_KEY
    )
    assert result.returncode == 1
    # anbieter/modell prüft OpenRouter auch ohne weiteren Hinweis im Projekt.
    assert "✓ anthropic/claude-sonnet-5.5 verfügbar" in result.stdout
    # Eine gelistete ID gilt auch ohne die übliche Form.
    assert "✓ ft:gpt-4o-mini:synthetic:demo:123 verfügbar" in result.stdout
    assert "DEFAULT_MODEL" in result.stdout and "Anbieter nicht erkannt" in result.stdout
    assert "2 Einstellungen offen" in result.stdout
    assert "MODEL_PATH" not in result.stdout


def test_key_never_follows_a_redirect(tmp_path: Path, server: str, requests: list[dict]) -> None:
    root = project(tmp_path, "APP_NAME=demo\n")
    result = ai_models(
        server,
        "--list",
        "--provider",
        "openai",
        str(root),
        OPENAI_API_KEY=OPENAI_KEY,
        AI_MODELS_OPENAI_URL=f"{server}/redirect",
    )
    assert result.returncode == 1
    assert "HTTP 302" in result.stderr
    assert [r["path"] for r in requests] == ["/redirect"]


def test_update_reports_a_refused_write(tmp_path: Path, server: str, requests: list[dict]) -> None:
    root = tmp_path / "app"
    root.mkdir()
    target = tmp_path / "geteilt"
    target.write_text("OPENAI_MODEL=gpt-4o-2024-11-20\n", encoding="utf-8")
    (root / ".env").symlink_to(target)
    result = ai_models(server, "--check", "--update", str(root), OPENAI_API_KEY=OPENAI_KEY)
    assert result.returncode == 1
    assert "gpt-4o-2024-11-20 → gpt-5.2 nicht eingetragen" in result.stdout
    assert "ist ein Link, nicht geändert" in result.stderr
    assert target.read_text(encoding="utf-8") == "OPENAI_MODEL=gpt-4o-2024-11-20\n"


def test_open_quote_makes_the_file_uncheckable(
    tmp_path: Path, server: str, requests: list[dict]
) -> None:
    env = 'APP_TEXT="offen\nOPENAI_MODEL=gpt-4o-2024-11-20\n'
    root = project(tmp_path, env)
    result = ai_models(server, "--check", "--update", str(root), OPENAI_API_KEY=OPENAI_KEY)
    assert result.returncode == 1
    assert "Anführungszeichen ohne Ende: Aufbau nicht prüfbar" in result.stdout
    assert (root / ".env").read_bytes() == env.encode()
