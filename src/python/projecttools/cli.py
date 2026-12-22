"""Python-Teil der Befehle des pip-Pakets: projecttools, ai-models, changelog, publish
und dockerhub-readme; dazu Übersicht und --skill aller Befehle.

Gestartet werden alle Befehle über den Bash-Starter bin/projecttools: Die
Bash-Werkzeuge ruft er direkt auf, für die übrigen die gleichnamige Funktion
hier. Im installierten Paket liegen die Skripte unter projecttools/tools/, bei
``pipx install -e`` kommen sie direkt aus der Arbeitskopie. Welche Bibliotheken
mitkommen, steht in pyproject.toml.
"""

from __future__ import annotations

import argparse
import os
import runpy
import sys
from dataclasses import dataclass
from importlib import metadata
from pathlib import Path

from projecttools.ui.colors import HelpFormatter, Theme

DISTRIBUTION = "mmit-projecttools"


@dataclass(frozen=True)
class Command:
    """Ein Befehl des Pakets: Zweck für --help und --skill, Wirkung und Anlass für --skill.

    effect nennt mit festen Wörtern, was der Befehl ändern kann: liest, schreibt (Dateien im
    Projekt), beendet (Prozesse), git (Commits, Tags), veröffentlicht (Registry, Docker Hub).
    when nennt die Aufgabe mit den Worten, mit denen ein Agent sie sucht."""

    summary: str
    effect: str
    when: str


COMMANDS = {
    "ai-models": Command(
        "Verfügbare KI-Modelle anzeigen und die Modelle in der .env eines Projekts prüfen",
        "liest, schreibt",
        "welche Modell-IDs Anthropic, OpenAI oder OpenRouter gerade anbieten (`--list`), ob die "
        "Modelle in der `.env` eines Projekts noch gelten (`--check`, mit `--example` auch die "
        "`.env.example`), Nachfolger eintragen (`--check --update`); die `.env` liest nur das "
        "Werkzeug, die Ausgabe nennt nur Variablennamen und Modell-IDs",
    ),
    "docs-check": Command(
        "Nutzerdokumente gegen das Projekt prüfen",
        "liest, schreibt",
        "README oder Doku auf veraltete Befehle, Links, Targets und Variablen prüfen; "
        "`--run --as README.md <entwurf>` prüft einen Entwurf außerhalb des Repos am "
        "späteren Ort; `--ack` quittiert Rückstände in `.docs-check.ack`",
    ),
    "repo-status": Command(
        "Git-Status aller Workspace-Repos",
        "liest",
        "mehrere Repos auf offene Änderungen, ungepushte Commits oder falschen Branch prüfen",
    ),
    "changelog": Command(
        "CHANGELOG.md aus Release-Tags erzeugen",
        "schreibt, git",
        "Changelog erzeugen oder nach einem neuen Release-Tag nachziehen; "
        "`--commit` committet ihn",
    ),
    "dev-ports": Command(
        "Ports des Dev-Stacks anzeigen, benannt ausgeben und freigeben",
        "liest, beendet",
        "Dev-Server scheitert mit „address in use“, Port vor `make dev-up` prüfen, "
        "`make dev-down` soll Ports samt Prozessen freigeben, ein Makefile braucht einen "
        "Port (`--port-of NAME`), herausfinden, welche Anwendung irgendeinen Port belegt "
        "(`--all`), und sie beenden (`--kill --port N --any-dir`); die Ports liest es ohne "
        "Config aus `Procfile.dev` (`--port N`, `PORT=N`) und `server.port` der "
        "Vite-Konfiguration, auch aus der Datei, die `vite --config` nennt",
    ),
    "dockerhub-readme": Command(
        "Container-README nach Docker Hub übertragen",
        "schreibt, veröffentlicht",
        "Beschreibung eines Images auf Docker Hub aus `docker/README.md` aktualisieren",
    ),
    "npm-publish": Command(
        "npm-Paket veröffentlichen, mit Anmeldung und Prüfung",
        "veröffentlicht",
        "npm-Paket in die Registry hochladen oder die npm-Anmeldung prüfen",
    ),
    "publish": Command(
        "Paket vom Release-Tag nach PyPI, TestPyPI oder npm hochladen",
        "veröffentlicht",
        "ein Release auf PyPI oder npm veröffentlichen oder auf TestPyPI proben, nur auf "
        "ausdrückliche Ansage des Menschen; ohne Ansage höchstens `-n`, das nur prüft, ob der "
        "Stand veröffentlicht werden darf",
    ),
    "pkg-link": Command(
        "npm-Paket zwischen lokalem Repo und Registry umschalten",
        "schreibt",
        "eine Abhängigkeit aus dem lokalen Repo statt aus der Registry testen und zurückstellen",
    ),
    "repo-info": Command(
        "Repo-Adresse (https) und letzten Release-Tag ausgeben",
        "liest",
        "Repo-URL oder letzte Version für `make hints` oder ein Skript ermitteln",
    ),
    "screenshots": Command(
        "Anleitungsbilder einer laufenden App nach `.screenshots.conf.json` aufnehmen",
        "liest, schreibt",
        "Screenshots für README oder Doku neu aufnehmen oder auffrischen, etwa wenn docs-check "
        "alternde Bilder meldet; `--doctor` prüft vorher Chrome, Hauptmonitor und Adresse; in "
        "den Zielordner kommen die Bilder nur, wenn alle gelingen",
    ),
    "tag-version": Command(
        "Version auf master heben und taggen, develop vorspulen",
        "schreibt, git",
        "Release erstellen, Version heben und taggen; nie von Hand hochzählen",
    ),
}


