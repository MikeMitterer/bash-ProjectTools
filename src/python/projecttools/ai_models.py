"""ai-models: verfügbare KI-Modelle anzeigen und die Modell-Einstellungen eines Projekts prüfen.

Die Listen kommen von den Anbietern selbst (Anthropic, OpenAI, OpenRouter); fehlt der
Schlüssel von Anthropic oder OpenAI, aus dem öffentlichen Katalog models.dev. Schlüssel
und die übrigen Werte der .env liest nur dieses Werkzeug; ausgegeben werden nur
Variablennamen, Modell-IDs und das Ergebnis. Ein Schlüssel geht nur an seinen Anbieter,
OpenRouter und der Katalog werden ohne Schlüssel abgefragt (beide Listen sind öffentlich).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import sys
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path

from projecttools.env_file import EnvFile, EnvFileError, read_env, write_env
from projecttools.ui.colors import HelpFormatter, Theme

ENV_FILE = ".env"
EXAMPLE_FILE = ".env.example"
TIMEOUT = 20
USER_AGENT = "projecttools-ai-models"
# Form einer Modell-ID; nur solche Werte erscheinen in der Ausgabe.
MODEL_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/@+-]{0,127}")
# Steuerzeichen (C0, DEL, C1) in Anzeigetexten der Anbieter.
CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f]")
# Namen von Geheimnissen: nie eine Modell-Einstellung, ihre Werte erscheinen nie.
SECRET_NAME = re.compile(r"KEY|TOKEN|SECRET|PASSWORD|PASSWD", re.IGNORECASE)
# Weitere Namen mit MODEL, die keine Modell-ID tragen (Pfad, Adresse, Anbieterwahl …).
NOT_A_MODEL = re.compile(
    r"(^|_)(PATH|DIR|FILE|URL|URI|HOST|PORT|PROVIDER|TIMEOUT|TEMPERATURE)(_|$)", re.IGNORECASE
)
# Form einer Modell-ID je Anbieter; nur passende Werte erscheinen in der Ausgabe.
MODEL_SHAPE = {
    "anthropic": re.compile(r"claude-"),
    "openai": re.compile(
        r"(gpt-|chatgpt-|o\d|text-|dall-e|whisper|tts-|omni-|davinci|babbage|codex|computer-use)"
    ),
    "openrouter": re.compile(r"[a-z0-9][a-z0-9._-]*/[A-Za-z0-9]"),
}
# Öffentlicher Katalog für Anthropic und OpenAI ohne Schlüssel; AI_MODELS_CATALOG_URL
# aus der Umgebung lenkt ihn um (Tests).
CATALOG_URL = "https://models.dev/api.json"
CATALOG_LABEL = "Katalog models.dev"
# Dateien, deren Erwähnung von OpenRouter zeigt, dass das Projekt es nutzt.
DEPENDENCY_FILES = ("package.json", "deno.json", "pyproject.toml")


@dataclass(frozen=True)
class Model:
    id: str
    name: str = ""
    created: float = 0
    detail: str = ""


@dataclass(frozen=True)
class Provider:
    key: str
    label: str
    key_variable: str
    url: str
    needs_key: bool
    parse: Callable[[dict], list[Model]]

    def list_url(self) -> str:
        """Adresse der Liste; AI_MODELS_<ANBIETER>_URL aus der Umgebung lenkt sie um (Tests)."""
        return os.environ.get(f"AI_MODELS_{self.key.upper()}_URL") or self.url


def _anthropic(page: dict) -> list[Model]:
    models = []
    for entry in page.get("data", []):
        tokens = entry.get("max_tokens")
        detail = f"bis {tokens} Tokens Ausgabe" if isinstance(tokens, int) else ""
        models.append(Model(str(entry["id"]), str(entry.get("display_name") or ""), 0, detail))
    return models


def _openai(page: dict) -> list[Model]:
    models = []
    for entry in page.get("data", []):
        created = float(entry.get("created") or 0)
        day = datetime.fromtimestamp(created, UTC).date().isoformat() if created else ""
        models.append(Model(str(entry["id"]), "", created, f"seit {day}" if day else ""))
    return models


def _openrouter(page: dict) -> list[Model]:
    models = []
    for entry in page.get("data", []):
        context = entry.get("context_length")
        detail = f"Kontext {context} Tokens" if isinstance(context, int) else ""
        models.append(
            Model(
                str(entry["id"]),
                str(entry.get("name") or ""),
                float(entry.get("created") or 0),
                detail,
            )
        )
    return models


def _day(value: object) -> float:
    """Zeitpunkt eines Datums JJJJ-MM-TT, sonst 0."""
    try:
        return datetime.fromisoformat(str(value)).replace(tzinfo=UTC).timestamp()
    except ValueError:
        return 0


def _catalog(catalog: dict, provider: str) -> list[Model]:
    """Modelle des Anbieters im Katalog, ohne zurückgezogene (status deprecated)."""
    models = []
    for entry in catalog[provider]["models"].values():
        if entry.get("status") == "deprecated":
            continue
        created = _day(entry.get("release_date"))
        output = (entry.get("limit") or {}).get("output")
        details = [f"seit {str(entry['release_date'])[:10]}" if created else ""]
        details.append(f"bis {output} Tokens Ausgabe" if isinstance(output, int) else "")
        detail = ", ".join(part for part in details if part)
        models.append(Model(str(entry["id"]), str(entry.get("name") or ""), created, detail))
    return models


PROVIDERS = {
    "anthropic": Provider(
        "anthropic",
        "Anthropic",
        "ANTHROPIC_API_KEY",
        "https://api.anthropic.com/v1/models",
        True,
        _anthropic,
    ),
    "openai": Provider(
        "openai", "OpenAI", "OPENAI_API_KEY", "https://api.openai.com/v1/models", True, _openai
    ),
    "openrouter": Provider(
        "openrouter",
        "OpenRouter",
        "OPENROUTER_API_KEY",
        "https://openrouter.ai/api/v1/models",
        False,
        _openrouter,
    ),
}

HINTS = (
    ("Modelle anzeigen", "ai-models --list"),
    ("Nur ein Anbieter", "ai-models --list --provider anth"),
    ("Projekt prüfen", "ai-models --check ~/Projekte/app"),
    ("Mit .env.example", "ai-models --check --example ."),
    ("Nachfolger eintragen", "ai-models --check --update --example ."),
)


def _abbreviates(name: str, part: str) -> bool:
    """Kürzel: gleicher erster Buchstabe, die übrigen in dieser Reihenfolge im Namen."""
    letters = iter(name)
    return name.startswith(part[:1]) and all(char in letters for char in part)


def matching_providers(part: str) -> list[str]:
    """Anbieter zu einem Teil des Namens, ohne Rücksicht auf Groß- und Kleinschreibung.
    Die erste Stufe mit Treffern gilt: Anfang des Namens (anth, op → openai und
    openrouter), dann ein zusammenhängender Teil (ai → openai), dann ein Kürzel ab dem
    ersten Buchstaben (oai → openai, or → openrouter)."""
    wanted = part.lower()
    if not wanted:
        return []
    for matches in (str.startswith, str.__contains__, _abbreviates):
        found = [name for name in PROVIDERS if matches(name, wanted)]
        if found:
            return found
    return []


class ModelsError(Exception):
    """Abbruch mit Meldung und dem nächsten Schritt für den Leser."""

    def __init__(self, message: str, next_step: str = "") -> None:
        super().__init__(message)
        self.next_step = next_step


# ─── Anbieter abfragen ─────────────────────────────────────────────────────────


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Folgt keiner Weiterleitung: urllib gäbe den Schlüssel im Kopf an das neue Ziel weiter.
    Die Weiterleitung endet als HTTPError mit ihrem Status (3xx)."""

    def redirect_request(self, *arguments: object, **options: object) -> None:
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


