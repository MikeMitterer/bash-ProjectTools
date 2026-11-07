"""Mindestversion des Runners: requires-python aus pyproject.toml ist die einzige Quelle.

Ein zu alter Interpreter wird abgewiesen oder durch einen passenden ersetzt.
Deterministisch über eine Kopie mit unerreichbarer Mindestversion; dazu mit
einem echten älteren Python, wenn eines auf dem Rechner liegt.
"""

import os
import re
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
REQUIRES = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))["project"][
    "requires-python"
]
MINIMUM = tuple(int(part) for part in re.fullmatch(r">=(\d+)\.(\d+)", REQUIRES).groups())


def environment(tmp_path: Path, **values: str) -> dict[str, str]:
    """Englische Meldungen, eigener Cache, kein PYTHON_BOOTSTRAP aus der Shell."""
    result = {k: v for k, v in os.environ.items() if k != "PYTHON_BOOTSTRAP"}
    result.update(LANGUAGE="en", XDG_CACHE_HOME=str(tmp_path / "cache"), **values)
    return result


def copy_with_minimum(tmp_path: Path, requires: str) -> Path:
    """Arbeitskopie mit src/ und pyproject.toml, requires-python ersetzt."""
    copy = tmp_path / "projecttools"
    shutil.copytree(
        ROOT / "src",
        copy / "src",
        symlinks=True,
        ignore=shutil.ignore_patterns("__pycache__", "*.egg-info"),
    )
    text = (ROOT / "pyproject.toml").read_text(encoding="utf-8")
    text, count = re.subn(
        r'^requires-python = ".*"$', f'requires-python = "{requires}"', text, flags=re.M
    )
    assert count == 1
    (copy / "pyproject.toml").write_text(text, encoding="utf-8")
    return copy


def test_requires_python_is_314() -> None:
    """Die Hausvorgabe steht an der einzigen Stelle."""
    assert REQUIRES == ">=3.14"


@pytest.mark.parametrize("override", [True, False])
@pytest.mark.parametrize("entry", ["python", "bash"])
def test_too_old_interpreter_is_rejected(tmp_path: Path, entry: str, override: bool) -> None:
    """Die Grenze kommt aus requires-python; die Meldung nennt sie und PYTHON_BOOTSTRAP."""
    copy = copy_with_minimum(tmp_path, ">=3.99")
    command = (
        [sys.executable, str(copy / "src/python/py-run.py")]
        if entry == "python"
        else [str(copy / "src/bash/py-run.sh")]
    )
    values = {"PYTHON_BOOTSTRAP": sys.executable} if override or entry == "bash" else {}
    result = subprocess.run(
        [*command, "-r", "changelog", "--help"],
        env=environment(tmp_path, **values),
        capture_output=True,
        text=True,
    )
    assert result.returncode == 1, result.stdout + result.stderr
    assert "Python 3.99 or newer" in result.stderr
    assert "PYTHON_BOOTSTRAP" in result.stderr
    assert "Traceback" not in result.stderr
    assert result.stdout == ""
    assert not (tmp_path / "cache" / "projecttools").exists()