@dataclass(frozen=True)
class Example:
    """Typischer Aufruf: hint als Zweck in den Hinweisen von --help (passt in die
    Bezeichnungsspalte des Themes), comment als Kommentar unter Beispiele in --skill."""

    hint: str
    call: str
    comment: str


# Eine Liste für --help und --skill: vollständig, im Projekt-Root lauffähig, --dry-run vor ändernd.
EXAMPLES = (
    Example("Ports-Belegung zeigen", "dev-ports --status", "wer belegt die Ports des Dev-Stacks"),
    Example(
        "Ports vor dev-up", "dev-ports --check", "vor dem Start: Exit 1, wenn ein Port belegt ist"
    ),
    Example("Freigabe ansehen", "dev-ports --kill --dry-run", "zeigen, was beendet würde"),
    Example(
        "Port für Makefile", "dev-ports --port-of backend", "nur der Port des Dienstes backend"
    ),
    Example("Alle offenen Ports", "dev-ports --all", "alle Ports der Maschine samt Anwendung"),
    Example("Status aller Repos", "repo-status --show", "Git-Status aller Repos im Workspace"),
    Example("Doku prüfen", "docs-check --run", "Doku gegen das Projekt prüfen"),
    Example("Changelog-Vorschau", "changelog --dry-run", "Changelog-Vorschau, schreibt nichts"),
    Example(
        "Release taggen",
        'tag-version minor --message "<kurztext>"',
        "Version heben und lokal taggen",
    ),
    Example("Letzter Release-Tag", "repo-info --release-tag", "letzter Release-Tag"),
    Example("Bilder vorab prüfen", "screenshots --doctor", "Chrome, Monitor und App erreichbar"),
    Example("Bilder aufnehmen", "screenshots --run", "alle Bilder aus der Config aufnehmen"),
    Example("KI-Modelle prüfen", "ai-models --check", "Modelle der .env gegen die Anbieter"),
    Example(
        "Release prüfen",
        "publish pypi -n dist/*",
        "prüft Release-Regel und Pakete, lädt nichts hoch",
    ),
)


def tool_root() -> Path:
    """Wurzel mit bash/, deno/ und python/: im Paket tools/, sonst src/."""
    here = Path(__file__).resolve().parent
    bundled = here / "tools"
    return bundled if (bundled / "bash").is_dir() else here.parents[1]