def _get(url: str, headers: dict[str, str]) -> dict:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, **headers})
    with _OPENER.open(request, timeout=TIMEOUT) as response:
        return json.load(response)


def _pages(provider: Provider, key: str) -> list[dict]:
    """Rohe Antworten des Anbieters; Anthropic blättert über after_id."""
    if provider.key != "anthropic":
        headers = {"Authorization": f"Bearer {key}"} if provider.needs_key else {}
        return [_get(provider.list_url(), headers)]
    headers = {"x-api-key": key, "anthropic-version": "2023-06-01"}
    pages: list[dict] = []
    after = ""
    while True:
        query = urllib.parse.urlencode({"limit": 1000, **({"after_id": after} if after else {})})
        page = _get(f"{provider.list_url()}?{query}", headers)
        pages.append(page)
        after = str(page.get("last_id") or "")
        if not page.get("has_more") or not after:
            return pages


def _clean(text: str) -> str:
    """Anzeigetext ohne Steuerzeichen: Eine Antwort darf das Terminal nicht steuern."""
    return CONTROL.sub("", text)


def _download(label: str, load: Callable[[], list[dict]], key_variable: str = "") -> list[dict]:
    """Antworten einer Quelle. Meldungen nennen nur den HTTP-Status, nie die Antwort:
    Manche Anbieter wiederholen darin Teile des Schlüssels."""
    try:
        return load()
    except urllib.error.HTTPError as error:
        step = ""
        if error.code in (401, 403) and key_variable:
            step = f"{key_variable} prüfen"
        elif 300 <= error.code < 400:
            step = "Weiterleitungen folgt ai-models nicht; Adresse des Anbieters prüfen"
        raise ModelsError(f"{label}: Abfrage scheiterte (HTTP {error.code})", step) from None
    except (urllib.error.URLError, OSError, ValueError) as error:
        reason = getattr(error, "reason", None) or type(error).__name__
        raise ModelsError(f"{label}: nicht erreichbar ({_clean(str(reason))})") from None


def _readable(label: str, parse: Callable[[], list[Model]], shape: str = "") -> list[Model]:
    """Gelesene Einträge ohne Steuerzeichen im Namen. Einträge, deren ID nicht die Form
    einer Modell-ID (bei shape: des Anbieters) hat, fallen weg; so kann --update nur
    solche eintragen."""
    try:
        models = parse()
    except (AttributeError, KeyError, TypeError, ValueError, OverflowError, OSError):
        raise ModelsError(f"{label}: Antwort nicht lesbar") from None
    return [
        Model(model.id, _clean(model.name), model.created, model.detail)
        for model in models
        if MODEL_ID.fullmatch(model.id) and (not shape or MODEL_SHAPE[shape].match(model.id))
    ]


def _newest_first(models: list[Model]) -> list[Model]:
    return sorted(models, key=lambda model: (model.created, model.id), reverse=True)


def fetch_models(provider: Provider, key: str) -> list[Model]:
    """Liste des Anbieters, neueste zuerst."""
    variable = provider.key_variable if provider.needs_key else ""
    pages = _download(provider.label, lambda: _pages(provider, key), variable)
    models = _readable(
        provider.label, lambda: [model for page in pages for model in provider.parse(page)]
    )
    if provider.key == "anthropic":
        # Die API liefert neueste zuerst.
        return models
    return _newest_first(models)


def fetch_catalog() -> dict:
    """Der ganze Katalog, ohne Schlüssel und ohne Werte des Projekts abgefragt."""
    url = os.environ.get("AI_MODELS_CATALOG_URL") or CATALOG_URL
    catalog = _download(CATALOG_LABEL, lambda: [_get(url, {})])[0]
    if not isinstance(catalog, dict):
        raise ModelsError(f"{CATALOG_LABEL}: Antwort nicht lesbar")
    return catalog


def catalog_models(catalog: dict, provider: Provider) -> list[Model]:
    """Modelle des Anbieters laut Katalog, neueste zuerst, nur IDs in seiner Form."""
    return _newest_first(
        _readable(CATALOG_LABEL, lambda: _catalog(catalog, provider.key), provider.key)
    )


