"""Python-Ausgabe im Theme von clitheme gegen BashLib cli.lib.sh prüfen.

clitheme und BashLib (BASH_LIBS) sind Voraussetzung; ohne sie scheitern die
Tests, statt übersprungen zu werden.
"""

import os
import re
import subprocess
import sys
from pathlib import Path

import pytest
from projecttools.ui import colors
from projecttools.ui.colors import Theme

ROOT = Path(__file__).resolve().parents[2]
RUNNER = ROOT / "src/bash/py-run.sh"
LABELS = ["-o | --output OUTPUT", "eine Option, die länger als die erste Spalte ist"]


def bash_libs() -> str:
    """BASH_LIBS aus der Umgebung, sonst bashlib-path der .venv."""
    return (
        os.environ.get("BASH_LIBS")
        or subprocess.check_output([str(ROOT / ".venv/bin/bashlib-path")], text=True).strip()
    )


def via_bashlib(script: str, *args: str, terminal: bool = False) -> str:
    """Führt BashLib-Aufrufe aus; mit `terminal` in einem Terminal (Farben an)."""
    command = ["bash", "-c", f'. "$1/cli.lib.sh"; {script}', "_", bash_libs(), *args]
    env = {key: value for key, value in os.environ.items() if key != "NO_COLOR"}
    if not terminal:
        env["NO_COLOR"] = "1"
        return subprocess.check_output(command, text=True, env=env)
    # script schreibt CRLF und vorab das Echo des Dateiendes (^D und zwei Backspaces).
    output = subprocess.check_output(["script", "-q", "/dev/null", *command], text=True, env=env)
    output = output.replace("\r\n", "\n")
    return output[4:] if output.startswith("^D\b\b") else output


class Terminal:
    """Strom, der wie ein Terminal aussieht."""

    def isatty(self) -> bool:
        return True


