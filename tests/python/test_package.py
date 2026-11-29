"""ProjectTools als pip-Paket: Befehle, Version, Paketdaten und Editable-Install.

Installiert in temporäre venvs ohne Abhängigkeiten (--no-deps); BashLib kommt
dabei aus BASH_LIBS bzw. bashlib-path der .venv, deno aus dem PATH. Nur
mmit-clitheme (Hilfe und Ausgabe von changelog) kommt mit seinen Abhängigkeiten
aus dem Paketindex bzw. pip-Cache, in der Version aus pyproject.toml. Braucht
Python 3.14 oder neuer und Zugriff auf setuptools über den Paketindex oder den pip-Cache.
"""

from __future__ import annotations

import os
import re
import shutil
import socket
import subprocess
import sys
import tomllib
import zipfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
PYPROJECT = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))
VERSION = PYPROJECT["project"]["version"]
# Befehle des Pakets: Bash-Starter aus script-files (bin/projecttools und Links darauf)
COMMANDS = [Path(path).name for path in PYPROJECT["tool"]["setuptools"]["script-files"]]
BASH_LIBS = (
    os.environ.get("BASH_LIBS")
    or subprocess.check_output([str(ROOT / ".venv/bin/bashlib-path")], text=True).strip()
)


def pip(venv: Path, *arguments: str) -> None:
    subprocess.run(
        [
            str(venv / "bin/python"),
            "-m",
            "pip",
            "install",
            "--quiet",
            "--disable-pip-version-check",
            "--no-deps",
            *arguments,
        ],
        check=True,
    )


def install(venv: Path, *arguments: str) -> None:
    """ProjectTools ohne Abhängigkeiten, dazu mmit-clitheme mit der Versionsangabe aus
    pyproject.toml samt dessen Abhängigkeiten."""
    pip(venv, *arguments)
    theme = next(d for d in PYPROJECT["project"]["dependencies"] if d.startswith("mmit-clitheme"))
    subprocess.run(
        [
            str(venv / "bin/python"),
            "-m",
            "pip",
            "install",
            "--quiet",
            "--disable-pip-version-check",
            theme,
        ],
        check=True,
    )


def make_venv(path: Path) -> Path:
    subprocess.run([sys.executable, "-m", "venv", str(path)], check=True)
    return path


def run(venv: Path, command: str, *arguments: str, cwd: Path, **env: str):
    """Befehl aus der venv, ohne PROJECT_TOOLS und ohne .libs im Arbeitsverzeichnis."""
    environment = {k: v for k, v in os.environ.items() if k not in ("PROJECT_TOOLS", "BASH_LIBS")}
    environment.update(env)
    return subprocess.run(
        [str(venv / "bin" / command), *arguments],
        cwd=cwd,
        env=environment,
        capture_output=True,
        text=True,
    )


@pytest.fixture(scope="module")
def wheel(tmp_path_factory: pytest.TempPathFactory) -> Path:
    out = tmp_path_factory.mktemp("wheel")
    builder = make_venv(out / "build-venv")
    subprocess.run(
        [
            str(builder / "bin/python"),
            "-m",
            "pip",
            "wheel",
            "--quiet",
            "--disable-pip-version-check",
            "--no-deps",
            "-w",
            str(out),
            str(ROOT),
        ],
        check=True,
    )
    return next(out.glob("*.whl"))


@pytest.fixture(scope="module")
def installed(wheel: Path, tmp_path_factory: pytest.TempPathFactory) -> Path:
    venv = make_venv(tmp_path_factory.mktemp("installed") / "venv")
    install(venv, str(wheel))
    return venv


@pytest.fixture(scope="module")
def editable(tmp_path_factory: pytest.TempPathFactory) -> Path:
    venv = make_venv(tmp_path_factory.mktemp("editable") / "venv")
    install(venv, "-e", str(ROOT))
    return venv


