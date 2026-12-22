"""Eine .env lesen und einzelne Werte ersetzen, ohne den Rest der Datei zu verändern.

Gelesen wird Byte für Byte (Zeilenenden wie CRLF bleiben). Ein Wert in Anführungszeichen
darf über mehrere Zeilen gehen; seine Folgezeilen sind Teil des Werts, keine Zuweisungen,
und ein solcher Wert wird nie ersetzt. Endet die Datei in einem offenen Anführungszeichen,
ist ihr Aufbau nicht eindeutig, und sie wird nicht geschrieben. Meldungen nennen nie eine
Zeile oder einen Wert: Die Datei kann Zugangsdaten enthalten.
"""

from __future__ import annotations

import os
import re
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

# Variablenname; andere Zeilen werden übersprungen, ohne sie zu nennen.
NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


class EnvFileError(Exception):
    """Datei nicht lesbar oder nicht schreibbar; die Meldung nennt nur Pfad und Grund."""


@dataclass
class Entry:
    """Eine Zuweisung: Name, Wert und die Lage des Werts in seiner Zeile.

    editable ist falsch für Werte über mehrere Zeilen; start und end gelten dann nicht."""

    name: str
    value: str
    line: int
    start: int
    end: int
    editable: bool = True


@dataclass
class EnvFile:
    path: Path
    lines: list[str] = field(default_factory=list)
    entries: list[Entry] = field(default_factory=list)
    # Ein Anführungszeichen ohne Ende: Aufbau nicht eindeutig, die Datei wird nicht geschrieben.
    ambiguous: bool = False

    def values(self) -> dict[str, str]:
        return {entry.name: entry.value for entry in self.entries}


def _body(line: str) -> str:
    return line.removesuffix("\n").removesuffix("\r")


def _closing(text: str, start: int, quote: str) -> int:
    """Index des schließenden Anführungszeichens ab start, -1 ohne; in "…" zählt \\" nicht."""
    index = start
    while index < len(text):
        char = text[index]
        if quote == '"' and char == "\\":
            index += 2
            continue
        if char == quote:
            return index
        index += 1
    return -1


def _assignment(body: str) -> tuple[str, int] | None:
    """NAME und Beginn des Werts in der Zeile, mit optionalem export; sonst None."""
    stripped = body.lstrip()
    offset = len(body) - len(stripped)
    if not stripped or stripped.startswith("#"):
        return None
    if stripped.startswith("export "):
        rest = stripped[len("export ") :].lstrip()
        offset += len(stripped) - len(rest)
        stripped = rest
    name, equals, raw = stripped.partition("=")
    if not equals or not NAME.fullmatch(name.strip()):
        return None
    start = offset + len(name) + 1
    return name.strip(), start + len(raw) - len(raw.lstrip())


def read_env(path: Path) -> EnvFile | None:
    """Liest die Datei; None, wenn sie fehlt."""
    if not path.is_file():
        return None
    try:
        text = path.read_bytes().decode("utf-8")
    except (OSError, UnicodeError) as error:
        raise EnvFileError(f"{path} nicht lesbar ({type(error).__name__})") from None
    env = EnvFile(path, [line for line in re.split(r"(?<=\n)", text) if line])
    number = 0
    while number < len(env.lines):
        body = _body(env.lines[number])
        found = _assignment(body)
        if not found:
            number += 1
            continue
        name, start = found
        quote = body[start : start + 1]
        if quote not in ("'", '"'):
            value = body[start:]
            comment = re.search(r"\s#", value)
            value = (value[: comment.start()] if comment else value).rstrip()
            env.entries.append(Entry(name, value, number, start, start + len(value)))
            number += 1
            continue
        close = _closing(body, start + 1, quote)
        if close >= 0:
            env.entries.append(Entry(name, body[start + 1 : close], number, start + 1, close))
            number += 1
            continue
        # Wert über mehrere Zeilen: Folgezeilen bis zum schließenden Anführungszeichen.
        parts = [body[start + 1 :]]
        first = number
        number += 1
        while number < len(env.lines):
            body = _body(env.lines[number])
            close = _closing(body, 0, quote)
            if close >= 0:
                parts.append(body[:close])
                break
            parts.append(body)
            number += 1
        else:
            env.ambiguous = True
            return env
        env.entries.append(Entry(name, "\n".join(parts), first, 0, 0, editable=False))
        number += 1
    return env


def write_env(env: EnvFile, changes: dict[int, str]) -> None:
    """Ersetzt in den Zeilen aus changes nur den Wert; Rest, Zeilenenden und Rechte bleiben.

    Geschrieben wird in eine neue Datei im selben Ordner, dann umbenannt. Einen Link ändert
    es nicht, sonst landete der Inhalt in einer fremden Datei."""
    if env.path.is_symlink():
        raise EnvFileError(f"{env.path} ist ein Link, nicht geändert")
    if env.ambiguous:
        raise EnvFileError(f"{env.path}: Anführungszeichen ohne Ende, nicht geändert")
    lines = list(env.lines)
    for entry in env.entries:
        if entry.line in changes and entry.editable:
            line = lines[entry.line]
            lines[entry.line] = line[: entry.start] + changes[entry.line] + line[entry.end :]
    try:
        mode = env.path.stat().st_mode & 0o7777
        handle, temporary = tempfile.mkstemp(prefix=env.path.name + ".", dir=env.path.parent)
    except OSError as error:
        raise EnvFileError(f"{env.path} nicht schreibbar ({type(error).__name__})") from None
    try:
        os.fchmod(handle, mode)
        with os.fdopen(handle, "wb") as stream:
            stream.write("".join(lines).encode("utf-8"))
        os.replace(temporary, env.path)
    except OSError as error:
        Path(temporary).unlink(missing_ok=True)
        raise EnvFileError(f"{env.path} nicht schreibbar ({type(error).__name__})") from None
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise
