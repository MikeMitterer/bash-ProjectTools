"""publish: ein Paket vom Release-Tag nach PyPI, TestPyPI oder npm hochladen.

Konzept: docs/konzepte/publish.md. Vor PyPI und npm gilt die Release-Regel:
sauberer Stand, Release-Tag der Version auf HEAD, derselbe Tag in origin.
Hochgeladen wird mit dem Werkzeug des Kanals (twine aus der .venv des Projekts,
npm-publish aus ProjectTools); nur dieses liest Zugangsdaten. publish fragt
nach keinem Passwort und öffnet weder ~/.pypirc noch die npm-Konfiguration.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

from projecttools.git_access.release import ReleaseRepository, tag_version
from projecttools.ui.colors import HelpFormatter, Theme

# Git-Variablen des Aufrufers (etwa aus einem Hook) gehen nicht an die Werkzeuge weiter.
GIT_VARIABLES = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")


@dataclass(frozen=True)
class Channel:
    """Ein Ziel von publish: Hilfetext und ob die Release-Regel gilt."""

    summary: str
    release_rule: bool


# Positivliste: Der Name geht bei PyPI als Abschnitt von ~/.pypirc an twine.
CHANNELS = {
    "pypi": Channel("Paket auf PyPI veröffentlichen, nur vom Release-Tag", True),
    "testpypi": Channel("Probelauf auf TestPyPI, auch ohne Release-Tag", False),
    "npm": Channel("npm-Paket veröffentlichen, nur vom Release-Tag", True),
}

HINTS = (
    ("Erst prüfen", "publish pypi -n dist/*"),
    ("Probe auf TestPyPI", "publish testpypi dist/*"),
    ("Nach PyPI", "publish pypi dist/*"),
    ("npm-Paket", "publish npm"),
)


class PublishError(Exception):
    """Abbruch mit Meldung und dem nächsten Befehl für den Leser."""

    def __init__(self, message: str, next_step: str = "") -> None:
        super().__init__(message)
        self.next_step = next_step


class PublishParser(argparse.ArgumentParser):
    """Optionen nativ, dazu Kanäle und Hinweise als eigene Abschnitte."""

    def format_help(self) -> str:
        theme = Theme()
        formatter = self._get_formatter()
        formatter.add_usage(self.usage, self._actions, self._mutually_exclusive_groups)
        formatter.add_text(self.description)
        formatter.add_rows(
            "Kanäle", [theme.line(name, channel.summary) for name, channel in CHANNELS.items()]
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
        report(PublishError(message))
        self.exit(2)


def parse_args(arguments: list[str]) -> argparse.Namespace:
    parser = PublishParser(
        prog="publish",
        usage="publish pypi|testpypi|npm [-n] [DATEI ...]",
        description="Lädt ein gebautes Paket hoch. Nach PyPI und npm nur von einem "
        "sauberen Stand, auf dem der Release-Tag der Version liegt und der auch in "
        "origin liegt; eine Version nehmen beide nur einmal an.",
        formatter_class=HelpFormatter,
        add_help=False,
    )
    parser.color = False  # Farbe kommt nur aus dem Theme.
    targets = parser.add_argument_group("Argumente")
    targets.add_argument("channel", metavar="KANAL", help="Wohin: pypi, testpypi oder npm.")
    targets.add_argument(
        "files",
        metavar="DATEI",
        nargs="*",
        help="Gebaute Paketdateien, etwa dist/*; bei npm keine.",
    )
    options = parser.add_argument_group("Optionen")
    options.add_argument(
        "-n",
        "--dry-run",
        action="store_true",
        help="Nur prüfen, nichts hochladen.",
    )
    options.add_argument("-h", "--help", action="help", help="Zeigt diese Hilfe.")
    parsed = parser.parse_args(arguments or ["--help"])
    if parsed.channel not in CHANNELS:
        parser.error(f"Unbekannter Kanal {parsed.channel!r}; erlaubt: {', '.join(CHANNELS)}")
    if parsed.channel == "npm" and parsed.files:
        parser.error("npm lädt das Paket im aktuellen Ordner hoch, ohne Dateien")
    if parsed.channel != "npm" and not parsed.files:
        parser.error("Dateien fehlen, etwa dist/*")
    return parsed


def report(error: PublishError) -> None:
    theme = Theme()
    print(
        theme.indent_group + theme.style("✗ " + str(error), "DANGER", sys.stderr), file=sys.stderr
    )
    if error.next_step:
        indent = str(theme.values.get("THEME_INDENT_HINT", theme.indent_target))
        print(indent + theme.style(error.next_step, "HINT", sys.stderr), file=sys.stderr)


def report_success(message: str) -> None:
    theme = Theme()
    print(theme.indent_group + theme.style("✓ " + message, "SUCCESS"))


# Paketformate für PyPI: Wheel name-version-…whl, sdist name-version.tar.gz oder .zip.
SDIST_SUFFIXES = (".tar.gz", ".zip")


def file_version(name: str) -> str | None:
    """Version aus dem Dateinamen eines Pakets; None für andere Dateien (etwa .asc)."""
    if name.endswith(".whl"):
        parts = name.split("-")
        return parts[1] if len(parts) >= 3 else ""
    for suffix in SDIST_SUFFIXES:
        if name.endswith(suffix):
            # Der Name im sdist ist normalisiert (_ statt -); die Version folgt dem letzten -.
            stem, _, version = name.removesuffix(suffix).rpartition("-")
            return version if stem else ""
    return None


def package_version(files: list[str]) -> str:
    """Version der übergebenen Pakete; alle Wheels und sdists müssen dieselbe tragen."""
    found = {Path(file).name: file_version(Path(file).name) for file in files}
    packages = {name: version for name, version in found.items() if version is not None}
    if not packages:
        raise PublishError("Kein Paket (Wheel oder sdist) unter den Dateien", "make build")
    unnamed = [name for name, version in packages.items() if not version]
    if unnamed:
        raise PublishError(f"Paketname ohne Version: {', '.join(unnamed)}", "make build")
    versions = set(packages.values())
    if len(versions) > 1:
        raise PublishError(f"Pakete mit verschiedenen Versionen: {', '.join(sorted(versions))}")
    return versions.pop()


def npm_version(directory: Path) -> str:
    try:
        version = json.loads((directory / "package.json").read_text(encoding="utf-8"))["version"]
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise PublishError(f"Keine Version aus package.json lesbar ({error})") from error
    return str(version)


def check_release_rule(repository: ReleaseRepository, version: str) -> str:
    """Die drei Punkte der Release-Regel; gibt den Release-Tag zurück."""
    changed = repository.changed_paths()
    if changed:
        raise PublishError(
            f"Stand nicht sauber: {', '.join(changed)}",
            "Committen oder entfernen; Build-Ergebnisse wie dist/ gehören in .gitignore",
        )
    at_head = repository.release_tags(points_at="HEAD")
    matching = [tag for tag in at_head if tag_version(tag) == version]
    if not matching and repository.head_parents():
        # make tag-* committet CHANGELOG.md nach dem Tag: Der Tag darf eins tiefer liegen.
        at_parent = repository.release_tags(points_at="HEAD^")
        matching = [tag for tag in at_parent if tag_version(tag) == version]
        problem = repository.changelog_commit_problem() if matching else None
        if problem:
            raise PublishError(
                f"Nach dem Release-Tag {matching[-1]} folgt ein Commit, der kein reiner "
                f"Changelog-Commit ist: {problem}",
                f"Neues Release mit make tag-patch, tag-minor oder tag-major, oder das Release "
                f"selbst: git switch --detach {matching[-1]}",
            )
    if not matching:
        others = f" (HEAD trägt {', '.join(at_head)})" if at_head else ""
        elsewhere = [tag for tag in repository.release_tags() if tag_version(tag) == version]
        next_step = (
            f"git switch --detach {elsewhere[-1]}"
            if elsewhere
            else "Erst ein Release taggen: make tag-patch, make tag-minor oder make tag-major"
        )
        raise PublishError(f"Auf HEAD liegt kein Release-Tag v{version}+…{others}", next_step)
    tag = matching[-1]
    try:
        remote = repository.remote_tag_object(tag)
    except subprocess.CalledProcessError as error:
        raise PublishError(
            f"origin nicht erreichbar: {error.stderr.strip() or error}", "git remote -v"
        ) from error
    if remote is None:
        raise PublishError(f"Tag {tag} liegt nur lokal", "git push --follow-tags")
    if remote != repository.tag_object(tag):
        raise PublishError(
            f"Tag {tag} zeigt in origin auf ein anderes Objekt",
            f"git ls-remote --tags origin refs/tags/{tag}",
        )
    return tag


def tool_run(command: list[str], environment: dict[str, str] | None = None) -> int:
    """Startet ein Werkzeug als Argumentliste ohne Shell und ohne Git-Variablen."""
    environment = dict(os.environ if environment is None else environment)
    for name in GIT_VARIABLES:
        environment.pop(name, None)
    return subprocess.run(command, env=environment, check=False).returncode


def twine(root: Path) -> Path:
    path = root / ".venv" / "bin" / "twine"
    if not os.access(path, os.X_OK):
        raise PublishError("twine fehlt in der .venv des Projekts", "make setup")
    return path


def publish_python(channel: str, files: list[str], root: Path, dry_run: bool) -> int:
    command = str(twine(root))
    if tool_run([command, "check", "--strict", "--", *files]) != 0:
        raise PublishError("twine check meldet Fehler in den Paketdateien", "make build")
    if dry_run:
        report_success(f"Probelauf: {len(files)} Dateien bereit für {channel}, nichts hochgeladen")
        return 0
    upload = [command, "upload", "--non-interactive", "--repository", channel, "--", *files]
    if tool_run(upload) != 0:
        raise PublishError(
            f"Hochladen nach {channel} gescheitert; eine schon hochgeladene Version nimmt "
            "der Index nicht noch einmal an",
            f"Abschnitt [{channel}] mit username = __token__ und Token in ~/.pypirc prüfen",
        )
    report_success(f"{len(files)} Dateien nach {channel} hochgeladen")
    return 0


def publish_npm(dry_run: bool) -> int:
    """Übergibt an npm-publish; dessen Exit-Code ist der von publish."""
    from projecttools.cli import tool_environment, tool_root

    script = tool_root() / "bash" / "npm-publish.sh"
    environment = tool_environment()
    environment["PROJECTTOOLS_APPNAME"] = "npm-publish"
    return tool_run([str(script), "--status" if dry_run else "--publish"], environment)


def run(options: argparse.Namespace) -> int:
    repository = ReleaseRepository(Path.cwd())
    try:
        root = Path(repository.root())
    except subprocess.CalledProcessError as error:
        raise PublishError("Kein Git-Repository", "Im Projekt-Root aufrufen") from error
    if CHANNELS[options.channel].release_rule:
        if options.channel == "npm":
            version = npm_version(Path.cwd())
        else:
            version = package_version(options.files)
        tag = check_release_rule(ReleaseRepository(root), version)
        report_success(f"Release-Regel erfüllt: {tag}")
    if options.channel == "npm":
        return publish_npm(options.dry_run)
    return publish_python(options.channel, options.files, root, options.dry_run)


def main(arguments: list[str] | None = None) -> int:
    options = parse_args(sys.argv[1:] if arguments is None else arguments)
    try:
        return run(options)
    except PublishError as error:
        report(error)
        return 1
    except subprocess.CalledProcessError as error:
        command = " ".join(error.cmd) if isinstance(error.cmd, list) else str(error.cmd)
        detail = (error.stderr or "").strip()
        report(PublishError(f"{command} scheiterte mit Exit {error.returncode}: {detail}"))
        return 1
