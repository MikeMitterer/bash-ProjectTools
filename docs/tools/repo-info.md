# repo-info.sh — Repo-Adresse und letzter Release-Tag

[← README](../../README.md)

`repo-info.sh` gibt die https-Adresse des Remotes `origin` und den letzten
Release-Tag aus, etwa für `make hints`. Ein Makefile setzt die Werte in seine
Hinweise, ohne die Ableitung selbst zu kennen. Jede Ausgabe enthält nur
erlaubte Zeichen, auch der Ersatz, wenn ein Wert fehlt.

Voraussetzung: Git und clitheme ab 0.14.0 im `PATH`; BashLib braucht es nicht. Fehlt
clitheme, bricht es mit Exit-Code 1 ab und nennt den Installationsbefehl. Als
pipx-Paket installiert heißt der Befehl `repo-info`
(siehe [README](../../README.de.md#schnellstart)).

## Übersicht

- [Aufruf](#aufruf)
- [Was ausgegeben wird](#was-ausgegeben-wird)
- [Einbindung in ein Makefile](#einbindung-in-ein-makefile)

## Aufruf

Im Projekt-Root:

```bash
repo-info.sh --url           # https://github.com/owner/repo
repo-info.sh --release-tag   # v0.4.0+261103.1343.9d0a8
```

| Option | Bedeutung |
|---|---|
| `-u` \| `--url` | https-Adresse des Remotes `origin` |
| `-t` \| `--release-tag` | Letzter Release-Tag `v[0-9]*` |
| `-h` \| `--help` | Hilfe anzeigen; ebenso ohne Argument |

[↑ Übersicht](#übersicht)

## Was ausgegeben wird

**`--url`:** SSH-Adressen (`git@host:owner/repo`, `ssh://git@host:2222/…`)
werden zu `https://host/owner/repo`. Zugangsdaten (`user:token@`) und die
Endung `.git` entfallen. Es gelten nur http(s)-Adressen: Ohne Remote, mit
einem lokalen Pfad oder `file://`, außerhalb eines Repos oder bei Zeichen
außerhalb von `A–Z a–z 0–9 . _ : / + ~ -` steht
`kein Remote origin mit http-Adresse: git remote add origin URL` da.

**`--release-tag`:** der nächste erreichbare Tag, der mit `v` und einer Ziffer
beginnt. Andere Tags wie `deploy-2026-11` zählen nicht, auch wenn sie näher
liegen. Ohne solchen Tag oder bei Zeichen außerhalb von `A–Z a–z 0–9 . _ + -`
steht `vX.Y.Z` da.

Fehlt ein Wert, endet `repo-info.sh` mit Exit-Code 1; eine falsche Angabe mit
Exit-Code 2. Auch der Ersatz besteht nur aus Buchstaben, Ziffern, Leerzeichen
und `. _ : / + ~ -`; er steht damit auch ohne Anführungszeichen harmlos in
einem Rezept.

[↑ Übersicht](#übersicht)

## Einbindung in ein Makefile

```makefile
REPO_URL    := $(shell repo-info --url)
RELEASE_TAG := $(shell repo-info --release-tag)
```

Ohne pipx-Paket steht dort `"$(PROJECT_TOOLS)/bash/repo-info.sh"` statt
`repo-info`. Ob eine echte Adresse vorliegt, zeigt
`$(findstring ://,$(REPO_URL))`; der Ersatz enthält kein `://`. So nutzt es
auch das Makefile von ProjectTools in `make hints`.

[↑ Übersicht](#übersicht)
