# Product Hunt launch kit

Everything to paste into the Product Hunt submission form. Images are in
[`assets/producthunt/`](../assets/producthunt) (regenerate with `python3 tools/screenshots.py`).

## Name

gitpush

## Tagline (≤ 60 characters)

Your whole Git workflow in one guided command

Alternatives:
- Branch, commit, push, PR, merge, tag. One command.
- A friendly co-pilot for your daily Git routine

## Description (≤ 260 characters)

gitpush is a single Bash script that walks you through branch → commit → push → pull request →
merge → release tag → cleanup. It shows every Git command it runs, has a dry-run mode, and
speaks English and French. Free and open source.

## Links

- Website / repo: https://github.com/j-ned/gitpush-auto
- Install: `mkdir -p ~/.local/bin && curl -fsSL https://raw.githubusercontent.com/j-ned/gitpush-auto/main/git-push.sh -o ~/.local/bin/gitpush && chmod +x ~/.local/bin/gitpush`

## Topics

Developer Tools · Open Source · GitHub · Productivity

## Pricing

Free (MIT)

## Gallery (1270 × 760, upload in this order)

1. `assets/producthunt/1-branch.png`: Ship a branch in one command
2. `assets/producthunt/2-ship.png`: Merge, tag, clean up
3. `assets/producthunt/3-dry-run.png`: See every command before it runs
4. `assets/producthunt/4-francais.png`: English & français

Thumbnail (240 × 240): `assets/producthunt/thumbnail.png`

## Maker's first comment

> Hi Product Hunt 👋
>
> I built gitpush because I kept typing the same Git commands every day and still made the
> classic mistakes: branching off a stale `main`, forgetting to delete merged branches,
> inconsistent commit messages.
>
> gitpush is one Bash script. Run `gitpush` in any repo and it asks a few short questions:
> branch type and name, what to commit, whether to open a PR, merge or squash, which version to tag.
> It **prints every Git command it runs**, so you learn and stay in control, and `--dry-run`
> shows them without touching anything.
>
> A few details I care about:
> • Conventional Commits prefixes added for you (`feat:`, `fix:`…)
> • Next semver tag suggested from your last one
> • Conflicts stop safely, with a one-key abort
> • No `eval`, no force-push, works with the bash 3.2 that ships with macOS
> • English and French
>
> It's free and MIT-licensed. I'd love your feedback: what's the Git chore you'd want automated next?