def test_line_and_heading_match_bashlib_without_colors(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("NO_COLOR", "1")
    theme = Theme()
    for label in LABELS:
        assert theme.line(label, "Beschreibung") == via_bashlib(
            'usageLine "$2" "Beschreibung"', label
        )
    assert theme.heading("Optionen") == via_bashlib('printThemeHeading "$2"', "Optionen")


def test_line_and_heading_match_bashlib_with_colors(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("NO_COLOR", raising=False)
    monkeypatch.setenv("TERM", "xterm-256color")
    theme = Theme()
    terminal = Terminal()
    for label in LABELS:
        assert theme.line(label, "Beschreibung", terminal) == via_bashlib(
            'usageLine "$2" "Beschreibung"', label, terminal=True
        )
    assert theme.heading("Optionen", terminal) == via_bashlib(
        'printThemeHeading "$2"', "Optionen", terminal=True
    )


def test_theme_comes_from_clitheme(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Einrückung und Spalten stammen aus clitheme, nicht aus eigenen Vorgaben (Stub)."""
    stub = tmp_path / "clitheme"
    stub.write_text(
        "#!/bin/sh\n"
        'echo \'{"THEME_NAME": "stub", "THEME_INDENT_GROUP": ">", "THEME_INDENT_TARGET": "   ",'
        ' "THEME_WIDTH_TARGET": 12, "THEME_COLUMN_GAP": 4, "THEME_WIDTH_HELP": 80,'
        ' "THEME_GROUP_SPACING": 0}\'\n'
    )
    stub.chmod(0o755)
    monkeypatch.setenv("PATH", f"{tmp_path}:{os.environ['PATH']}")
    monkeypatch.setenv("NO_COLOR", "1")
    colors.theme_values.cache_clear()
    try:
        theme = Theme()
        assert theme.name == "stub"
        assert theme.line("label", "description").index("description") == 19
        long_line = theme.line("a label longer than twelve", "description").splitlines()[1]
        assert long_line.index("description") == 19
        assert theme.heading("Gruppe") == ">Gruppe\n"
    finally:
        colors.theme_values.cache_clear()


def test_without_clitheme_the_tool_stops_with_a_message(tmp_path: Path) -> None:
    """clitheme ist Voraussetzung: ohne clitheme im PATH eine Meldung, kein Traceback."""
    result = subprocess.run(
        [sys.executable, "-c", "from projecttools.ui.colors import Theme; Theme()"],
        env={"PATH": str(tmp_path), "PYTHONPATH": str(ROOT / "src/python")},
        text=True,
        capture_output=True,
    )
    assert result.returncode == 1
    lines = result.stderr.splitlines()
    assert lines[0].strip() == "✗ clitheme fehlt", result.stderr
    assert lines[1].strip() == colors.CLITHEME_INSTALL, result.stderr
    assert "Traceback" not in result.stderr


def help_line(output: str, label: str) -> tuple[str, str]:
    """Zeile der Hilfe mit dieser Option und ihre Beschreibung."""
    line = next(line for line in output.splitlines() if line.strip().startswith(label))
    return line, line.split(label, 1)[1].strip()


@pytest.mark.parametrize(
    "command",
    [
        [str(RUNNER), "--run", "changelog", "--help"],
        [str(RUNNER), "--run", "dockerhub-readme", "--help"],
        [str(RUNNER), "--help"],
        [sys.executable, "-c", "from projecttools.cli import main; main()", "--help"],
    ],
    ids=["changelog", "dockerhub-readme", "py-run", "projecttools"],
)
def test_tool_help_has_the_columns_of_usageline(command: list[str], tmp_path: Path) -> None:
    """Die Hilfe der Python-Werkzeuge hat dieselben Spalten wie usageLine aus BashLib."""
    env = {
        **os.environ,
        "NO_COLOR": "1",
        "PYTHONPATH": str(ROOT / "src/python"),
        "XDG_CACHE_HOME": str(tmp_path / "cache"),
    }
    output = subprocess.run(command, env=env, text=True, capture_output=True).stdout
    label = "-h | --help"
    line, description = help_line(output, label)
    assert line + "\n" == via_bashlib('usageLine "$2" "$3"', label, description), output
    assert not re.search(r"\033\[", output)


@pytest.mark.parametrize(
    "arguments, status",
    [
        ([], 0),
        (["--help"], 0),
        (["--list"], 0),
        (["--run"], 2),
        (["--run", "missing"], 2),
        (["--unknown"], 2),
    ],
)
def test_runner_help_list_and_errors_do_not_install(
    arguments: list[str], status: int, tmp_path: Path
) -> None:
    result = subprocess.run(
        [str(RUNNER), *arguments],
        env={**os.environ, "XDG_CACHE_HOME": str(tmp_path / "cache"), "LANGUAGE": "en"},
        text=True,
        capture_output=True,
    )
    assert result.returncode == status, result.stderr
    assert "Traceback" not in result.stderr
    if arguments == ["--list"]:
        assert "changelog" in result.stdout and "dockerhub-readme" in result.stdout
        assert "colors" not in result.stdout and "py-run" not in result.stdout
    assert not (tmp_path / "cache" / "projecttools").exists()


def test_runner_forwards_help_without_installation(tmp_path: Path) -> None:
    result = subprocess.run(
        [str(RUNNER), "--run", "changelog", "--help"],
        env={**os.environ, "XDG_CACHE_HOME": str(tmp_path / "cache")},
        text=True,
        capture_output=True,
    )
    assert result.returncode == 0, result.stderr
    assert "--generate" in result.stdout
    assert not (tmp_path / "cache" / "projecttools").exists()


def test_runner_forwards_exit_code_without_environment(tmp_path: Path) -> None:
    result = subprocess.run(
        [str(RUNNER), "--run", "changelog.py", "--unknown"],
        env={**os.environ, "XDG_CACHE_HOME": str(tmp_path / "cache")},
        text=True,
        capture_output=True,
    )
    assert result.returncode == 2
    assert "unrecognized arguments" in result.stderr or "required" in result.stderr
    assert not (tmp_path / "cache" / "projecttools").exists()
