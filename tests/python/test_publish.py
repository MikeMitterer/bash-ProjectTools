"""publish mit echtem git: Release-Regel, Kanäle und Übergabe an twine bzw. npm-publish.

twine ist ein Ersatz in der .venv des Test-Projekts, der seine Argumente mitschreibt;
hochgeladen wird nichts."""

from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
from pathlib import Path

import pytest

SOURCE = Path(__file__).resolve().parents[2] / "src/python"
TAG = "v0.1.0+261124.1200.abcde"
WHEEL = "dist/demo-0.1.0-py3-none-any.whl"

FAKE_TWINE = """#!/usr/bin/env bash
printf '%s\\n' "$*" >> "${TWINE_LOG}"
[[ -z "${GIT_DIR:-}${GIT_INDEX_FILE:-}" ]] || echo "git-variablen gesehen" >> "${TWINE_LOG}"
[[ "$1" != upload ]] || exit "${TWINE_EXIT:-0}"
"""


def git(repo: Path, *arguments: str) -> str:
    return subprocess.run(
        ["git", *arguments], cwd=repo, check=True, capture_output=True, text=True
    ).stdout.strip()


@pytest.fixture
def project(tmp_path: Path) -> Path:
    """Repo mit Release-Tag auf HEAD, Tag in origin, Wheel in dist/ und twine-Ersatz."""
    origin = tmp_path / "origin.git"
    repo = tmp_path / "demo"
    subprocess.run(["git", "init", "-q", "--bare", str(origin)], check=True)
    subprocess.run(["git", "init", "-q", "-b", "master", str(repo)], check=True)
    git(repo, "config", "user.name", "Test")
    git(repo, "config", "user.email", "test@example.invalid")
    git(repo, "remote", "add", "origin", str(origin))
    (repo / ".gitignore").write_text("dist/\n.venv/\n", encoding="utf-8")
    (repo / "package.json").write_text(json.dumps({"version": "0.1.0"}), encoding="utf-8")
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "chore: bump version to 0.1.0")
    git(repo, "tag", "-a", TAG, "-m", "Release")
    git(repo, "push", "-q", "origin", "master", TAG)
    (repo / "dist").mkdir()
    (repo / WHEEL).touch()
    twine = repo / ".venv/bin/twine"
    twine.parent.mkdir(parents=True)
    twine.write_text(FAKE_TWINE, encoding="utf-8")
    twine.chmod(twine.stat().st_mode | stat.S_IXUSR)
    return repo


def publish(repo: Path, *arguments: str, **env: str) -> subprocess.CompletedProcess[str]:
    """Startet publish wie der Befehl des Pakets, mit eigenem HOME ohne Zugangsdaten."""
    home = repo.parent / "home"
    home.mkdir(exist_ok=True)
    # Unlesbar: Öffnete publish die Datei selbst, bräche es mit PermissionError ab.
    pypirc = home / ".pypirc"
    pypirc.touch()
    pypirc.chmod(0)
    environment = dict(
        os.environ,
        HOME=str(home),
        NO_COLOR="1",
        PYTHONPATH=str(SOURCE),
        TWINE_LOG=str(repo.parent / "twine.log"),
        **env,
    )
    return subprocess.run(
        [
            sys.executable,
            "-c",
            "import sys; from projecttools.publish import main; sys.exit(main())",
        ]
        + list(arguments),
        cwd=repo,
        env=environment,
        capture_output=True,
        text=True,
    )


def twine_calls(repo: Path) -> list[str]:
    log = repo.parent / "twine.log"
    return log.read_text(encoding="utf-8").splitlines() if log.exists() else []


def test_release_state_passes_dry_run_without_upload(project: Path) -> None:
    result = publish(project, "pypi", "-n", WHEEL)
    assert result.returncode == 0, result.stderr
    assert f"Release-Regel erfüllt: {TAG}" in result.stdout
    assert twine_calls(project) == [f"check --strict -- {WHEEL}"]


@pytest.mark.parametrize(
    ("case", "message", "next_step"),
    [
        ("commit_after_tag", "ist kein docs(changelog)-Commit", f"git switch --detach {TAG}"),
        ("changelog_and_more", "statt nur CHANGELOG.md", f"git switch --detach {TAG}"),
        (
            "two_commits_after_tag",
            "Auf HEAD liegt kein Release-Tag v0.1.0",
            f"switch --detach {TAG}",
        ),
        ("untracked_file", "Stand nicht sauber: notiz.txt", "Committen oder entfernen"),
        ("tag_only_local", "liegt nur lokal", "git push --follow-tags"),
        ("other_version", "Auf HEAD liegt kein Release-Tag v0.2.0", "make tag-patch"),
    ],
)
def test_release_rule_stops_with_next_step(
    project: Path, case: str, message: str, next_step: str
) -> None:
    wheel = WHEEL
    if case == "commit_after_tag":
        git(project, "commit", "-q", "--allow-empty", "-m", "fix: nach dem Tag")
    elif case == "changelog_and_more":
        (project / "CHANGELOG.md").write_text("# Changelog\n", encoding="utf-8")
        (project / "notiz.txt").write_text("mitgenommen\n", encoding="utf-8")
        git(project, "add", ".")
        git(project, "commit", "-q", "-m", "docs(changelog): update release history")
    elif case == "two_commits_after_tag":
        changelog_commit(project)
        git(project, "commit", "-q", "--allow-empty", "-m", "fix: nach dem Changelog")
    elif case == "untracked_file":
        (project / "notiz.txt").write_text("offen\n", encoding="utf-8")
    elif case == "tag_only_local":
        git(project, "push", "-q", "origin", f":refs/tags/{TAG}")
    else:
        wheel = "dist/demo-0.2.0-py3-none-any.whl"
        (project / wheel).touch()
    result = publish(project, "pypi", "-n", wheel)
    assert result.returncode == 1, result.stdout + result.stderr
    assert message in result.stderr
    assert next_step in result.stderr
    assert twine_calls(project) == []