def test_dependencies_are_declared_in_pyproject() -> None:
    """Welche Bibliotheken mitkommen, steht nur in pyproject.toml.

    BashLib kommt von GitHub, damit sich das Paket überall installieren lässt; auf
    Mikes Rechner lenkt die rechnerlokale Zuordnung von DevTools auf das lokale Repo.
    """
    dependencies = PYPROJECT["project"]["dependencies"]
    assert any(d.startswith("deno") for d in dependencies)
    bashlib = [d for d in dependencies if d.startswith("mmit-bashlib")]
    assert bashlib and re.fullmatch(
        r"mmit-bashlib @ git\+https://github\.com/\S+\.git@v\d\S*", bashlib[0]
    ), bashlib
    assert "scripts" not in PYPROJECT["project"], "Befehle nur als Bash-Starter (script-files)"
    assert "projecttools" in COMMANDS
    for command in COMMANDS:
        assert (ROOT / "bin" / command).resolve() == ROOT / "bin/projecttools", command


def test_pinned_bashlib_tags_only_locally(tmp_path: Path) -> None:
    """Der BashLib-Pin zeigt auf einen Stand, dessen semVerBump nicht pusht (ab v0.3.0).

    Geklont über devtools exec: Mit rechnerlokaler Zuordnung kommt der Tag aus dem
    lokalen Repo, auch ungepusht, sonst von GitHub.
    """
    if shutil.which("devtools") is None:
        pytest.skip("devtools fehlt")
    pin = next(d for d in PYPROJECT["project"]["dependencies"] if d.startswith("mmit-bashlib"))
    url, tag = re.fullmatch(r"mmit-bashlib @ git\+(\S+)@(v\S+)", pin).groups()
    repo = tmp_path / "bashlib"
    clone = subprocess.run(
        ["devtools", "exec", "--", "git", "clone", "--quiet", "--depth", "1", "--branch", tag]
        + [url, str(repo)],
        capture_output=True,
        text=True,
    )
    assert clone.returncode == 0, clone.stderr
    source = subprocess.run(
        ["git", "-C", str(repo), "show", f"{tag}:src/version.lib.sh"],
        capture_output=True,
        text=True,
    )
    assert source.returncode == 0, source.stderr
    assert "_gitLocalTagHint()" in source.stdout, f"{tag} pusht beim Taggen noch"


def test_wheel_contains_tools_and_metadata(wheel: Path) -> None:
    names = set(zipfile.ZipFile(wheel).namelist())
    for path in [
        "projecttools/cli.py",
        "projecttools/tools/bash/docs-check.sh",
        "projecttools/tools/bash/repo-status.sh",
        "projecttools/tools/bash/dev-ports.sh",
        "projecttools/tools/bash/npm-publish.sh",
        "projecttools/tools/bash/pkg-link.sh",
        "projecttools/tools/bash/repo-info.sh",
        "projecttools/tools/bash/screenshots.sh",
        "projecttools/tools/bash/tag-version.sh",
        "projecttools/tools/python/py-run.py",
        "projecttools/tools/python/dockerhub-readme.py",
        "projecttools/tools/python/dockerhub-readme.requirements.txt",
        "projecttools/tools/python/locales/de/LC_MESSAGES/dockerhub_readme.mo",
        "projecttools/tools/python/locales/de/LC_MESSAGES/py_run.mo",
        "projecttools/tools/deno/docs-check.ts",
        "projecttools/tools/deno/clitheme-map.ts",
        "projecttools/tools/deno/screenshots.ts",
        "projecttools/tools/python/changelog.py",
        "projecttools/tools/python/locales/de/LC_MESSAGES/changelog.mo",
    ]:
        assert path in names, path
    assert f"-{VERSION}-" in wheel.name


def test_version(installed: Path, tmp_path: Path) -> None:
    result = run(installed, "projecttools", "--version", cwd=tmp_path)
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == VERSION