# ─── Projekt auswerten ─────────────────────────────────────────────────────────


@dataclass
class Project:
    root: Path
    env: EnvFile | None
    files: list[EnvFile]

    def key(self, provider: Provider) -> str:
        """Schlüssel aus der .env des Projekts, sonst aus der Umgebung."""
        values = self.env.values() if self.env else {}
        return values.get(provider.key_variable) or os.environ.get(provider.key_variable, "")

    def secrets(self) -> set[str]:
        """Werte, die nie erscheinen: Schlüssel und Werte von Variablen mit KEY, TOKEN,
        SECRET oder PASSWORD im Namen; Schutz auch gegen Antworten der Anbieter."""
        found = {self.key(provider) for provider in PROVIDERS.values()}
        for env in self.files:
            found |= {e.value for e in env.entries if SECRET_NAME.search(e.name)}
        return {value for value in found if len(value) >= 4}

    def uses_openrouter(self) -> bool:
        """OpenRouter-Schlüssel gesetzt, eine OPENROUTER_-Variable in den .env-Dateien oder
        openrouter in package.json, deno.json, pyproject.toml oder requirements*.txt."""
        if self.key(PROVIDERS["openrouter"]):
            return True
        for env in self.files:
            if any(entry.name.startswith("OPENROUTER_") for entry in env.entries):
                return True
        candidates = [self.root / name for name in DEPENDENCY_FILES]
        candidates += sorted(self.root.glob("requirements*.txt"))
        for path in candidates:
            try:
                if path.is_file() and "openrouter" in path.read_text(encoding="utf-8").lower():
                    return True
            except (OSError, UnicodeError):
                continue
        return False


def load_project(root: Path, example: bool) -> Project:
    if not root.is_dir():
        raise ModelsError(f"Kein Ordner: {root}")
    try:
        env = read_env(root / ENV_FILE)
        sample = read_env(root / EXAMPLE_FILE) if example else None
    except EnvFileError as error:
        raise ModelsError(str(error)) from None
    return Project(root, env, [file for file in (env, sample) if file])


def provider_of(name: str, value: str) -> str | None:
    """Anbieter einer Modell-Einstellung: zuerst nach dem Namen, sonst nach der Form der ID."""
    upper = name.upper()
    if "OPENROUTER" in upper:
        return "openrouter"
    if "ANTHROPIC" in upper or "CLAUDE" in upper:
        return "anthropic"
    if "OPENAI" in upper or "GPT" in upper:
        return "openai"
    if value.startswith("claude-"):
        return "anthropic"
    if "/" in value:
        return "openrouter"
    if re.match(r"(gpt-|chatgpt-|o\d|text-embedding-|dall-e|whisper|tts-)", value):
        return "openai"
    return None


def family(model_id: str) -> str:
    """Familie einer ID: Anbieter-Präfix und Namensteile ohne Ziffern, etwa
    claude-sonnet-4-5-20251022 → claude-sonnet, gpt-4o-mini → gpt-mini und
    anthropic/claude-sonnet-4.5 → anthropic/claude-sonnet."""
    vendor, slash, name = model_id.rpartition("/")
    name, colon, variant = name.partition(":")
    words = [word for word in name.split("-") if not any(char.isdigit() for char in word)]
    return (vendor + slash) + "-".join(words) + (colon + variant)


def available(model_id: str, models: list[Model]) -> str | None:
    """Die gelistete ID, unter der model_id gilt; bei Anthropic auch ein Alias ohne Datum."""
    ids = [model.id for model in models]
    if model_id in ids:
        return model_id
    base = model_id.removesuffix("-latest")
    for listed in ids:
        if re.fullmatch(re.escape(base) + r"-\d{8}", listed):
            return listed
    return None


def successor(model_id: str, models: list[Model]) -> str | None:
    """Neuestes gelistetes Modell derselben Familie; models ist neueste zuerst. Ohne
    Namensteil ohne Ziffern (etwa o3) gibt es keine Familie und keinen Nachfolger."""
    wanted = family(model_id)
    if not wanted.rpartition("/")[2].partition(":")[0]:
        return None
    for model in models:
        if family(model.id) == wanted:
            return model.id
    return None


# ─── Ausgabe ───────────────────────────────────────────────────────────────────


def report(error: ModelsError) -> None:
    theme = Theme()
    print(
        theme.indent_group + theme.style("✗ " + str(error), "DANGER", sys.stderr), file=sys.stderr
    )
    if error.next_step:
        indent = str(theme.values.get("THEME_INDENT_HINT", theme.indent_target))
        print(indent + theme.style(error.next_step, "HINT", sys.stderr), file=sys.stderr)


def notice(message: str, next_step: str = "") -> None:
    """Hinweis ohne Abbruch, etwa ein fehlender Schlüssel; der nächste Schritt in eigener Zeile."""
    theme = Theme()
    print(theme.indent_group + theme.style("! " + message, "WARNING"))
    if next_step:
        indent = str(theme.values.get("THEME_INDENT_HINT", theme.indent_target))
        print(indent + theme.style(next_step, "HINT"))


class Printer:
    """Schreibt nach stdout und ersetzt jeden bekannten Geheimwert durch ***."""

    def __init__(self, secrets: set[str]) -> None:
        self.secrets = sorted(secrets, key=len, reverse=True)

    def write(self, text: str) -> None:
        for secret in self.secrets:
            text = text.replace(secret, "***")
        sys.stdout.write(text)


class Session:
    """Abfragen eines Laufs: jeder Anbieter und der Katalog höchstens einmal, Fehler werden
    gesammelt und je Quelle einmal gemeldet."""

    def __init__(self, project: Project, explain: bool = True) -> None:
        self.project = project
        # Hinweis, wenn ein Schlüssel fehlt; --list zeigt die Quelle nur in der Überschrift.
        self.explain = explain
        self.cache: dict[str, list[Model] | None] = {}
        self.from_catalog: set[str] = set()
        self.catalog: dict | ModelsError | None = None
        self.failed = False

    def _catalog(self) -> dict:
        if self.catalog is None:
            try:
                self.catalog = fetch_catalog()
            except ModelsError as error:
                report(error)
                self.failed = True
                self.catalog = error
        if isinstance(self.catalog, ModelsError):
            raise self.catalog
        return self.catalog

    def models(self, provider: Provider) -> list[Model] | None:
        if provider.key in self.cache:
            return self.cache[provider.key]
        key = self.project.key(provider)
        result: list[Model] | None = None
        try:
            if provider.needs_key and not key:
                if self.explain:
                    where = shlex.quote(str(self.project.root / ENV_FILE))
                    notice(
                        f"{provider.label} laut {CATALOG_LABEL}, nicht kontobezogen: "
                        f"{provider.key_variable} fehlt",
                        f"Für die Liste des Kontos {provider.key_variable} in {where} "
                        "oder in der Umgebung setzen",
                    )
                catalog = self._catalog()
                self.from_catalog.add(provider.key)
                result = catalog_models(catalog, provider)
            else:
                result = fetch_models(provider, key)
        except ModelsError as error:
            if error is not self.catalog:
                report(error)
            self.failed = True
        self.cache[provider.key] = result
        return result

    def source(self, provider: Provider) -> str:
        """Zusatz für Ergebnisse aus dem Katalog statt aus der Liste des Anbieters."""
        return " laut Katalog" if provider.key in self.from_catalog else ""


def run_list(project: Project, only: list[str] | None) -> int:
    theme = Theme()
    session = Session(project, explain=False)
    out = Printer(project.secrets())
    names = only or ["anthropic", "openai"]
    if not only and project.uses_openrouter():
        names.append("openrouter")
    for name in names:
        provider = PROVIDERS[name]
        models = session.models(provider)
        if models is None:
            continue
        source = f", laut {CATALOG_LABEL}" if provider.key in session.from_catalog else ""
        out.write(theme.heading(f"{provider.label} ({len(models)}{source})"))
        for model in models:
            text = ", ".join(part for part in (model.name, model.detail) if part)
            out.write(theme.line(model.id, text))
    print()
    return 1 if session.failed else 0


