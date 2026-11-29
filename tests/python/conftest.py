"""Python-Quellverzeichnis auch für importlib-basierte Modultests verfügbar machen.

Dazu `stdlib_tools`: eine Arbeitskopie mit einem Beispielwerkzeug, das nur die
Standardbibliothek braucht. Daran prüfen die Tests von py-run den Weg ohne Installation;
die ausgelieferten Werkzeuge brauchen inzwischen alle Pakete (changelog cli_theme,
dockerhub-readme eine eigene venv).
"""

import shutil
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/python"))

# Beispielwerkzeug wie changelog früher: Aktion als Pflichtwahl, Exit 2 bei falschem Aufruf.
DEMO = '''#!/usr/bin/env python3
"""Beispielwerkzeug der Tests, nur Standardbibliothek."""

import argparse
import sys


def main(arguments: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="demo", description="Beispielwerkzeug.")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("-g", "--generate", action="store_true", help="Schreibt.")
    action.add_argument("-n", "--dry-run", action="store_true", help="Zeigt nur.")
    options = parser.parse_args(arguments or ["--help"])
    print("generate" if options.generate else "dry-run")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
'''


@pytest.fixture
def stdlib_tools(tmp_path: Path) -> Path:
    """Kopie von src/ und pyproject.toml unter tmp_path/projecttools mit src/python/demo.py."""
    copy = tmp_path / "projecttools"
    shutil.copytree(
        ROOT / "src",
        copy / "src",
        symlinks=True,
        ignore=shutil.ignore_patterns("__pycache__", "*.egg-info"),
    )
    shutil.copy2(ROOT / "pyproject.toml", copy / "pyproject.toml")
    demo = copy / "src/python/demo.py"
    demo.write_text(DEMO, encoding="utf-8")
    demo.chmod(0o755)
    return copy