def load_runner():
    """py-run.py als Modul, um bootstrap_python() im Prozess aufzurufen."""
    import importlib.util

    spec = importlib.util.spec_from_file_location("py_run", ROOT / "src/python/py-run.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_bootstrap_finds_newer_python_in_path(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Fehlt python{min} und ist python3 zu alt, nimmt der Runner ein neueres python3.X."""
    major, minor = MINIMUM
    folder = tmp_path / "bin"
    folder.mkdir()
    # Zu alt: besteht die Versionsprüfung nie.
    for name in ["python3", f"python{major}.{minor - 1}"]:
        (folder / name).write_text("#!/bin/sh\nexit 1\n")
        (folder / name).chmod(0o755)
    newer = folder / f"python{major}.{minor + 1}"
    newer.write_text(f'#!/bin/sh\nexec "{sys.executable}" "$@"\n')
    newer.chmod(0o755)
    runner = load_runner()
    monkeypatch.setenv("PATH", str(folder))
    monkeypatch.delenv("PYTHON_BOOTSTRAP", raising=False)
    monkeypatch.setattr(runner.sys, "executable", str(folder / "python3"))
    assert runner.bootstrap_python() == newer


@pytest.fixture
def old_python() -> str:
    """Ein echter Interpreter unter der Mindestversion, sonst übersprungen."""
    for candidate in ["/usr/bin/python3", "python3.13", "python3.12", "python3.11", "python3.9"]:
        interpreter = shutil.which(candidate)
        if not interpreter:
            continue
        version = subprocess.run(
            [interpreter, "-c", "import sys; print(*sys.version_info[:2])"],
            capture_output=True,
            text=True,
        )
        if version.returncode == 0 and tuple(map(int, version.stdout.split())) < MINIMUM:
            return interpreter
    pytest.skip(f"kein Python unter {REQUIRES} gefunden")


def test_old_interpreter_override_is_rejected(old_python: str, tmp_path: Path) -> None:
    """py-run.py und projecttools.ui.colors laden unter altem Python bis zur Meldung."""
    result = subprocess.run(
        [old_python, str(ROOT / "src/python/py-run.py"), "-r", "changelog", "--help"],
        env=environment(tmp_path, PYTHON_BOOTSTRAP=old_python),
        capture_output=True,
        text=True,
    )
    assert result.returncode == 1, result.stdout + result.stderr
    assert f"Python {MINIMUM[0]}.{MINIMUM[1]} or newer" in result.stderr
    assert "PYTHON_BOOTSTRAP" in result.stderr
    assert "Traceback" not in result.stderr


@pytest.mark.parametrize("arguments", [["--help"], ["--unknown"]])
def test_old_interpreter_switches_to_suitable_python(
    old_python: str, arguments: list[str], tmp_path: Path
) -> None:
    """Ohne Override startet der Runner sich unter einem passenden Python aus dem PATH neu."""
    calls = tmp_path / "calls"
    wrapper = tmp_path / "bin" / "python{}.{}".format(*MINIMUM)
    wrapper.parent.mkdir()
    wrapper.write_text(f'#!/bin/sh\necho "$*" >> "{calls}"\nexec "{sys.executable}" "$@"\n')
    wrapper.chmod(0o755)
    path = os.pathsep.join([str(wrapper.parent), os.environ["PATH"]])
    runner = ROOT / "src/python/py-run.py"
    result = subprocess.run(
        [old_python, str(runner), "-r", "changelog", *arguments],
        env=environment(tmp_path, PATH=path),
        capture_output=True,
        text=True,
    )
    assert f"{runner} -r changelog {' '.join(arguments)}" in calls.read_text().splitlines()
    direct = subprocess.run(
        [sys.executable, str(ROOT / "src/python/changelog.py"), *arguments],
        env=environment(tmp_path),
        capture_output=True,
        text=True,
    )
    assert result.returncode == direct.returncode == (2 if arguments == ["--unknown"] else 0)
    assert result.stdout == direct.stdout
    assert result.stderr == direct.stderr


@pytest.mark.parametrize("entry", ["python", "bash"])
@pytest.mark.parametrize("arguments", [[], ["--help"], ["--dry-run"], ["--unknown"]])
def test_changelog_runs_without_installation(
    entry: str, arguments: list[str], tmp_path: Path
) -> None:
    """Stdlib-Werkzeuge brauchen keine Paketumgebung; Ausgabe wie beim direkten Aufruf."""
    command = (
        [sys.executable, str(ROOT / "src/python/py-run.py")]
        if entry == "python"
        else [str(ROOT / "src/bash/py-run.sh")]
    )
    repository = tmp_path / "repo"
    repository.mkdir()
    if arguments == ["--dry-run"]:
        for arguments_git in [
            ["init", "-b", "master"],
            ["config", "user.name", "Test"],
            ["config", "user.email", "test@example.invalid"],
            ["config", "core.hooksPath", str(tmp_path / "no-hooks")],
            ["commit", "--allow-empty", "-m", "feat: Example"],
            ["tag", "v0.1.0"],
        ]:
            subprocess.run(["git", *arguments_git], cwd=repository, check=True, capture_output=True)
    values = environment(tmp_path, PYTHON_BOOTSTRAP=sys.executable, CLI_THEME="ocean")
    result = subprocess.run(
        [*command, "-r", "changelog", *arguments],
        env=values,
        cwd=repository,
        text=True,
        capture_output=True,
    )
    direct = subprocess.run(
        [sys.executable, str(ROOT / "src/python/changelog.py"), *arguments],
        env=values,
        cwd=repository,
        text=True,
        capture_output=True,
    )
    assert result.returncode == direct.returncode == (2 if arguments == ["--unknown"] else 0)
    assert result.stdout == direct.stdout
    assert result.stderr == direct.stderr
    assert not (tmp_path / "cache" / "projecttools").exists()


@pytest.mark.parametrize("arguments", [[], ["--help"], ["--unknown"]])
def test_named_symlink_dispatches_without_run_option(arguments: list[str], tmp_path: Path) -> None:
    """Ein relativer Link wählt das Werkzeug ohne eingebettete Argumente."""
    local_tools = tmp_path / "local tools"
    local_tools.symlink_to(ROOT, target_is_directory=True)
    alias = tmp_path / "changelog.sh"
    alias.symlink_to("local tools/src/python/py-run.py")
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin/python3").symlink_to(sys.executable)
    values = environment(tmp_path, PATH=str(tmp_path / "bin") + os.pathsep + os.environ["PATH"])
    result = subprocess.run([str(alias), *arguments], env=values, text=True, capture_output=True)
    assert result.returncode == (2 if arguments == ["--unknown"] else 0), result.stderr
    if not arguments or arguments == ["--help"]:
        assert "--generate" in result.stdout
    assert "--run" not in result.stdout
    assert not (tmp_path / "cache" / "projecttools").exists()


@pytest.mark.parametrize(
    "script, option", [("changelog", "--generate"), ("dockerhub-readme", "--preview")]
)
def test_shipped_alias_preserves_german_output(script: str, option: str, tmp_path: Path) -> None:
    """Ausgelieferte Links laden Kataloge relativ zum echten Python-Ziel."""
    alias = ROOT / "src/bash" / f"{script}.sh"
    assert alias.is_symlink()
    assert os.readlink(alias) == "../python/py-run.py"
    result = subprocess.run(
        [str(alias), "--help"],
        text=True,
        capture_output=True,
        env={**os.environ, "LANGUAGE": "de", "XDG_CACHE_HOME": str(tmp_path / "cache")},
    )
    assert result.returncode == 0, result.stderr
    assert f"{script}.sh" in result.stdout
    assert option in result.stdout and "Optionen" in result.stdout
    assert not (tmp_path / "cache" / "projecttools").exists()