@pytest.mark.parametrize("arguments", [(), ("--help",)])
def test_overview_lists_each_command_on_one_line(
    installed: Path, arguments: tuple[str, ...], tmp_path: Path
) -> None:
    """projecttools zeigt je Befehl des Pakets eine Zeile, auch bei schmalem Terminal."""
    result = run(installed, "projecttools", *arguments, cwd=tmp_path, NO_COLOR="1", COLUMNS="60")
    assert result.returncode == 0, result.stderr
    lines = result.stdout.splitlines()
    for command in sorted(set(COMMANDS) - {"projecttools"}):
        rows = [line for line in lines if re.match(rf"\s+{re.escape(command)}\s{{2,}}\S", line)]
        assert len(rows) == 1, f"{command}:\n{result.stdout}"
    assert "Optionen" in result.stdout and "options:" not in result.stdout
    assert result.stdout.endswith("\n\n"), repr(result.stdout[-20:])
    assert "\x1b[" not in result.stdout


# Feste Woerter fuer die Wirkung, Vorgabe des tools-Skills (Format von --skill).
SKILL_EFFECTS = {"liest", "schreibt", "beendet", "git", "veröffentlicht"}


def test_skill_describes_each_command_for_agents(installed: Path, tmp_path: Path) -> None:
    """--skill: Markdown mit fester Gliederung, je Befehl eine Zeile mit Wirkung und Wann-Satz;
    schreibt nichts in das Verzeichnis."""
    result = run(installed, "projecttools", "--skill", cwd=tmp_path)
    assert result.returncode == 0, result.stderr
    output = result.stdout
    assert output.startswith("# projecttools\n\n"), output[:80]
    version = run(installed, "projecttools", "--version", cwd=tmp_path).stdout.strip()
    assert f"Version {version}" in output.split("\n## ")[0]
    headings = [line for line in output.splitlines() if line.startswith("## ")]
    assert headings[:2] == ["## Befehle", "## Beispiele"], headings
    rows = {}
    for line in output.split("## Befehle\n", 1)[1].split("\n## ", 1)[0].splitlines():
        if not line:
            continue
        match = re.fullmatch(r"- `([a-z-]+)` \(([^)]+)\): .+\. Wann: .+\.", line)
        assert match, line
        rows[match[1]] = set(match[2].split(", "))
        assert rows[match[1]] <= SKILL_EFFECTS, line
    assert sorted(rows) == sorted(set(COMMANDS) - {"projecttools"})
    assert "beendet" in rows["dev-ports"]
    docs_check = next(line for line in output.splitlines() if line.startswith("- `docs-check`"))
    assert "`--run --as README.md <entwurf>`" in docs_check, docs_check
    assert {"schreibt", "git"} <= rows["tag-version"]
    assert {"schreibt", "git"} <= rows["changelog"]
    assert "veröffentlicht" in rows["npm-publish"]
    assert "veröffentlicht" in rows["dockerhub-readme"]
    assert "schreibt" in rows["pkg-link"]
    assert rows["repo-status"] == {"liest"}
    assert list(tmp_path.iterdir()) == []


def test_skill_names_only_working_config_templates(installed: Path, tmp_path: Path) -> None:
    """--skill nennt die Vorlagen als `<befehl> --example`; jeder genannte Aufruf gibt eine
    Vorlage aus. dev-ports hat keine mehr (T-84) und steht mit seiner Porterkennung da."""
    # Die Befehle laufen im Projekt-Root, also in einem Git-Repository (tag-version prüft das).
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    skill = run(installed, "projecttools", "--skill", cwd=tmp_path).stdout
    calls = re.findall(r"`([a-z-]+) --example`", skill)
    assert calls, skill
    assert "dev-ports" not in calls
    for command in calls:
        result = run(installed, command, "--example", cwd=tmp_path)
        assert result.returncode == 0 and result.stdout.strip(), (command, result.stderr)
    assert "Procfile.dev" in skill.split("## Voraussetzungen", 1)[1]


def test_help_hints_and_skill_share_examples(installed: Path, tmp_path: Path) -> None:
    """--help endet mit „Hinweise“: je Beispiel aus --skill eine Zeile Zweck und Aufruf."""
    help_text = run(installed, "projecttools", cwd=tmp_path, NO_COLOR="1", COLUMNS="60").stdout
    skill = run(installed, "projecttools", "--skill", cwd=tmp_path).stdout
    block = skill.split("```sh\n", 1)[1].split("```", 1)[0]
    calls = [line.split("  # ", 1)[0].rstrip() for line in block.splitlines()]
    assert len(calls) >= 5, block
    heading, _, rows = help_text.rstrip("\n").rpartition("Hinweise:\n")
    assert heading, help_text
    rows = rows.splitlines()
    assert len(rows) == len(calls), rows
    for row, call in zip(rows, calls, strict=True):
        # Zweck und Aufruf in einer Zeile: kein Zweck bricht in der Bezeichnungsspalte um.
        assert re.fullmatch(rf"\s+\S.*?\S\s{{2,}}{re.escape(call)}", row), row


