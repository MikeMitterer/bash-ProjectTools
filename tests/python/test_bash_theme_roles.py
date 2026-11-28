"""Bash-Werkzeuge geben nur über Theme-Rollen aus cli.lib.sh von CLITheme aus.

Grundfarben der festen Palette (colors.lib.sh) wirken unabhängig von CLI_THEME,
NO_COLOR und Pipes; die Theme-Helfer (printThemeStatus, printThemeValue,
printThemeHint, usageLine, themeAccent, THEME_COLOR_*) nicht.
"""

import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = sorted((ROOT / "src/bash").glob("*.sh"))
BASIC_COLORS = re.compile(
    r"\$\{?(RED|GREEN|YELLOW|ORANGE|BLUE|LIGHT_BLUE|CYAN|NC|BOLD|SUCCESS|INFO|WARNING|ERROR)\b"
)


@pytest.mark.parametrize("script", SCRIPTS, ids=[path.name for path in SCRIPTS])
def test_script_uses_no_basic_colors(script: Path) -> None:
    lines = script.read_text(encoding="utf-8").splitlines()
    found = [
        f"{script.name}:{number}: {line.strip()}"
        for number, line in enumerate(lines, start=1)
        if BASIC_COLORS.search(line)
    ]
    assert not found, "Grundfarben statt Theme-Rollen:\n" + "\n".join(found)
