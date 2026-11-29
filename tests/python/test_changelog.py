"""Prüft den Generator mit echten, voneinander isolierten Git-Repositories."""

import os
import pty
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parents[2] / "src/python/changelog.py"
BIN = Path(__file__).resolve().parents[2] / "bin"


class ChangelogTests(unittest.TestCase):
    """Prüft Release-Zuordnung, Filter und den öffentlichen Einstieg."""

    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="changelog test ")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.env = dict(
            os.environ,
            XDG_CACHE_HOME=str(self.root / "cache"),
            LANGUAGE="en",
        )
        self.git("init", "-b", "master")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")

    def git(self, *args: str) -> str:
        return subprocess.check_output(
            ["git", *args], cwd=self.repo, text=True, stderr=subprocess.PIPE
        ).strip()

    def commit(self, message: str) -> None:
        self.git("commit", "--allow-empty", "-m", message)

    def run_tool(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(TOOL), *args],
            cwd=self.repo,
            env=self.env,
            text=True,
            capture_output=True,
        )

    def test_help_examples_run_as_shown(self) -> None:
        """Die Beispiele der Hilfe von bin/changelog laufen so, wie sie dastehen."""
        self.commit("feat: Initial")
        self.git("tag", "v0.1.0")
        values = dict(self.env, NO_COLOR="1", PATH=f"{BIN}{os.pathsep}{self.env['PATH']}")
        shown = subprocess.run(
            [str(BIN / "changelog"), "--help"],
            cwd=self.repo,
            env=values,
            text=True,
            capture_output=True,
        ).stdout
        examples = [
            line.strip() for line in shown.splitlines() if line.strip().startswith("changelog ")
        ]
        self.assertEqual(examples, ["changelog --dry-run", "changelog --generate"], shown)
        for example in examples:
            result = subprocess.run(
                ["bash", "-c", example], cwd=self.repo, env=values, text=True, capture_output=True
            )
            self.assertEqual(result.returncode, 0, f"{example}: {result.stderr}")

    def test_releases_filter_merged_commits_and_messages(self) -> None:
        self.commit("feat(ui): First feature")
        self.git("tag", "-a", "v0.1.0+first", "-m", "First release")
        self.git("checkout", "-b", "feature")
        self.commit("fix(api): Merged fix")
        self.git("checkout", "master")
        self.git("merge", "--no-ff", "feature", "-m", "Merge feature")
        self.commit("docs(tickets): Internal review")
        (self.repo / "_tickets").mkdir()
        (self.repo / "_tickets/T-99.md").write_text("internal")
        self.git("add", "_tickets/T-99.md")
        self.git("commit", "-m", "docs(T-99): Hidden review")
        self.commit("chore: bump version to 0.2.0")
        self.git("tag", "-a", "v0.2.0+second", "-m", "Second release")
        self.commit("feat(ui): Not released")
        result = self.run_tool("--generate")
        self.assertEqual(result.returncode, 0, result.stderr)
        content = (self.repo / "CHANGELOG.md").read_text()
        self.assertIn("Second release", content)
        self.assertIn("Merged fix", content)
        self.assertEqual(content.count("First feature"), 1)
        self.assertNotIn("Internal review", content)
        self.assertNotIn("Hidden review", content)
        self.assertNotIn("bump version", content)
        self.assertNotIn("Not released", content)
        self.assertLess(content.index("v0.2.0"), content.index("v0.1.0"))
        self.assertEqual(self.run_tool("-g").returncode, 0)
        self.assertEqual(content, (self.repo / "CHANGELOG.md").read_text())

    def test_sections_keep_fixed_order(self) -> None:
        """Abschnitte stehen in fester Reihenfolge, nicht in der der Commits."""
        for message in [
            "docs: Doku ergänzt",
            "refactor: Umbau",
            "perf: Schneller",
            "fix: Fehler behoben",
            "feat: Neue Funktion",
            "build!: Python 3.14 verlangt",
        ]:
            self.commit(message)
        self.git("tag", "v0.1.0")
        result = self.run_tool("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        headings = [line for line in result.stdout.splitlines() if line.startswith("### ")]
        self.assertEqual(
            headings,
            [
                "### Breaking changes",
                "### Features",
                "### Fixes",
                "### Performance",
                "### Other changes",
                "### Documentation",
            ],
        )

    def test_changelog_scope_hides_only_own_maintenance(self) -> None:
        self.commit("feat(changelog): Commit without push")
        self.commit("fix(changelog): Keep merged fixes")
        self.commit("perf(changelog): Faster rendering")
        self.commit("docs(changelog): update release history")
        # docs(changelog) entfällt immer, auch wenn er andere Dateien ändert.
        (self.repo / "docs").mkdir()
        (self.repo / "docs/tool.md").write_text("# Tool\n")
        self.git("add", "docs/tool.md")
        self.git("commit", "-m", "docs(changelog): Document options")
        self.git("tag", "v0.1.0")
        result = self.run_tool("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("- Commit without push", result.stdout.split("### Features")[1])
        self.assertIn("- Keep merged fixes", result.stdout.split("### Fixes")[1])
        self.assertIn("- Faster rendering", result.stdout.split("### Performance")[1])
        self.assertNotIn("update release history", result.stdout)
        self.assertNotIn("Document options", result.stdout)

    def test_lightweight_tag_breaking_change_and_preview(self) -> None:
        self.commit("chore(api)!: Remove obsolete endpoint\n\nBREAKING CHANGE: Use /v2.")
        self.git("tag", "v1.0.0")
        result = self.run_tool("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Breaking changes", result.stdout)
        self.assertIn("Remove obsolete endpoint", result.stdout)
        self.assertFalse((self.repo / "CHANGELOG.md").exists())

    def test_help_and_bad_input_do_not_create_environment(self) -> None:
        for args in [(), ("-h",), ("--help",)]:
            result = self.run_tool(*args)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("--generate", result.stdout)
            self.assertIn("Examples:", result.stdout)
        result = self.run_tool("--generate", "--output", "missing/CHANGELOG.md")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "cache" / "projecttools").exists())

    def test_no_tags_fails_without_writing(self) -> None:
        self.commit("feat: Initial")
        self.assertNotEqual(self.run_tool("-g").returncode, 0)
        self.assertFalse((self.repo / "CHANGELOG.md").exists())

    def remote_refs(self, remote: Path) -> str:
        return subprocess.check_output(
            ["git", "--git-dir", str(remote), "for-each-ref", "--format=%(refname) %(objectname)"],
            text=True,
        )

    def test_commit_only_changelog_and_never_push(self) -> None:
        remote = self.root / "remote.git"
        subprocess.run(["git", "init", "--bare", str(remote)], check=True, capture_output=True)
        self.git("remote", "add", "origin", str(remote))
        self.git("config", "push.followTags", "true")
        self.commit("feat: Initial")
        self.git("push", "-u", "origin", "master")
        self.git("tag", "-a", "v0.1.0", "-m", "Initial release")
        before = self.remote_refs(remote)
        result = self.run_tool("--commit")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.git("diff-tree", "--no-commit-id", "--name-only", "-r", "HEAD"),
            "CHANGELOG.md",
        )
        self.assertEqual(before, self.remote_refs(remote))
        head = self.git("rev-parse", "HEAD")
        self.assertEqual(self.run_tool("--commit").returncode, 0)
        self.assertEqual(head, self.git("rev-parse", "HEAD"))
        (self.repo / "CHANGELOG.md").write_text("previous generated content")
        self.assertEqual(self.run_tool("--commit").returncode, 0)
        self.assertEqual(head, self.git("rev-parse", "HEAD"))
        # --publish bleibt als alter Name für --commit und pusht ebenfalls nicht.
        self.commit("feat: Another feature")
        self.git("tag", "v0.2.0")
        self.assertEqual(self.run_tool("--publish").returncode, 0)
        self.assertNotEqual(head, self.git("rev-parse", "HEAD"))
        self.assertEqual(before, self.remote_refs(remote))
        (self.repo / "foreign.txt").write_text("preserve")
        self.git("add", "foreign.txt")
        self.assertNotEqual(self.run_tool("--commit").returncode, 0)
        self.assertEqual(self.git("diff", "--cached", "--name-only"), "foreign.txt")

    def test_commit_without_upstream(self) -> None:
        self.commit("feat: Initial")
        self.git("tag", "v0.1.0")
        result = self.run_tool("--commit")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.git("diff-tree", "--no-commit-id", "--name-only", "-r", "HEAD"),
            "CHANGELOG.md",
        )

    def test_unreachable_and_side_branch_tags_are_ignored(self) -> None:
        self.commit("feat: Main feature")
        self.git("tag", "v0.1.0")
        self.git("checkout", "-b", "other")
        self.commit("feat: Not merged")
        self.git("tag", "v9.0.0")
        self.git("checkout", "master")
        result = self.run_tool("-n")
        self.assertNotIn("v9.0.0", result.stdout)
        self.assertNotIn("Not merged", result.stdout)
        self.git("merge", "--no-ff", "other", "-m", "Merge other")
        self.git("tag", "v0.2.0")
        result = self.run_tool("-n")
        self.assertNotIn("v9.0.0", result.stdout)
        self.assertEqual(result.stdout.count("Not merged"), 1)

    def test_german_catalog_and_output_symlink(self) -> None:
        self.env["LANGUAGE"] = "de"
        self.assertIn("Schreibt den Changelog", self.run_tool("-h").stdout)
        self.commit("feat: Initial")
        self.git("tag", "v0.1.0")
        outside = self.root / "keep.md"
        outside.write_text("preserve")
        (self.repo / "CHANGELOG.md").symlink_to(outside)
        self.assertNotEqual(self.run_tool("-g").returncode, 0)
        self.assertEqual(outside.read_text(), "preserve")

    def test_direct_start_leaves_environments_untouched(self) -> None:
        self.commit("feat: Initial")
        self.git("tag", "v0.1.0")
        project_venv = self.repo / ".venv"
        project_venv.mkdir()
        marker = project_venv / "keep"
        marker.write_text("unchanged")
        self.assertEqual(self.run_tool("-g").returncode, 0)
        self.assertEqual(self.run_tool("-g").returncode, 0)
        self.assertFalse((self.root / "cache" / "projecttools").exists())
        self.assertEqual(marker.read_text(), "unchanged")

    def terminal(self, *args: str) -> tuple[int, str]:
        """Prüft die echte Ausgabe am Pseudoterminal statt nur Farbkonstanten."""
        master, slave = pty.openpty()
        process = subprocess.Popen(
            [sys.executable, str(TOOL), *args],
            cwd=self.repo,
            env=self.env,
            stdout=slave,
            stderr=slave,
        )
        os.close(slave)
        chunks = []
        try:
            while True:
                try:
                    chunk = os.read(master, 4096)
                except OSError:
                    break
                if not chunk:
                    break
                chunks.append(chunk)
        finally:
            os.close(master)
        return process.wait(), b"".join(chunks).decode()

    def test_terminal_colors_and_no_color(self) -> None:
        self.env["TERM"] = "xterm-256color"
        self.env.pop("NO_COLOR", None)
        self.commit("feat: Initial")
        self.git("tag", "v0.1.0")
        status, help_output = self.terminal("-h")
        self.assertEqual(status, 0, help_output)
        # Farben aus dem Theme von clitheme (cli_theme): am Terminal stehen Optionen,
        # Beispiele, ✓ und ✗ in einer Farbe; welche, legt das Theme fest.
        colored = r"\x1b\[[0-9;]*m"
        self.assertRegex(help_output, colored + r"-g \| --generate")
        self.assertRegex(help_output, colored + r"-o \| --output")
        self.assertRegex(help_output, colored + r"changelog\.py --dry-run")
        status, output = self.terminal("-g")
        self.assertEqual(status, 0, output)
        self.assertRegex(output, colored + "✓")
        status, output = self.terminal("--unknown")
        self.assertEqual(status, 2)
        self.assertRegex(output, colored + "✗")
        self.assertNotIn("Traceback", output)
        self.env["NO_COLOR"] = "1"
        self.assertNotIn("\x1b[", self.terminal("-g")[1])
        self.assertNotIn("\x1b[", self.terminal("--unknown")[1])
        self.assertNotIn("\x1b[", self.run_tool("-g").stdout)

    def test_native_help_columns_and_no_side_effects(self) -> None:
        self.env["NO_COLOR"] = "1"
        output = self.run_tool("-h").stdout
        lines = [line for line in output.splitlines() if " | --" in line]
        self.assertEqual(len(lines), 5)
        self.assertEqual({line.index("|") for line in lines}, {10})
        self.assertEqual({line.index("--") for line in lines}, {12})
        self.assertIn("-o | --output OUTPUT", output)
        descriptions = [
            "Write the changelog",
            "Print a preview",
            "Write and commit",
            "Output file",
            "Show this help",
        ]
        self.assertEqual(
            {lines[index].index(description) for index, description in enumerate(descriptions)},
            {30},
        )
        self.assertRegex(lines[3], r"OUTPUT {3,}Output file")
        self.assertIn("changelog.py --dry-run", output)
        self.assertNotIn("python3", output)
        self.assertNotIn("--publish", output)
        self.assertNotRegex(output, re.compile(r"\x1b\["))
        self.assertFalse((self.root / "cache" / "projecttools").exists())
