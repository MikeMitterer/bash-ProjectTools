<div align="center">

# ProjectTools

**Shared development scripts for projects in the DevBash ecosystem**

[Tools](#tools) · [Quick start](#quick-start) · [Configuration](#configuration) · [Development](docs/development.md)

English · [Deutsch](README.de.md)

</div>

ProjectTools collects scripts that several projects need in the same way:
repository status, documentation checks, freeing the ports of the dev stack,
switching and publishing npm packages, changelog and Docker Hub description.

Projects install ProjectTools with pipx as a versioned package; the
[tools](#tools) are then commands on the PATH. Calling the scripts directly
from a working copy via `PROJECT_TOOLS` remains possible.

| Repo | Purpose | Consumption |
|---|---|---|
| BashLib | Reusable Bash functions | `source` via `BASH_LIBS` |
| BashTools | Tools independent of projects | Deploy to `/usr/local/bin` |
| **ProjectTools** | Project-related development scripts | `pipx install` with a version; otherwise directly via `PROJECT_TOOLS` |

## Contents

- [Tools](#tools)
- [Quick start](#quick-start)
- [Configuration](#configuration)
- [Development](#development)
- [Further documentation](#further-documentation)
- [License](#license)

## Tools

A project composes its Make target `status` and its other targets from these
scripts.

| Script | Command | Purpose | Config |
|---|---|---|---|
| [`repo-status.sh`](docs/tools/repo-status.md) | `repo-status` | Git status of all workspace repos as a table, plus open blocker issues | `.repo-status.conf.sh` |
| [`docs-check.sh`](docs/tools/docs-check.md) | `docs-check` | Check user documentation against the project: links, anchors, commands, variables, forbidden terms, screenshots, dependent files | `.docs-check.conf.sh` |
| [`repo-info.sh`](docs/tools/repo-info.md) | `repo-info` | Print the https address of origin and the latest release tag, for `make hints` | Options |
| [`dev-ports.sh`](docs/tools/dev-ports.md) | `dev-ports` | Show the ports of the dev stack or all open ports with their application, print them by name for Makefiles and free them together with their processes | `Procfile.dev`, Vite config |
| [`pkg-link.sh`](docs/tools/pkg-link.md) | `pkg-link` | Switch an npm package between the local repo and the registry | `.pkg-link.conf.sh` |
| [`npm-publish.sh`](docs/tools/npm-publish.md) | `npm-publish` | Publish an npm package: log in, check, upload, verify | — |
| [`ai_models.py`](docs/tools/ai-models.md) | `ai-models` | Show the AI models Anthropic, OpenAI and OpenRouter currently offer and check the model settings in a project's `.env` against them; prints only variable names and model IDs | Options |
| [`publish.py`](docs/tools/publish.md) | `publish` | Upload a built package to PyPI, TestPyPI or npm, to PyPI and npm only from the release tag | Options |
| [`screenshots.sh`](docs/tools/screenshots.md) | `screenshots` | Take documentation screenshots of a running app as the project config describes, in a visible Chrome; the target folder changes only when every image succeeds | `.screenshots.conf.json` |
| [`tag-version.sh`](docs/tools/tag-version.md) | `tag-version` | Raise the version on the release branch (main or master) and tag it; `--fast-forward` then fast-forwards the stage (develop); nothing is pushed | `.tag-version.conf.sh` (optional) |
| [`dockerhub-readme.sh`](docs/tools/dockerhub-readme.md) | `dockerhub-readme` | Transfer the container README with absolute GitHub links to Docker Hub | Options |
| [`changelog.py`](docs/tools/changelog.md) | `changelog` | `CHANGELOG.md` from release tags and Conventional Commits | Options |
| [`py-run.sh`](docs/tools/py-run.md) | — (only via `PROJECT_TOOLS`) | Start Python tools, with their own venv if needed | — |

The Bash scripts live in `src/bash/`, the Python tools in `src/python/`.
`repo-status`, `tag-version` and `pkg-link` need BashLib; `docs-check`, `dev-ports`,
`npm-publish`, `repo-info` and `screenshots` only need clitheme for their output, and
`py-run.sh`, which starts Python, needs neither.

[↑ Contents](#contents)

## Quick start

Requirements: Bash 5 (on macOS from Homebrew), Git, Python 3.14 or later,
[pipx](https://pipx.pypa.io/) and clitheme 0.14.0 or later on the `PATH` (themed
output, `pipx install git+https://github.com/MikeMitterer/python-clitheme.git`);
plus whatever each tool's document lists.

**Install** with a fixed release tag. Tags follow the scheme
`vX.Y.Z+YYMMDD.HHMM.hash` (build date and time), and pipx needs the full tag.
In a working copy `make hints` shows the latest one; without a working copy,
this command does:

```bash
git ls-remote --tags --refs --sort=-v:refname https://github.com/MikeMitterer/bash-ProjectTools.git | head -1
```

Install with it, replacing `<release-tag>` with the tag:

```bash
pipx install 'git+https://github.com/MikeMitterer/bash-ProjectTools.git@<release-tag>'
projecttools --version
```

Afterwards the commands from the [tool table](#tools) are on the PATH, plus
`projecttools`, which without arguments lists all commands, one line each,
and ends with typical calls under "Hinweise".
The package brings BashLib, Deno and the Python library of clitheme
(`mmit-clitheme`, for `changelog`) as dependencies; it does not need
`PROJECT_TOOLS`. A `BASH_LIBS` that is already set takes
precedence over the bundled BashLib.

**For AI agents:** `projecttools --skill` describes all commands as Markdown,
each with its purpose, effect (reads, writes, terminates, git, publishes) and
when to use it, plus typical calls. The `tools` skill points agents in other
projects to it; the output always matches the installed version. The text is
German, like the help of the commands.

**Update:** run `pipx install --force` with the new full tag. `pipx upgrade`
stays on the installed tag and brings no new version. If you work on
ProjectTools itself, install the working copy with `make install` in the
checkout (`pipx install -e`); changes to the scripts then take effect without
reinstalling.

**Without installation**, `PROJECT_TOOLS` from the environment points to
`src/` of a working copy of this repo:

```bash
export PROJECT_TOOLS=/path/to/ProjectTools/src
```

A script needs its config in the project root once and then runs directly.
Using the repo status as an example:

```bash
"$PROJECT_TOOLS/bash/repo-status.sh" --example > .repo-status.conf.sh
"$PROJECT_TOOLS/bash/repo-status.sh" --show
```

Installed, the same calls are `repo-status --example` and
`repo-status --show`. How the scripts are wired into Make targets is
described in each tool document.

[↑ Contents](#contents)

## Configuration

**Each script reads its config from the working directory.** The name follows
the script: `repo-status.sh` reads `.repo-status.conf.sh`; the extension
`.conf` without `.sh` works as well. `--config <file>` selects a different
file.

The config is a Bash snippet that the script sources and then validates. It
therefore contains only assignments and belongs in the respective project
repo. One exception: `screenshots` reads `.screenshots.conf.json`, because
screenshots need ordered steps; the file is only read as JSON, never executed.

Every script writes a valid starter config with `--example`; review it once
afterwards. The keys are described in the tool document, section “Format”.

[↑ Contents](#contents)

## Development

Setting up from the checkout, Make targets, tests and project layout are
described in the [developer documentation](docs/development.md) (German).

[↑ Contents](#contents)

## Further documentation

- [Tool documents](docs/tools/): invocation, workflow and config format for
  each script, linked in the [Tools](#tools) table.
- [Python package for project environments](docs/python-package.md): use the
  modules under `projecttools` in another project's venv.
- [CLI themes and spacing](docs/cli-themes.md): shared colours and layout of
  MakeLib, BashLib and ProjectTools.

[↑ Contents](#contents)

## License

Copyright © 2026 Michael Mitterer. **MangoLila GmbH** is the provider and
licensor.

ProjectTools is licensed under the **[EUPL 1.2](LICENSE)**, version 1.2 only.
It permits personal and commercial use, changes, redistribution, sale and
hosting without a paid license.

If you redistribute ProjectTools or a changed version, or offer it as a
network service, keep the copyright and license notices, mark your changes
and provide the corresponding source under the license's copyleft rules.

The warranty and liability exclusions in EUPL Articles 7 and 8 also apply to
consumers, as far as the law permits. Mandatory rights remain unaffected,
including liability for intent, gross negligence, personal injury and product
liability. No additional guarantee is given.

Contact: **office@MangoLila.at**.

Details: [LICENSE](LICENSE) · [German license text](LICENSE.de.txt) ·
[Provider and consumer declaration](LICENSING.md)

[↑ Contents](#contents)
