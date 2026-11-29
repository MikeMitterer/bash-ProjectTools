"""Gemeinsame CLI-Farben und Layout aus clitheme; Standardbibliothek.

Bleibt unter älterem Python importierbar: py-run.py meldet damit einen zu alten
Interpreter (tests/python/test_runner_minimum_python.py).

Farben und Abstände kommen von clitheme (`clitheme export --json`, CLI_THEME
wählt das Theme), wie bei cli.lib.sh und make.lib.sh von CLITheme für Bash
und Makefiles. Eine Zeile sieht aus wie themeLine/usageLine aus cli.lib.sh,
eine Überschrift wie printThemeHeading. clitheme ist Voraussetzung; ohne clitheme
endet das Werkzeug mit einer Meldung.
"""

from __future__ import annotations

import argparse
import functools
import json
import os
import re
import subprocess
import sys
from typing import TextIO

RESET = "\033[0m"
ANSI = re.compile(r"\033\[[0-9;]*m")
CLITHEME_INSTALL = "pipx install git+https://github.com/MikeMitterer/python-clitheme.git"


@functools.lru_cache(maxsize=None)
def theme_values() -> dict:
    """Theme aus `clitheme export --json`, einmal je Prozess gelesen."""
    try:
        result = subprocess.run(
            ["clitheme", "export", "--json"], capture_output=True, text=True, check=False
        )
    except OSError:
        # Befund, darunter der nächste Schritt in einer eigenen Zeile (wie THEME_NOTICE).
        sys.exit(f"  ✗ clitheme fehlt\n       {CLITHEME_INSTALL}")
    if result.returncode != 0:
        sys.exit(f"✗ clitheme export --json scheiterte: {result.stderr.strip()}")
    return json.loads(result.stdout)


def plain(text: str) -> str:
    """Text ohne Farb-Escape-Folgen (themePlain)."""
    return ANSI.sub("", text)


def color_wanted(stream: TextIO) -> bool:
    """Farben wie themeStyle in BashLib: Terminal, ohne NO_COLOR, ohne TERM=dumb."""
    return stream.isatty() and "NO_COLOR" not in os.environ and os.environ.get("TERM") != "dumb"


class Theme:
    """Einrückungen, Spalten und Farben des Themes von clitheme."""

    def __init__(self) -> None:
        self.values = theme_values()
        self.name = str(self.values.get("THEME_NAME", ""))
        self.indent_group = str(self.values["THEME_INDENT_GROUP"])
        self.indent_target = str(self.values["THEME_INDENT_TARGET"])
        self.width_target = int(self.values["THEME_WIDTH_TARGET"])
        self.column_gap = max(1, int(self.values["THEME_COLUMN_GAP"]))
        self.width_help = int(self.values["THEME_WIDTH_HELP"])
        self.group_spacing = max(0, int(self.values["THEME_GROUP_SPACING"]))

    @property
    def description_column(self) -> int:
        """Nullbasierte Position der Beschreibung."""
        return len(self.indent_target) + self.width_target + self.column_gap

    def style(self, text: str, role: str, stream: TextIO | None = None) -> str:
        """Text in einer Rolle; Pipe, NO_COLOR und TERM=dumb ohne Escape-Folgen."""
        stream = sys.stdout if stream is None else stream
        code = str(self.values.get(f"THEME_COLOR_{role}", ""))
        return f"{code}{text}{RESET}" if code and color_wanted(stream) else plain(text)

    def heading(self, text: str, stream: TextIO | None = None) -> str:
        """Überschrift wie printThemeHeading, mit Leerzeilen davor und Zeilenende."""
        styled = self.style(text, "GROUP", stream)
        return "\n" * self.group_spacing + self.indent_group + styled + "\n"

    def line(
        self, label: str, description: str, stream: TextIO | None = None, role: str = "DESC"
    ) -> str:
        """Zwei Spalten wie themeLine und usageLine in BashLib, mit Zeilenende; role
        färbt die rechte Spalte (VALUE wie printThemeValue)."""
        prefix = self.indent_target + self.style(label, "TARGET", stream)
        length = len(plain(label))
        if length > self.width_target:
            prefix += "\n" + " " * self.description_column
        else:
            prefix += " " * (self.width_target - length + self.column_gap)
        return prefix + self.style(description, role, stream) + "\n"


class HelpFormatter(argparse.RawDescriptionHelpFormatter):
    """Native Parser-Optionen, gemeinsame Spalten und Umbruch vor langen Hilfen."""

    def __init__(self, prog: str, **kwargs: object) -> None:
        self.theme = Theme()
        kwargs.setdefault("width", self.theme.width_help)
        super().__init__(prog, **kwargs)

    def start_section(self, heading: str | None) -> None:
        """Gruppen mit gemeinsamer Einrückung und Theme-Farbe."""
        if heading is not None:
            heading = self.theme.indent_group + self.theme.style(heading, "GROUP")
        super().start_section(heading)

    def _format_action_invocation(self, action: argparse.Action) -> str:
        if not action.option_strings:
            return super()._format_action_invocation(action)
        label = " | ".join(action.option_strings)
        if len(action.option_strings) == 1 and label.startswith("--"):
            label = "     " + label
        if action.nargs != 0:
            if action.nargs == argparse.REMAINDER:
                label += " " + (action.metavar or action.dest.upper()) + " [ARGS ...]"
            else:
                label += " " + self._format_args(action, action.metavar or action.dest.upper())
        return label

    def _format_action(self, action: argparse.Action) -> str:
        label = self._format_action_invocation(action)
        description = self._expand_help(action) if action.help else ""
        width = max(20, self.theme.width_help - self.theme.description_column)
        lines = self._split_lines(description, width) or [""]
        result = self.theme.line(label, lines[0])
        for line in lines[1:]:
            result += " " * self.theme.description_column + self.theme.style(line, "DESC") + "\n"
        for subaction in self._iter_indented_subactions(action):
            result += self._format_action(subaction)
        return result

    def _format_text(self, text: str) -> str:
        result = super()._format_text(text)
        if "\n" not in text:
            return result
        lines = result.splitlines()
        for index, line in enumerate(lines):
            if line.endswith(":") and not line.startswith(" "):
                lines[index] = self.theme.indent_group + self.theme.style(line, "GROUP")
            elif line.startswith("  "):
                lines[index] = self.theme.indent_target + self.theme.style(line.strip(), "SUCCESS")
        return "\n".join(lines) + "\n"

    def add_rows(self, title: str, rows: list[str]) -> None:
        """Eigener Abschnitt aus fertigen Zeilen (Theme.line), über denselben Weg wie
        die Optionen: gleiche Überschrift und Abstände, etwa für „Hinweise“."""
        self.start_section(title)
        self._add_item(lambda: "".join(rows), [])
        self.end_section()

    def format_help(self) -> str:
        """Abstände zwischen Abschnitten aus derselben Theme-Einstellung."""
        text = super().format_help()
        return re.sub(r"\n{2,}", "\n" * (self.theme.group_spacing + 1), text)