def color_environment(**env: str) -> dict[str, str]:
    """Umgebung wie bei run, aber ohne Farbschalter und Theme-Werte der Shell."""
    environment = {
        k: v
        for k, v in os.environ.items()
        if k not in ("PROJECT_TOOLS", "BASH_LIBS", "NO_COLOR", "FORCE_COLOR", "PYTHON_COLORS")
        and not k.startswith("THEME_")
    }
    environment.update(TERM="xterm-256color", COLUMNS="80", **env)
    return environment


def run_in_terminal(venv: Path, command: str, *arguments: str, cwd: Path) -> str:
    """Befehl in einem Pseudo-Terminal, ohne NO_COLOR; Ausgabe mit Farbcodes."""
    import pty

    environment = color_environment()
    leader, follower = pty.openpty()
    process = subprocess.Popen(
        [str(venv / "bin" / command), *arguments],
        cwd=cwd,
        env=environment,
        stdout=follower,
        stderr=follower,
    )
    os.close(follower)
    chunks = []
    while True:
        try:
            chunk = os.read(leader, 4096)
        except OSError:  # EIO, sobald der Prozess das Terminal schließt
            break
        if not chunk:
            break
        chunks.append(chunk)
    os.close(leader)
    assert process.wait() == 0
    return b"".join(chunks).decode().replace("\r\n", "\n")


def test_skill_without_colors_in_terminal(installed: Path, tmp_path: Path) -> None:
    """--skill bleibt im Terminal reines Markdown, ohne Farbcodes."""
    output = run_in_terminal(installed, "projecttools", "--skill", cwd=tmp_path)
    assert output.startswith("# projecttools\n"), repr(output[:80])
    assert "\x1b" not in output, repr(output[:200])


def test_overview_colors_only_from_theme(installed: Path, tmp_path: Path) -> None:
    """Im Terminal färbt nur das Theme: usage ohne argparse-Farbe, beide Überschriften gleich."""
    output = run_in_terminal(installed, "projecttools", cwd=tmp_path)
    usage = next(line for line in output.splitlines() if "usage:" in line)
    assert "\x1b[" not in usage, repr(usage)
    heading = {
        word: next(
            line for line in output.splitlines() if word in line and line.endswith(":")
        ).replace(word, "X")
        for word in ("Befehle", "Optionen")
    }
    assert "\x1b[" in heading["Befehle"], repr(heading)
    assert heading["Optionen"] == heading["Befehle"], repr(heading)
    forced = subprocess.run(
        [str(installed / "bin/projecttools")],
        cwd=tmp_path,
        env=color_environment(FORCE_COLOR="1"),
        capture_output=True,
        text=True,
    )
    assert "\x1b[" not in forced.stdout, repr(forced.stdout[:200])