def is_setting(entry_name: str) -> bool:
    """Modell-Einstellung: MODEL im Namen, kein Geheimnis und kein Pfad, Adresse o. Ä."""
    return (
        "MODEL" in entry_name.upper()
        and not SECRET_NAME.search(entry_name)
        and not NOT_A_MODEL.search(entry_name)
    )


def _candidate(value: str, hidden: set[str]) -> bool:
    """Kann der Wert eine Modell-ID sein? Nicht, wenn er einem Schlüssel oder einem anderen
    Wert der Dateien gleicht, mit sk- beginnt oder Zeichen enthält, die keine ID hat."""
    return value not in hidden and not value.startswith("sk-") and bool(MODEL_ID.fullmatch(value))


def _shaped(value: str, provider: str) -> bool:
    """Form einer Modell-ID des Anbieters: Nur dann erscheint ein Wert, den die Liste des
    Anbieters nicht führt; ein gelisteter Wert ist durch die Liste belegt."""
    return bool(MODEL_SHAPE[provider].match(value))


@dataclass
class Row:
    label: str
    text: str
    role: str = "DESC"


def run_check(project: Project, update: bool, example: bool) -> int:
    """Prüft jede Modell-Einstellung; was sich nicht prüfen lässt, zählt als offen."""
    theme = Theme()
    session = Session(project)
    out = Printer(project.secrets())
    if not project.files:
        wanted = f"{ENV_FILE} oder {EXAMPLE_FILE}" if example else ENV_FILE
        raise ModelsError(f"Keine {wanted} in {project.root}")
    hidden = {project.key(provider) for provider in PROVIDERS.values()} - {""}
    for env in project.files:
        hidden |= {e.value for e in env.entries if e.value and not is_setting(e.name)}
    root = shlex.quote(str(project.root))
    problems = 0
    fixable = 0
    open_providers: list[str] = []
    for env in project.files:
        if env.ambiguous:
            # Ab dem offenen Anführungszeichen ist unklar, was Wert und was Einstellung ist.
            problems += 1
            out.write(theme.heading(str(env.path)))
            text = "✗ Anführungszeichen ohne Ende: Aufbau nicht prüfbar, nichts geändert"
            out.write(theme.line("—", theme.style(text, "DANGER")))
            continue
        rows: list[Row] = []
        changes: dict[int, str] = {}
        updated: list[tuple[Row, str, str, str]] = []
        for entry in [entry for entry in env.entries if is_setting(entry.name)]:
            if not entry.value:
                rows.append(Row(entry.name, "leer, nicht geprüft"))
                continue
            name = provider_of(entry.name, entry.value)
            if name is None:
                problems += 1
                rows.append(Row(entry.name, "? Anbieter nicht erkannt, nicht geprüft", "WARNING"))
                continue
            provider = PROVIDERS[name]
            unknown_form = f"? Wert nicht als {provider.label}-Modell-ID erkannt, nicht geprüft"
            if not _candidate(entry.value, hidden):
                problems += 1
                rows.append(Row(entry.name, unknown_form, "WARNING"))
                continue
            shaped = _shaped(entry.value, name)
            models = session.models(provider)
            if models is None:
                problems += 1
                shown = entry.value if shaped else "Wert"
                text = f"? {shown}: nicht geprüft ({provider.label})"
                rows.append(Row(entry.name, text, "WARNING"))
                continue
            source = session.source(provider)
            listed = available(entry.value, models)
            if listed:
                alias = f" (Alias für {listed})" if listed != entry.value else ""
                text = f"✓ {entry.value} verfügbar{source}{alias}"
                rows.append(Row(entry.name, text, "SUCCESS"))
                continue
            if not shaped:
                problems += 1
                rows.append(Row(entry.name, unknown_form, "WARNING"))
                continue
            shown = entry.value
            follow = successor(entry.value, models)
            if update and follow and entry.editable:
                changes[entry.line] = follow
                row = Row(entry.name, "")
                updated.append((row, shown, follow, source))
                rows.append(row)
                continue
            problems += 1
            fixable += 1 if follow else 0
            if name not in open_providers:
                open_providers.append(name)
            text = f"✗ {shown}{source} unbekannt oder zurückgezogen"
            text += f"; Nachfolger: {follow}" if follow else "; kein Nachfolger gefunden"
            rows.append(Row(entry.name, text, "DANGER"))
        written = True
        if changes:
            try:
                write_env(env, changes)
            except EnvFileError as error:
                # Die übrigen Dateien prüft der Lauf weiter; die Einträge bleiben offen.
                report(ModelsError(str(error)))
                problems += len(changes)
                written = False
        # Erst nach dem Schreiben steht fest, ob ein Nachfolger eingetragen ist.
        for row, shown, follow, source in updated:
            if written:
                row.text, row.role = f"✓ {shown} → {follow} eingetragen{source}", "SUCCESS"
            else:
                row.text, row.role = f"✗ {shown} → {follow} nicht eingetragen", "DANGER"
        out.write(theme.heading(str(env.path)))
        if not rows:
            out.write(theme.line("—", "keine Modell-Einstellung"))
        for row in rows:
            out.write(theme.line(row.label, theme.style(row.text, row.role)))
    print()
    if problems:
        steps = [f"ai-models --list --provider {name} {root}" for name in open_providers]
        if fixable and not update:
            flags = "--check --update" + (" --example" if example else "")
            steps.insert(0, f"ai-models {flags} {root}")
        indent = str(theme.values.get("THEME_INDENT_HINT", theme.indent_target))
        print(theme.indent_group + theme.style(f"{problems} Einstellungen offen", "DANGER"))
        for step in steps:
            print(indent + theme.style(step, "HINT"))
        print()
    return 1 if problems or session.failed else 0


