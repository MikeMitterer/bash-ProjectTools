"""Befehle des pip-Pakets: projecttools, docs-check, repo-status, changelog,
dev-ports, dockerhub-readme, npm-publish, pkg-link, release und repo-info.

Die Befehle starten die Skripte aus src/ unverändert. Im installierten Paket
liegen sie unter projecttools/tools/, bei ``pipx install -e`` kommen sie direkt
aus der Arbeitskopie. Welche Bibliotheken mitkommen, steht in pyproject.toml.
"""

from __future__ import annotations

import argparse
import os
import runpy
import sys
from importlib import metadata
from pathlib import Path

from projecttools.ui.colors import HelpFormatter, Theme

DISTRIBUTION = "mmit-projecttools"
COMMANDS = {
    "docs-check": "Nutzerdokumente gegen das Projekt prüfen",
    "repo-status": "Git-Status aller Workspace-Repos",
    "changelog": "CHANGELOG.md aus Release-Tags erzeugen",
    "dev-ports": "Ports des Dev-Stacks anzeigen und freigeben",
    "dockerhub-readme": "Container-README nach Docker Hub übertragen",
    "npm-publish": "npm-Paket veröffentlichen, mit Anmeldung und Prüfung",
    "pkg-link": "npm-Paket zwischen lokalem Repo und Registry umschalten",
    "release": "Release auf master: Version, Tag, Changelog, develop vorspulen",
    "repo-info": "Repo-Adresse (https) und letzten Release-Tag ausgeben",
}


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


def _run_bash(name: str, environment: dict[str, str] | None = None) -> int:
    script = tool_root() / "bash" / f"{name}.sh"
    environment = environment or tool_environment()
    # Hilfe und Tipps nennen den Befehl, nicht das Skript im Paket.
    environment["PROJECTTOOLS_APPNAME"] = name
    os.execve(script, [str(script), *sys.argv[1:]], environment)
    return 1  # pragma: no cover - execve kehrt nicht zurück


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


def release() -> int:
    """release.sh ruft changelog über py-run.py mit dem Interpreter dieses Pakets auf."""
    environment = python_environment()
    environment["PROJECTTOOLS_PYTHON"] = sys.executable
    return _run_bash("release", environment)


def repo_info() -> int:
    return _run_bash("repo-info")


def dockerhub_readme() -> int:
    return _run_python("dockerhub-readme")


def changelog() -> int:
    os.environ.update(tool_environment())
    os.environ.setdefault("PROJECTTOOLS_APPNAME", "changelog")
    script = tool_root() / "python" / "changelog.py"
    sys.argv = [str(script), *sys.argv[1:]]
    runpy.run_path(str(script), run_name="__main__")
    return 0


class OverviewParser(argparse.ArgumentParser):
    """Hilfe mit einer Zeile je Befehl aus COMMANDS, im Layout von changelog."""

    def format_help(self) -> str:
        theme = Theme()
        formatter = self._get_formatter()
        formatter.add_usage(self.usage, self._actions, self._mutually_exclusive_groups)
        formatter.add_text(self.description)
        # Eigener Abschnitt über denselben Weg wie die Optionen: gleiche Überschrift.
        formatter.start_section("Befehle")
        formatter._add_item(
            lambda: "".join(theme.line(name, text) for name, text in COMMANDS.items()), []
        )
        formatter.end_section()
        for group in self._action_groups:
            formatter.start_section(group.title)
            formatter.add_arguments(group._group_actions)
            formatter.end_section()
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
    options.add_argument("-h", "--help", action="help", help="Zeigt diese Hilfe.")
    arguments = parser.parse_args()
    if arguments.version:
        print(metadata.version(DISTRIBUTION))
        return 0
    parser.print_help()
    return 0