@pytest.mark.parametrize("command", COMMANDS)
def test_commands_show_help_without_libs(installed: Path, command: str, tmp_path: Path) -> None:
    """Ohne .libs und PROJECT_TOOLS; BashLib nur über BASH_LIBS von außen."""
    result = run(installed, command, "--help", cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.strip()


def kill_interpreter(venv: Path) -> Path:
    """Wie nach einem Python-Wechsel von Homebrew: bin/python* der venv zeigen ins Leere."""
    for link in venv.glob("bin/python*"):
        link.unlink()
        link.symlink_to("/nonexistent/python3.99")
    assert not os.access(venv / "bin/python", os.X_OK)
    return venv


@pytest.fixture(scope="module")
def installed_dead(wheel: Path, tmp_path_factory: pytest.TempPathFactory) -> Path:
    venv = make_venv(tmp_path_factory.mktemp("installed-dead") / "venv")
    install(venv, str(wheel))
    return kill_interpreter(venv)


@pytest.fixture(scope="module")
def editable_dead(tmp_path_factory: pytest.TempPathFactory) -> Path:
    venv = make_venv(tmp_path_factory.mktemp("editable-dead") / "venv")
    install(venv, "-e", str(ROOT))
    return kill_interpreter(venv)


@pytest.mark.parametrize("kind", ["installed_dead", "editable_dead"])
def test_commands_survive_dead_interpreter(
    kind: str, request: pytest.FixtureRequest, tmp_path: Path
) -> None:
    """Jeder Befehl ist ein Bash-Starter und läuft weiter, wenn der Interpreter der venv
    fehlt; die Python-Werkzeuge nehmen dann python3 aus dem PATH. Editierbar kommen die
    Skripte aus src/: Die venv enthält keine Kopie davon."""
    venv = request.getfixturevalue(kind)
    for command in COMMANDS:
        assert (venv / "bin" / command).read_text().startswith("#!/usr/bin/env bash\n"), command
        result = run(venv, command, "--help", cwd=tmp_path, BASH_LIBS=BASH_LIBS)
        assert result.returncode == 0, f"{command}: {result.stdout}{result.stderr}"
        assert result.stdout.strip(), command
    version = run(venv, "projecttools", "--version", cwd=tmp_path)
    assert version.stdout.strip() == VERSION, version.stderr


def test_old_python_starters_keep_working(installed: Path, tmp_path: Path) -> None:
    """Übergang: Eine editierbare Installation von vor T-101 hat in bin/ noch die alten
    Python-Starter aus [project.scripts] (projecttools.cli:<befehl>); bis `make install`
    sie ersetzt, laufen sie weiter."""
    for command in COMMANDS:
        function = "main" if command == "projecttools" else command.replace("-", "_")
        starter = tmp_path / command
        starter.write_text(
            f"#!{installed / 'bin/python'}\n"
            "import sys\n"
            f"from projecttools.cli import {function}\n"
            f"sys.exit({function}())\n",
            encoding="utf-8",
        )
        starter.chmod(0o755)
        result = subprocess.run(
            [str(starter), "--help"],
            cwd=tmp_path,
            env={**os.environ, "BASH_LIBS": BASH_LIBS},
            capture_output=True,
            text=True,
        )
        assert result.returncode == 0, f"{command}: {result.stderr}"


@pytest.mark.parametrize("kind", ["installed", "installed_dead"])
def test_package_in_working_directory_does_not_shadow_cli(
    kind: str, request: pytest.FixtureRequest, tmp_path: Path
) -> None:
    """Ein Ordner projecttools/ im Projekt ersetzt nicht das installierte Paket: Der
    Starter lädt keinen Code aus dem aktuellen Verzeichnis, auch nicht mit python3 aus
    dem PATH."""
    (tmp_path / "projecttools").mkdir()
    (tmp_path / "projecttools/__init__.py").write_text("", encoding="utf-8")
    result = run(request.getfixturevalue(kind), "projecttools", "--version", cwd=tmp_path)
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == VERSION


def test_docs_check_runs_from_package(installed: Path, tmp_path: Path) -> None:
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    (tmp_path / "README.md").write_text("# Demo\n\nText.\n", encoding="utf-8")
    (tmp_path / ".docs-check.conf.sh").write_text('DOCS=("README.md")\n', encoding="utf-8")
    result = run(installed, "docs-check", "--run", cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "keine Probleme" in result.stdout


def test_docs_check_without_deno_fails_clearly(installed: Path, tmp_path: Path) -> None:
    """Ohne deno im PATH und ohne deno-Paket: klare Meldung, Exit-Code ungleich 0.

    Der PATH behält nur die Bash 5 des Laufs; /bin/bash von macOS zählt nicht.
    """
    (tmp_path / ".docs-check.conf.sh").write_text('DOCS=("README.md")\n', encoding="utf-8")
    bash_dir = tmp_path / "bash5"
    bash_dir.mkdir()
    bash = shutil.which("bash")
    assert bash, "Bash 5 im PATH ist Voraussetzung"
    (bash_dir / "bash").symlink_to(bash)
    result = run(
        installed,
        "docs-check",
        "--run",
        cwd=tmp_path,
        PATH=f"{bash_dir}:/usr/bin:/bin",
        BASH_LIBS=BASH_LIBS,
    )
    assert result.returncode != 0
    assert "Deno nicht gefunden" in result.stderr
    assert "pipx" in result.stderr


def test_editable_uses_working_copy(editable: Path, tmp_path: Path) -> None:
    """pipx install -e: die Skripte kommen direkt aus src/ der Arbeitskopie."""
    result = subprocess.run(
        [
            str(editable / "bin/python"),
            "-c",
            "from projecttools import cli; print(cli.tool_root())",
        ],
        capture_output=True,
        text=True,
        cwd=tmp_path,
    )
    assert result.returncode == 0, result.stderr
    assert Path(result.stdout.strip()) == ROOT / "src"
    version = run(editable, "projecttools", "--version", cwd=tmp_path)
    assert version.stdout.strip() == VERSION


def test_changelog_matches_script(installed: Path, tmp_path: Path) -> None:
    """changelog verhält sich wie changelog.py, samt ausgefilterter Scopes."""
    repo = tmp_path / "repo"
    repo.mkdir()

    def git(*arguments: str) -> None:
        subprocess.run(
            ["git", "-c", "user.name=T", "-c", "user.email=t@example.invalid", *arguments],
            cwd=repo,
            check=True,
            capture_output=True,
        )

    git("init", "-q", "-b", "master")
    for subject in ["feat(api): Erstes Feature", "chore(tickets): Board", "fix(ui): Knopf"]:
        git("commit", "-q", "--allow-empty", "-m", subject)
        if subject.startswith("feat"):
            git("tag", "-a", "v0.1.0", "-m", "Erstes Release")
    git("tag", "-a", "v0.2.0", "-m", "Zweites Release")
    script = subprocess.run(
        [sys.executable, str(ROOT / "src/python/changelog.py"), "--dry-run"],
        cwd=repo,
        capture_output=True,
        text=True,
        env={**os.environ, "PYTHONPATH": str(ROOT / "src/python")},
    )
    command = run(installed, "changelog", "--dry-run", cwd=repo)
    assert command.returncode == script.returncode == 0, command.stderr + script.stderr
    assert command.stdout == script.stdout
    assert "Knopf" in command.stdout and "Board" not in command.stdout


def script_by_path(name: str, *arguments: str, cwd: Path):
    """Skript per Pfad aus src/bash, wie StockInfo es heute über PROJECT_TOOLS aufruft."""
    environment = {k: v for k, v in os.environ.items() if k != "PROJECT_TOOLS"}
    environment["BASH_LIBS"] = BASH_LIBS
    return subprocess.run(
        [str(ROOT / "src/bash" / f"{name}.sh"), *arguments],
        cwd=cwd,
        env=environment,
        capture_output=True,
        text=True,
    )


def free_port() -> int:
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


@pytest.fixture(params=["installed", "editable"])
def package(request: pytest.FixtureRequest) -> Path:
    """Beide Installationsarten: vom Wheel (wie vom Tag) und pipx install -e."""
    return request.getfixturevalue(request.param)


def pkg_link_config(project: Path) -> None:
    """Ein Paket mit lokalem Repo; node_modules wie nach npm install."""
    (project / "node_modules").mkdir()
    (project / "local-repo").mkdir()
    (project / ".pkg-link.conf.sh").write_text(
        f'PACKAGE_ROOT="."\nPACKAGES=("@demo/ui={project / "local-repo"}")\n', encoding="utf-8"
    )


@pytest.mark.parametrize(
    ("command", "arguments"),
    [
        ("dev-ports", ("--kill",)),
        ("dev-ports", ("--help",)),
        ("dockerhub-readme", ("--help",)),
        ("npm-publish", ("--help",)),
        ("pkg-link", ("--help",)),
        ("pkg-link", ("--status",)),
        ("repo-info", ("--help",)),
        ("tag-version", ("--help",)),
    ],
)
def test_command_matches_script(
    package: Path, command: str, arguments: tuple[str, ...], tmp_path: Path
) -> None:
    """Gleiche Ausgabe und gleicher Exit-Code wie per Pfad; der Name ist der des Aufrufs."""
    (tmp_path / ".dev-ports.conf.sh").write_text(f"PORTS=({free_port()})\n", encoding="utf-8")
    pkg_link_config(tmp_path)
    script = script_by_path(command, *arguments, cwd=tmp_path)
    result = run(package, command, *arguments, cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode == script.returncode == 0, result.stdout + result.stderr
    assert result.stdout.strip()
    assert result.stdout == script.stdout.replace(f"{command}.sh", command)
    assert result.stderr == script.stderr.replace(f"{command}.sh", command)


@pytest.mark.parametrize(
    ("command", "arguments", "hint"),
    [
        # dev-ports braucht keine Config: Der Tipp nennt das Procfile (T-77).
        ("dev-ports", "--kill", "Procfile.dev"),
        ("pkg-link", "--status", "pkg-link --example"),
    ],
)
def test_hint_without_config_names_the_command(
    package: Path, command: str, arguments: str, hint: str, tmp_path: Path
) -> None:
    """Der Tipp nennt den nächsten Schritt mit dem Befehl, den man aufrufen kann,
    nicht das Skript mit .sh."""
    result = run(package, command, arguments, cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode != 0
    assert hint in result.stderr
    assert f"{command}.sh" not in result.stdout + result.stderr


@pytest.mark.parametrize(
    "command",
    ["dev-ports", "dockerhub-readme", "npm-publish", "pkg-link", "repo-info", "tag-version"],
)
def test_unknown_option_fails(package: Path, command: str, tmp_path: Path) -> None:
    script = script_by_path(command, "--no-such-option", cwd=tmp_path)
    result = run(package, command, "--no-such-option", cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode != 0, result.stdout + result.stderr
    assert result.returncode == script.returncode


def test_tag_version_from_package(package: Path, tmp_path: Path) -> None:
    """tag-version hebt und taggt ohne Changelog; --fast-forward spult develop vor."""
    project = tmp_path / "project"
    for arguments in [
        ["init", "-q", "-b", "master", str(project)],
        ["-C", str(project), "config", "user.name", "Test"],
        ["-C", str(project), "config", "user.email", "test@example.invalid"],
        ["-C", str(project), "config", "core.hooksPath", str(tmp_path / "no-hooks")],
    ]:
        subprocess.run(["git", *arguments], check=True)
    (project / "pyproject.toml").write_text(
        '[project]\nname = "demo"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    for arguments in [
        ["add", "pyproject.toml"],
        ["commit", "-q", "-m", "feat: Erste Funktion"],
        ["branch", "develop"],
    ]:
        subprocess.run(["git", "-C", str(project), *arguments], check=True)
    result = run(package, "tag-version", "patch", cwd=project, BASH_LIBS=BASH_LIBS, NO_COLOR="1")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "tag-version.sh" not in result.stdout + result.stderr
    assert not (project / "CHANGELOG.md").exists()
    log = subprocess.run(
        ["git", "-C", str(project), "log", "--format=%s", "-1"], capture_output=True, text=True
    ).stdout.splitlines()
    assert log[0].startswith("chore: bump version to 0.1.1"), log
    result = run(
        package, "tag-version", "--fast-forward", cwd=project, BASH_LIBS=BASH_LIBS, NO_COLOR="1"
    )
    assert result.returncode == 0, result.stdout + result.stderr
    develop = subprocess.run(
        ["git", "-C", str(project), "rev-parse", "develop", "master"],
        capture_output=True,
        text=True,
    ).stdout.split()
    assert develop[0] == develop[1]


@pytest.mark.parametrize("option", ["--url", "--release-tag"])
def test_repo_info_matches_script(package: Path, option: str, tmp_path: Path) -> None:
    """repo-info gibt als Befehl dieselben Werte aus wie per Pfad."""
    for arguments in [
        ["init", "-q", "-b", "master", str(tmp_path)],
        ["-C", str(tmp_path), "config", "user.name", "Test"],
        ["-C", str(tmp_path), "config", "user.email", "test@example.invalid"],
        ["-C", str(tmp_path), "commit", "-q", "--allow-empty", "-m", "chore: Start"],
        ["-C", str(tmp_path), "tag", "v1.2.3"],
        ["-C", str(tmp_path), "tag", "deploy-2026-11"],
        ["-C", str(tmp_path), "remote", "add", "origin", "git@github.com:owner/repo.git"],
    ]:
        subprocess.run(["git", *arguments], check=True)
    script = script_by_path("repo-info", option, cwd=tmp_path)
    result = run(package, "repo-info", option, cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode == script.returncode == 0, result.stdout + result.stderr
    expected = {"--url": "https://github.com/owner/repo\n", "--release-tag": "v1.2.3\n"}
    assert result.stdout == script.stdout == expected[option]


def own_config(command: str, project: Path) -> tuple[str, ...]:
    """Eigene Config des Skripts im Projektordner; gibt die Argumente für einen Lauf zurück."""
    subprocess.run(["git", "init", "-q", str(project)], check=True)
    if command == "dev-ports":
        (project / ".dev-ports.conf.sh").write_text(f"PORTS=({free_port()})\n", encoding="utf-8")
        return ("--kill",)
    if command == "docs-check":
        (project / "README.md").write_text("# Demo\n\nText.\n", encoding="utf-8")
        (project / ".docs-check.conf.sh").write_text('DOCS=("README.md")\n', encoding="utf-8")
        return ("--run",)
    if command == "pkg-link":
        pkg_link_config(project)
        return ("--status",)
    (project / ".repo-status.conf.sh").write_text('REPOS=(".:Demo")\n', encoding="utf-8")
    return ("--show",)


@pytest.mark.parametrize("command", ["dev-ports", "docs-check", "repo-status", "pkg-link"])
def test_appname_does_not_choose_config(command: str, tmp_path: Path) -> None:
    """PROJECTTOOLS_APPNAME ändert nur den Namen in Hilfe und Tipps, nie die Config-Datei."""
    arguments = own_config(command, tmp_path)
    plain = script_by_path(command, *arguments, cwd=tmp_path)
    assert plain.returncode == 0, plain.stdout + plain.stderr
    foreign = subprocess.run(
        [str(ROOT / "src/bash" / f"{command}.sh"), *arguments],
        cwd=tmp_path,
        env={**os.environ, "BASH_LIBS": BASH_LIBS, "PROJECTTOOLS_APPNAME": "fremd"},
        capture_output=True,
        text=True,
    )
    assert foreign.returncode == plain.returncode, foreign.stdout + foreign.stderr
    assert ".fremd.conf" not in foreign.stdout + foreign.stderr


@pytest.mark.parametrize("command", ["dev-ports", "docs-check", "repo-status", "pkg-link"])
def test_command_reads_same_config_as_script(package: Path, command: str, tmp_path: Path) -> None:
    """Als pipx-Befehl liest jedes Skript dieselbe Config wie per Pfad."""
    arguments = own_config(command, tmp_path)
    script = script_by_path(command, *arguments, cwd=tmp_path)
    result = run(package, command, *arguments, cwd=tmp_path, BASH_LIBS=BASH_LIBS)
    assert result.returncode == script.returncode == 0, result.stdout + result.stderr


def test_dependencies_resolve_for_minimum_python(tmp_path: Path) -> None:
    """Jede Abhängigkeit vom Paketindex gibt es für die kleinste unterstützte Python-Version."""
    minimum = PYPROJECT["project"]["requires-python"].removeprefix(">=")
    from_index = [d for d in PYPROJECT["project"]["dependencies"] if " @ " not in d]
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "pip",
            "install",
            "--dry-run",
            "--quiet",
            "--disable-pip-version-check",
            "--ignore-installed",
            "--only-binary=:all:",
            "--python-version",
            minimum,
            "--target",
            str(tmp_path / "target"),
            *from_index,
        ],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, result.stderr