def tool_environment() -> dict[str, str]:
    """BASH_LIBS aus dem BashLib-Paket, außer es ist von außen gesetzt; deno aus dem Paket."""
    environment = dict(os.environ)
    if not environment.get("BASH_LIBS"):
        try:
            import bashlib

            environment["BASH_LIBS"] = str(bashlib.lib_dir())
        except ImportError:
            pass
    try:
        import deno

        deno_dir = str(Path(deno.find_deno_bin()).parent)
        environment["PATH"] = os.pathsep.join([deno_dir, environment.get("PATH", "")])
    except (ImportError, FileNotFoundError):
        pass
    return environment


def python_environment() -> dict[str, str]:
    """tool_environment, dazu PYTHONPATH auf das Paket: Python-Werkzeuge unter
    einem anderen Interpreter (py-run.py, Werkzeug-venv) finden projecttools."""
    environment = tool_environment()
    package_parent = str(Path(__file__).resolve().parents[1])
    environment["PYTHONPATH"] = os.pathsep.join(
        filter(None, [package_parent, environment.get("PYTHONPATH")])
    )
    return environment


# Übergang für alte Python-Starter: Eine editierbare Installation von vor T-101 hat in
# bin/ noch Starter aus [project.scripts], die diese Funktionen aufrufen. Sie laufen
# weiter, bis `make install` sie durch die Bash-Starter (bin/projecttools) ersetzt;
# neue Installationen rufen die Bash-Skripte direkt.
def _run_bash(name: str) -> int:
    script = tool_root() / "bash" / f"{name}.sh"
    environment = tool_environment()
    environment["PROJECTTOOLS_APPNAME"] = name
    os.execve(script, [str(script), *sys.argv[1:]], environment)
    return 1  # pragma: no cover - execve kehrt nicht zurück


def docs_check() -> int:
    return _run_bash("docs-check")


def repo_status() -> int:
    return _run_bash("repo-status")


def dev_ports() -> int:
    return _run_bash("dev-ports")


def npm_publish() -> int:
    return _run_bash("npm-publish")


def pkg_link() -> int:
    return _run_bash("pkg-link")


def repo_info() -> int:
    return _run_bash("repo-info")


def screenshots() -> int:
    return _run_bash("screenshots")


def tag_version() -> int:
    return _run_bash("tag-version")


def _run_python(name: str) -> int:
    """Python-Werkzeug über py-run.py, mit eigener venv aus <name>.requirements.txt.

    Nicht über bash/<name>.sh: Der Link auf py-run.py kommt nicht ins Wheel.
    Die Werkzeug-venv findet projecttools über PYTHONPATH.
    """
    runner = tool_root() / "python" / "py-run.py"
    environment = python_environment()
    environment["PROJECTTOOLS_APPNAME"] = name
    arguments = [sys.executable, str(runner), "--run", name, *sys.argv[1:]]
    os.execve(sys.executable, arguments, environment)
    return 1  # pragma: no cover - execve kehrt nicht zurück


def publish() -> int:
    from projecttools.publish import main as publish_main

    return publish_main()


def ai_models() -> int:
    from projecttools.ai_models import main as ai_models_main

    return ai_models_main()


def dockerhub_readme() -> int:
    return _run_python("dockerhub-readme")


