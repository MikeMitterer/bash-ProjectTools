"""Git-Zugriff für die Release-Regel von publish; Argumentlisten, keine Shell."""

from __future__ import annotations

from projecttools.git_access.changelog import GitRepository

# Release-Tags wie repo-info --release-tag und gitReleaseTag in BashLib.
RELEASE_TAG_PATTERN = "v[0-9]*"


def tag_version(tag: str) -> str:
    """Version eines Release-Tags: v0.13.0+261124.1206.7d2cf → 0.13.0."""
    return tag.removeprefix("v").split("+", 1)[0]


class ReleaseRepository(GitRepository):
    """Die Abfragen der Release-Regel; Tests verwenden echte temporäre Repositories."""

    def root(self) -> str:
        return self.run("rev-parse", "--show-toplevel")

    def changed_paths(self) -> list[str]:
        """Geänderte, gelöschte, vorgemerkte und unversionierte Dateien, ohne ignorierte;
        derselbe Umfang wie git status --porcelain, aber ohne dessen Spaltenformat."""
        unstaged = self.run("ls-files", "--modified", "--others", "--exclude-standard")
        staged = self.run("diff", "--cached", "--name-only")
        return sorted(set(unstaged.splitlines()) | set(staged.splitlines()))

    def release_tags(self, points_at: str | None = None) -> list[str]:
        """Release-Tags, auf Wunsch nur die auf einem Commit; älteste Version zuerst."""
        arguments = ["tag", "--list", RELEASE_TAG_PATTERN, "--sort=version:refname"]
        if points_at:
            arguments += ["--points-at", points_at]
        return self.run(*arguments).splitlines()

    def changelog_commit_problem(self) -> str | None:
        """Warum HEAD kein reiner Changelog-Commit direkt auf seinem Vorgänger ist;
        None, wenn er es ist (make tag-* committet CHANGELOG.md nach dem Tag)."""
        parents = self.head_parents()
        if len(parents) != 1:
            return "HEAD ist ein Merge" if parents else "HEAD hat keinen Vorgänger"
        subject = self.run("log", "-1", "--format=%s", "HEAD")
        if not subject.startswith("docs(changelog):"):
            return f"Betreff „{subject}“ ist kein docs(changelog)-Commit"
        paths = self.run("diff", "--name-only", "HEAD^", "HEAD").splitlines()
        if paths != ["CHANGELOG.md"]:
            return f"ändert {', '.join(paths) or 'nichts'} statt nur CHANGELOG.md"
        return None

    def head_parents(self) -> list[str]:
        """Vorgänger von HEAD: keiner beim ersten Commit, zwei bei einem Merge."""
        return self.run("rev-list", "--parents", "-n", "1", "HEAD").split()[1:]

    def tag_object(self, tag: str) -> str:
        """Objekt hinter refs/tags/<tag>: bei einem annotierten Tag das Tag-Objekt."""
        return self.run("rev-parse", f"refs/tags/{tag}")

    def remote_tag_object(self, tag: str) -> str | None:
        """Objekt desselben Tags in origin; None, wenn er dort fehlt.

        Fehlt origin oder ist es nicht erreichbar, reicht der Fehler an den Aufrufer."""
        listing = self.run("ls-remote", "--tags", "origin", f"refs/tags/{tag}")
        for line in listing.splitlines():
            obj, _, reference = line.partition("\t")
            if reference == f"refs/tags/{tag}":
                return obj
        return None