def test_sdist_alone_carries_the_version(project: Path) -> None:
    """Auch ohne Wheel: die Version kommt aus dem sdist (name-version.tar.gz)."""
    sdist = "dist/demo-0.1.0.tar.gz"
    (project / sdist).touch()
    result = publish(project, "pypi", "-n", sdist)
    assert result.returncode == 0, result.stderr
    assert twine_calls(project) == [f"check --strict -- {sdist}"]


def test_wheel_and_sdist_must_share_the_version(project: Path) -> None:
    sdist = "dist/demo-0.2.0.tar.gz"
    (project / sdist).touch()
    result = publish(project, "pypi", "-n", WHEEL, sdist)
    assert result.returncode == 1
    assert "Pakete mit verschiedenen Versionen: 0.1.0, 0.2.0" in result.stderr
    assert twine_calls(project) == []


def changelog_commit(repo: Path) -> None:
    """Zweiter Schritt von make tag-*: changelog --commit nach Bump-Commit und Tag."""
    subprocess.run(
        [sys.executable, str(SOURCE / "changelog.py"), "--commit"],
        cwd=repo,
        env=dict(os.environ, PYTHONPATH=str(SOURCE), LANGUAGE="en"),
        check=True,
        capture_output=True,
    )


def test_changelog_commit_on_release_tag_passes(project: Path) -> None:
    """Nach make tag-* liegt der Tag auf dem Bump-Commit, HEAD ist der Changelog-Commit."""
    changelog_commit(project)
    assert git(project, "log", "-1", "--format=%s") == "docs(changelog): update release history"
    assert git(project, "tag", "--points-at", "HEAD") == ""
    result = publish(project, "pypi", "-n", WHEEL)
    assert result.returncode == 0, result.stderr
    assert f"Release-Regel erfüllt: {TAG}" in result.stdout


def test_testpypi_needs_no_release_tag_and_hands_files_to_twine(project: Path) -> None:
    git(project, "commit", "-q", "--allow-empty", "-m", "feat: noch nicht getaggt")
    result = publish(project, "testpypi", WHEEL, GIT_DIR=str(project / ".git"))
    assert result.returncode == 0, result.stderr
    assert twine_calls(project) == [
        f"check --strict -- {WHEEL}",
        f"upload --non-interactive --repository testpypi -- {WHEEL}",
    ]


def test_failed_upload_names_pypirc_section(project: Path) -> None:
    """Ohne Zugangsdaten bricht twine ab (hier: Exit 1); publish fragt nicht nach."""
    failed = publish(project, "pypi", WHEEL, TWINE_EXIT="1")
    assert failed.returncode == 1, failed.stderr
    assert twine_calls(project)[-1] == f"upload --non-interactive --repository pypi -- {WHEEL}"
    assert "Abschnitt [pypi]" in failed.stderr
    assert "Traceback" not in failed.stderr


def test_unknown_channel_and_missing_twine(project: Path) -> None:
    unknown = publish(project, "docker", WHEEL)
    assert unknown.returncode == 2
    assert "pypi, testpypi, npm" in unknown.stderr
    (project / ".venv/bin/twine").unlink()
    missing = publish(project, "testpypi", WHEEL)
    assert missing.returncode == 1
    assert "make setup" in missing.stderr


def test_npm_checks_release_rule_and_passes_exit_code(
    project: Path, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """publish npm übergibt an npm-publish --publish; hier ein Ersatz mit Exit 3."""
    from projecttools import cli
    from projecttools.publish import main

    tools = tmp_path / "tools"
    (tools / "bash").mkdir(parents=True)
    script = tools / "bash/npm-publish.sh"
    log = tmp_path / "npm.log"
    script.write_text(f'#!/usr/bin/env bash\necho "$*" >> {log}\nexit 3\n', encoding="utf-8")
    script.chmod(0o755)
    monkeypatch.setattr(cli, "tool_root", lambda: tools)
    monkeypatch.chdir(project)
    assert main(["npm"]) == 3
    assert log.read_text(encoding="utf-8").splitlines() == ["--publish"]

    (project / "package.json").write_text(json.dumps({"version": "0.2.0"}), encoding="utf-8")
    git(project, "commit", "-q", "-am", "chore: bump version to 0.2.0")
    assert main(["npm"]) == 1
    assert log.read_text(encoding="utf-8").splitlines() == ["--publish"]