# ─── Aufruf ────────────────────────────────────────────────────────────────────


class ModelsParser(argparse.ArgumentParser):
    """Optionen nativ, dazu Anbieter und Hinweise als eigene Abschnitte."""

    def format_help(self) -> str:
        theme = Theme()
        formatter = self._get_formatter()
        formatter.add_usage(self.usage, self._actions, self._mutually_exclusive_groups)
        formatter.add_text(self.description)
        formatter.add_rows(
            "Anbieter",
            [
                theme.line(
                    p.key,
                    f"{p.label}, Schlüssel {p.key_variable}; ohne ihn laut {CATALOG_LABEL}"
                    if p.needs_key
                    else f"{p.label}, ohne Schlüssel; nur wenn das Projekt es nutzt",
                )
                for p in PROVIDERS.values()
            ],
        )
        for group in self._action_groups:
            formatter.start_section(group.title)
            formatter.add_arguments(group._group_actions)
            formatter.end_section()
        formatter.add_rows(
            "Hinweise", [theme.line(hint, call, role="VALUE") for hint, call in HINTS]
        )
        return "\n" + formatter.format_help() + "\n"

    def error(self, message: str) -> None:
        self.print_usage(sys.stderr)
        report(ModelsError(message))
        self.exit(2)


DESCRIPTION = """\
Zeigt die Modelle, die Anthropic, OpenAI und OpenRouter gerade anbieten, neueste
zuerst, und prüft die Modell-Einstellungen in der .env eines Projekts dagegen.
Ausgegeben werden nur Variablennamen und Modell-IDs, nie Schlüssel oder andere Werte.

Woher die Angaben kommen:
  Ohne PROJEKT gilt der aktuelle Ordner: seine .env, mit --example auch seine .env.example
  Schlüssel aus PROJEKT/.env, sonst aus der Umgebung; jeder geht nur an seinen Anbieter,
  aus der .env.example liest ai-models nie einen Schlüssel
  Ohne Schlüssel kommen Anthropic und OpenAI aus dem öffentlichen Katalog models.dev:
  ohne zurückgezogene Modelle und nicht kontobezogen; er bekommt keinen Wert der .env
  Geprüft wird jede Variable mit MODEL im Namen, außer mit KEY, TOKEN, SECRET,
  PASSWORD, PATH, DIR, FILE, URL, HOST, PORT, PROVIDER, TIMEOUT oder TEMPERATURE
  Ein Wert erscheint nur, wenn die Liste des Anbieters ihn führt oder er dessen Form hat
  OpenRouter in --list, wenn das Projekt es nutzt: OPENROUTER_API_KEY gesetzt, eine
  OPENROUTER_-Variable in den geprüften Dateien oder openrouter in package.json,
  deno.json, pyproject.toml oder requirements*.txt
  Nachfolger: das neueste Modell derselben Familie beim selben Anbieter

Exit-Code:
  0 alles verfügbar, 1 eine ID unbekannt oder nicht prüfbar, 2 falscher Aufruf"""