def skill_text() -> str:
    """--skill: die Befehle als Markdown für Agenten, nach der Vorgabe im tools-Skill.

    Befehle, Zweck und Wirkung kommen aus COMMANDS wie bei --help; ein neuer Befehl
    erscheint ohne zweite Textstelle."""
    version = metadata.version(DISTRIBUTION)
    lines = [
        "# projecttools",
        "",
        f"Gemeinsame Entwicklungswerkzeuge für Projekte, Version {version}. Die Befehle "
        "laufen im Projekt-Root; alle Optionen eines Befehls: `<befehl> --help`.",
        "",
        "## Befehle",
        "",
    ]
    lines += [
        f"- `{name}` ({command.effect}): {command.summary}. Wann: {command.when}."
        for name, command in COMMANDS.items()
    ]
    width = max(len(example.call) for example in EXAMPLES)
    lines += ["", "## Beispiele", "", "```sh"]
    lines += [f"{example.call.ljust(width)}  # {example.comment}" for example in EXAMPLES]
    lines += [
        "```",
        "",
        "## Voraussetzungen",
        "",
        "- Eine Config `.<befehl>.conf.sh` im Projekt-Root lesen `docs-check`, `repo-status`, "
        "`pkg-link` und `tag-version`; eine gültige Vorlage geben `docs-check --example`, "
        "`repo-status --example`, `pkg-link --example` und `tag-version --example` aus.",
        "- `dev-ports` liest die Ports ohne Config aus `Procfile.dev` und der "
        "Vite-Konfiguration; eine vorhandene `.dev-ports.conf.sh` gilt weiter, eine Vorlage "
        "dafür gibt es nicht.",
        "- `screenshots` liest `.screenshots.conf.json` im Projekt-Root (JSON, weil Aufnahmen "
        "geordnete Schritte brauchen); eine Vorlage gibt `screenshots --example` aus. Es braucht "
        "Google Chrome (oder `CHROME_PATH`) und eine laufende App unter der Basisadresse.",
        "- `publish` braucht nur für `pypi` und `testpypi` twine in der `.venv` des Projekts "
        "(`make setup`); es nimmt Wheels und sdists. Für `npm` gilt die Anmeldung von "
        "`npm-publish` (`npm-publish --status`).",
    ]
    return "\n".join(lines) + "\n"


def changelog() -> int:
    os.environ.update(tool_environment())
    os.environ.setdefault("PROJECTTOOLS_APPNAME", "changelog")
    script = tool_root() / "python" / "changelog.py"
    sys.argv = [str(script), *sys.argv[1:]]
    runpy.run_path(str(script), run_name="__main__")
    return 0


class OverviewParser(argparse.ArgumentParser):
    """Hilfe mit einer Zeile je Befehl aus COMMANDS und Hinweisen aus EXAMPLES,
    im Layout von changelog."""

    def format_help(self) -> str:
        theme = Theme()
        formatter = self._get_formatter()
        formatter.add_usage(self.usage, self._actions, self._mutually_exclusive_groups)
        formatter.add_text(self.description)
        formatter.add_rows(
            "Befehle", [theme.line(name, entry.summary) for name, entry in COMMANDS.items()]
        )
        for group in self._action_groups:
            formatter.start_section(group.title)
            formatter.add_arguments(group._group_actions)
            formatter.end_section()
        # Wert in der Rolle VALUE wie printThemeValue unter „Hints“ der Bash-Werkzeuge.
        formatter.add_rows("Hinweise", [theme.line(e.hint, e.call, role="VALUE") for e in EXAMPLES])
        # Jede Ausgabe endet mit einer Leerzeile (code-conventions).
        return "\n" + formatter.format_help() + "\n"


def main() -> int:
    parser = OverviewParser(
        prog="projecttools",
        description="Gemeinsame Entwicklungswerkzeuge; Hilfe zu einem Befehl: <befehl> --help",
        formatter_class=HelpFormatter,
        add_help=False,
    )
    parser.color = False  # Farbe kommt nur aus dem Theme, wie bei changelog.
    options = parser.add_argument_group("Optionen")
    options.add_argument("--version", action="store_true", help="Zeigt die installierte Version.")
    options.add_argument(
        "--skill", action="store_true", help="Beschreibt die Befehle für KI-Agenten (Markdown)."
    )
    options.add_argument("-h", "--help", action="help", help="Zeigt diese Hilfe.")
    arguments = parser.parse_args()
    if arguments.version:
        print(metadata.version(DISTRIBUTION))
        return 0
    if arguments.skill:
        sys.stdout.write(skill_text())
        return 0
    parser.print_help()
    return 0
