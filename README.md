<div align="center">

# ▲ gitpush

**Your whole Git workflow in one guided command.**
Branch → commit → push → pull request → merge → tag → cleanup.

[![CI](https://github.com/j-ned/gitpush-auto/actions/workflows/ci.yml/badge.svg)](https://github.com/j-ned/gitpush-auto/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/version-3.0.0-8bd17c)
![Bash 3.2+](https://img.shields.io/badge/bash-3.2%2B-61afef)
![macOS · Linux · WSL](https://img.shields.io/badge/macOS%20·%20Linux%20·%20WSL-supported-c678dd)
[![License: MIT](https://img.shields.io/badge/license-MIT-f0c674)](LICENSE)

**English** · [Français](README.fr.md)

<img src="assets/new-branch.png" alt="gitpush creating a feature branch, committing and pushing" width="760">

</div>

---

## Why

You know Git. You still type the same ten commands every day, and once in a while
you branch off the wrong base, push to `main` by mistake or forget to delete a merged branch.

`gitpush` asks a few short questions and runs the right commands for you, **showing
each one as it runs**. No config file, no daemon: one Bash script you can read in an afternoon.

## Features

- **Clean branches**: pick a type (`feature`, `fix`, `hotfix`, `refactor`, `perf`, `docs`,
  `test`, `chore`, `release`), type a name in plain words: `Dark mode` → `feature/dark-mode`.
  Always created from the **freshly fetched** base.
- **Conventional Commits** for free: `add toggle` on `feature/…` becomes `feat: add toggle`.
  A message that already has a type is left as is.
- **Push that recovers**: if the remote branch moved on, gitpush offers to rebase and push again.
- **Pull requests** through the [GitHub CLI](https://cli.github.com) (title prefilled, draft option),
  and it spots a PR that is already open.
- **Merge your way**: merge commit or squash. Conflicts stop safely, with a one-key abort.
- **Release tags**: the next semver is suggested from your last tag (`v1.4.2` → `v1.4.3` / `v1.5.0` / `v2.0.0`).
- **Cleanup**: delete the branch locally and on the remote in one answer.
- **Git Flow ready**: branch from `develop`, or let gitpush create it.
- **`--dry-run`**: see every Git command, change nothing.
- **English & français**: follows your system language.
- **Safe by design**: user input never goes through `eval`, the main branch is never committed to
  directly, and nothing is force-pushed.

<div align="center">
<img src="assets/ship.png" alt="gitpush squash-merging a branch, tagging v1.5.0 and deleting the branch" width="760">
</div>

## Install

You need **Git ≥ 2.23** and **Bash ≥ 3.2** (the one that ships with macOS is fine).

```bash
mkdir -p ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/j-ned/gitpush-auto/main/git-push.sh -o ~/.local/bin/gitpush
chmod +x ~/.local/bin/gitpush
```

Make sure `~/.local/bin` is in your `PATH` (add `export PATH="$HOME/.local/bin:$PATH"` to
`~/.zshrc` or `~/.bashrc`), then run `gitpush --version`.

<details>
<summary>Other options: clone + alias, Windows</summary>

**Clone and alias** (easy to update with `git pull`):

```bash
git clone https://github.com/j-ned/gitpush-auto.git ~/.gitpush
echo 'alias gitpush="$HOME/.gitpush/git-push.sh"' >> ~/.zshrc   # or ~/.bashrc
```

**Windows**: use [WSL](https://learn.microsoft.com/windows/wsl/install) or Git Bash and follow the steps above.

</details>

Optional: install the [GitHub CLI](https://cli.github.com) and run `gh auth login` to open pull requests from gitpush.

## Usage

Run it from anywhere inside a repository:

```bash
gitpush
```

| Where you are | What gitpush offers |
| --- | --- |
| On `main` / `master` | New branch from `main`, from `develop`, or set up `develop` |
| On any other branch | Continue on it, or start a new branch |

Then, step by step: commit (everything, staged only, or stash) → push → pull request →
merge (merge commit / squash / not now) → release tag → delete the branch.
Every step can be skipped.

### Options

| Option | Description |
| --- | --- |
| `-m, --message <msg>` | Commit message (skips the prompt) |
| `-n, --dry-run` | Show every Git command without running it |
| `--lang <fr\|en>` | Interface language (default: from `LANG`) |
| `--no-conventional` | Do not add a Conventional Commits prefix |
| `--no-logs` | Do not write the log file |
| `--no-color` | Disable colors (`NO_COLOR` is honored too) |
| `-V, --version` | Print the version |
| `-h, --help` | Print help |

### Environment

| Variable | Default | Purpose |
| --- | --- | --- |
| `GITPUSH_LANG` | from `LANG` | `fr` or `en` |
| `GITPUSH_REMOTE` | `origin` | Remote to fetch from and push to |
| `GITPUSH_MAIN` | auto-detected | Main branch, if detection gets it wrong |
| `GITPUSH_CONVENTIONAL` | `1` | `0` to keep commit messages untouched |
| `GITPUSH_NO_LOGS` | unset | `1` to disable logging |
| `GITPUSH_LOG_FILE` | `~/.local/state/gitpush/gitpush.log` | Log location |

### Dry run

<div align="center">
<img src="assets/dry-run.png" alt="gitpush --dry-run printing each Git command without running it" width="760">
</div>

`--dry-run` still runs `git fetch` (it only refreshes remote-tracking refs) so that what you see
matches what would really happen. Everything else is printed, not executed.

## FAQ

<details>
<summary>Does it ever force-push or rewrite shared history?</summary>

No. It pushes with plain `git push`. When a push is rejected, it offers `git pull --rebase` on
**your** branch, and only after you say yes.
</details>

<details>
<summary>What happens on a merge conflict?</summary>

gitpush stops and lists the conflicting files. Choose *resolve it myself* (you stay mid-merge
with instructions) or *abort*: the merge is undone and you are back on your branch, nothing pushed.
</details>

<details>
<summary>Why does deleting a squashed branch use <code>git branch -D</code>?</summary>

A squash merge writes new commits, so Git cannot see the branch as merged. gitpush only uses
`-D` right after the squash commit has been pushed; otherwise it uses the safe `-d`.
</details>

<details>
<summary>I used <code>git-push-en.sh</code> before. Will my alias break?</summary>

No. `git-push-en.sh` still exists and starts `git-push.sh` in English. If you only downloaded
that file on its own, download `git-push.sh` next to it.
</details>

<details>
<summary>What changed in 3.0?</summary>

One script for both languages, no more `eval` (commit messages can't run commands anymore),
fixed "new branch from another base" and local merge flows, Conventional Commits, semver tag
suggestions, push recovery, honest dry-run, a test suite and CI on Linux and macOS (bash 3.2).
Logs moved from `~/.gitpush.log` to `~/.local/state/gitpush/gitpush.log`.
</details>

## Development

```bash
tests/run.sh                        # end-to-end tests against throwaway repos
BASH_BIN=/bin/bash tests/run.sh     # same, under macOS's bash 3.2
shellcheck -x git-push.sh tests/run.sh
python3 tools/screenshots.py        # regenerate assets/ from real runs (needs Chrome)
```

Issues and pull requests are welcome. Please run the tests and ShellCheck first.

## License

[MIT](LICENSE)