def parse_args(arguments: list[str]) -> argparse.Namespace:
    parser = ModelsParser(
        prog="ai-models",
        usage="ai-models --list|--check [--example] [--update] [--provider NAME] [PROJEKT]",
        description=DESCRIPTION,
        formatter_class=HelpFormatter,
        add_help=False,
    )
    parser.color = False  # Farbe kommt nur aus dem Theme.
    targets = parser.add_argument_group("Argumente")
    targets.add_argument(
        "project",
        metavar="PROJEKT",
        nargs="?",
        default=".",
        help="Ordner des Projekts mit der .env; Standard: der aktuelle Ordner.",
    )
    actions = parser.add_argument_group("Aktionen")
    action = actions.add_mutually_exclusive_group()
    action.add_argument(
        "-l", "--list", action="store_true", help="Zeigt die verfügbaren Modelle je Anbieter."
    )
    action.add_argument(
        "-c",
        "--check",
        action="store_true",
        help="Prüft die Modell-Einstellungen der .env des Projekts.",
    )
    options = parser.add_argument_group("Optionen")
    options.add_argument(
        "-e",
        "--example",
        action="store_true",
        help="Nimmt die .env.example dazu: --check prüft auch ihre Einstellungen, "
        "--list sucht auch in ihr nach OpenRouter; Standard: nur die .env.",
    )
    options.add_argument(
        "-u",
        "--update",
        action="store_true",
        help="Bei --check: trägt für jede unbekannte ID den Nachfolger ein; "
        "ohne --update bleiben die Dateien unverändert.",
    )
    options.add_argument(
        "-p",
        "--provider",
        metavar="NAME",
        help="Bei --list nur diese Anbieter: anthropic, openai oder openrouter, auch "
        "abgekürzt (anth, oai); passt ein Teil auf mehrere, erscheint jede Liste (open).",
    )
    options.add_argument("-h", "--help", action="help", help="Zeigt diese Hilfe.")
    parsed = parser.parse_args(arguments or ["--help"])
    if not (parsed.list or parsed.check):
        parser.error("--list oder --check fehlt")
    if parsed.update and not parsed.check:
        parser.error("--update gilt nur mit --check")
    if parsed.provider and not parsed.list:
        parser.error("--provider gilt nur mit --list")
    if parsed.provider is not None:
        found = matching_providers(parsed.provider)
        if not found:
            names = ", ".join(PROVIDERS)
            part = _clean(parsed.provider)
            parser.error(f"--provider {part} passt zu keinem Anbieter: {names}")
        parsed.provider = found
    return parsed


def main(arguments: list[str] | None = None) -> int:
    options = parse_args(sys.argv[1:] if arguments is None else arguments)
    try:
        # Absolut, damit Meldungen den Ordner nennen, auch ohne PROJEKT.
        project = load_project(Path(options.project).absolute(), options.example)
        if options.list:
            return run_list(project, options.provider)
        return run_check(project, options.update, options.example)
    except ModelsError as error:
        report(error)
        return 1
