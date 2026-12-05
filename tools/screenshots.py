#!/usr/bin/env python3
"""Regenerate the README / Product Hunt screenshots from real gitpush runs.

Each scenario builds a throwaway demo repository (with a local bare remote),
drives git-push.sh in a pseudo-terminal like a user would, records the ANSI
output, renders it as a terminal window in HTML and screenshots it with
headless Chrome.

    python3 tools/screenshots.py            # writes assets/*.png
    CHROME=/path/to/chrome python3 tools/screenshots.py
"""

from __future__ import annotations

import html
import os
import pty
import re
import select
import shutil
import subprocess
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "git-push.sh"
ASSETS = ROOT / "assets"
CHROME = os.environ.get("CHROME") or shutil.which("google-chrome") or shutil.which("chromium") or "chromium"

PALETTE = {  # One Dark-like, readable on GitHub light and dark themes
    30: "#3b4048", 31: "#ef6b73", 32: "#8bd17c", 33: "#f0c674", 34: "#61afef",
    35: "#c678dd", 36: "#56c8d8", 37: "#d7dae0",
}
FG, BG = "#d7dae0", "#1e2127"


# ---------------------------------------------------------------- demo repos

def git(cwd: Path, *args: str) -> None:
    subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True)


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def demo_repo(base: Path) -> Path:
    remote, work = base / "acme" / "webapp.git", base / "webapp"
    git(base, "init", "-q", "--bare", str(remote))
    git(remote, "symbolic-ref", "HEAD", "refs/heads/main")
    git(base, "clone", "-q", str(remote), str(work))
    write(work / "README.md", "# webapp\n")
    write(work / "src/app.ts", "export const app = () => 'hello';\n")
    git(work, "add", "-A")
    git(work, "commit", "-qm", "chore: initial commit")
    git(work, "tag", "-a", "v1.4.2", "-m", "v1.4.2")
    git(work, "push", "-q", "-u", "origin", "main", "--follow-tags")
    return work


def setup_new_branch(work: Path) -> None:
    write(work / "src/theme.ts", "export const theme = 'dark';\n")
    write(work / "src/app.ts", "export const app = () => 'hello, dark mode';\n")


def setup_ship(work: Path) -> None:
    git(work, "switch", "-qc", "feature/dark-mode")
    write(work / "src/theme.ts", "export const theme = 'dark';\n")
    git(work, "add", "-A")
    git(work, "commit", "-qm", "feat: add dark theme")
    git(work, "push", "-q", "-u", "origin", "feature/dark-mode")
    write(work / "src/toggle.ts", "export const toggle = () => {};\n")
    git(work, "add", "-A")
    git(work, "commit", "-qm", "feat: add theme toggle")


# ---------------------------------------------------------------- pty driver

def drive(work: Path, args: list[str], answers: list[str], lang: str) -> str:
    env = {
        **os.environ,
        "TERM": "xterm-256color", "COLUMNS": "96", "LINES": "60",
        "GITPUSH_LANG": lang, "GITPUSH_NO_LOGS": "1", "NO_COLOR": "",
        "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_AUTHOR_NAME": "Demo", "GIT_AUTHOR_EMAIL": "demo@example.com",
        "GIT_COMMITTER_NAME": "Demo", "GIT_COMMITTER_EMAIL": "demo@example.com",
        "INPUTRC": os.devnull, "LC_ALL": "C.UTF-8",  # git's own messages in English
        "PATH": "/usr/bin:/bin",  # no gh: local remote anyway
    }
    env.pop("NO_COLOR")
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(work)
        os.execvpe("bash", ["bash", str(SCRIPT), *args], env)

    out = bytearray()

    def read_until_idle(idle: float = 0.6, limit: float = 15.0) -> bool:
        start, last = time.time(), time.time()
        while time.time() - start < limit:
            ready, _, _ = select.select([fd], [], [], 0.05)
            if ready:
                try:
                    chunk = os.read(fd, 4096)
                except OSError:
                    return False
                if not chunk:
                    return False
                out.extend(chunk)
                last = time.time()
            elif time.time() - last > idle:
                return True
        return True

    for answer in answers:
        if not read_until_idle():
            break
        for ch in answer:
            os.write(fd, ch.encode())
            time.sleep(0.01)
        os.write(fd, b"\r")
    read_until_idle(idle=1.0)
    os.waitpid(pid, 0)
    return out.decode("utf-8", "replace")


# ---------------------------------------------------------------- ANSI → HTML

CSI = re.compile(r"\x1b\[([0-9;?]*)([A-Za-z])|\x1b\][^\x07]*\x07|\x1b[()][A-Z0-9]|\x1b[=>]")


def ansi_to_lines(raw: str) -> list[list[tuple[str, dict]]]:
    lines: list[list[tuple[str, dict]]] = [[]]
    col, style = 0, {}
    pos = 0
    for m in list(CSI.finditer(raw)) + [None]:
        text = raw[pos:m.start()] if m else raw[pos:]
        for ch in text:
            if ch == "\n":
                lines.append([])
                col = 0
            elif ch == "\r":
                col = 0
            elif ch in "\x07\x08":
                col = max(0, col - 1) if ch == "\x08" else col
            else:
                row = lines[-1]
                cell = (ch, dict(style))
                if col < len(row):
                    row[col] = cell
                else:
                    row.append(cell)
                col += 1
        if not m:
            break
        pos = m.end()
        if m.group(2) == "m":
            for code in [int(c) for c in (m.group(1) or "0").split(";") if c.isdigit()] or [0]:
                if code == 0:
                    style = {}
                elif code == 1:
                    style["bold"] = True
                elif code == 2:
                    style["dim"] = True
                elif 30 <= code <= 37:
                    style["fg"] = PALETTE[code]
                elif code == 39:
                    style.pop("fg", None)
        elif m.group(2) == "K":  # erase to end of line
            del lines[-1][col:]
    while lines and not lines[-1]:
        lines.pop()
    return lines


def lines_to_html(lines: list[list[tuple[str, dict]]]) -> str:
    rendered = []
    for row in lines:
        parts, current, buf = [], None, ""
        for ch, st in row + [("", {"end": True})]:
            if st != current and buf:
                css = []
                if current.get("fg"):
                    css.append(f"color:{current['fg']}")
                if current.get("bold"):
                    css.append("font-weight:700")
                if current.get("dim"):
                    css.append("opacity:.55")
                parts.append(f'<span style="{";".join(css)}">{html.escape(buf)}</span>' if css else html.escape(buf))
                buf = ""
            current = st
            buf += ch
        rendered.append("".join(parts))
    return "\n".join(rendered)


# ---------------------------------------------------------------- rendering

PAGE = """<!doctype html><html><head><meta charset="utf-8"><style>
html,body{{margin:0;background:{page_bg}}}
body{{padding:{pad}px;box-sizing:border-box;width:{width}px;{body_extra}}}
.win{{background:{bg};border-radius:12px;box-shadow:0 24px 60px rgba(0,0,0,.35),0 0 0 1px rgba(255,255,255,.06);overflow:hidden}}
.bar{{height:38px;display:flex;align-items:center;gap:8px;padding:0 16px;background:#16181d}}
.dot{{width:12px;height:12px;border-radius:50%}}
.title{{flex:1;text-align:center;color:#7f848e;font:13px/1 system-ui,sans-serif;margin-right:52px}}
pre{{margin:0;padding:18px 22px 22px;color:{fg};font:15px/1.5 "FiraCode Nerd Font Mono","Fira Code","DejaVu Sans Mono",monospace;
     white-space:pre;font-variant-ligatures:none}}
.ps1{{color:#56c8d8}} .cmd{{color:{fg};font-weight:700}}
{extra_css}
</style></head><body>{before}<div class="win"><div class="bar">
<span class="dot" style="background:#ff5f57"></span><span class="dot" style="background:#febc2e"></span>
<span class="dot" style="background:#28c840"></span><span class="title">{title}</span></div>
<pre><span class="ps1">~/code/webapp</span> <span style="color:#c678dd">❯</span> <span class="cmd">{command}</span>
{body}</pre></div>{after}</body></html>"""


def screenshot(page: str, out: Path, width: int, height: int) -> None:
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False) as f:
        f.write(page)
    try:
        subprocess.run([
            CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-sandbox",
            "--force-device-scale-factor=2", f"--window-size={width},{height}",
            f"--screenshot={out}", "--default-background-color=00000000", f"file://{f.name}",
        ], check=True, capture_output=True)
    finally:
        os.unlink(f.name)


def readme_shot(raw: str, command: str, out: Path) -> None:
    lines = ansi_to_lines(raw)
    width, pad = 940, 24
    height = 38 + 40 + 22 * (len(lines) + 1) + 2 * pad + 6
    page = PAGE.format(page_bg="transparent", pad=pad, width=width, body_extra="", bg=BG, fg=FG,
                       title="webapp — zsh", command=html.escape(command), body=lines_to_html(lines),
                       extra_css="", before="", after="")
    screenshot(page, out, width, height)


def product_hunt_shot(raw: str, command: str, out: Path, headline: str, sub: str, tail: int) -> None:
    lines = ansi_to_lines(raw)
    if len(lines) > tail:
        lines = [[("…", {"dim": True})]] + lines[-tail:]
    css = """
body{display:flex;gap:44px;align-items:center;height:760px}
.copy{width:360px;flex:none;color:#fff;font-family:system-ui,-apple-system,"Segoe UI",sans-serif}
.copy h1{font-size:44px;line-height:1.08;margin:0 0 18px;letter-spacing:-.02em}
.copy p{font-size:19px;line-height:1.45;margin:0;color:rgba(255,255,255,.78)}
.copy .logo{font:700 18px/1 "FiraCode Nerd Font Mono",monospace;color:#f0c674;margin-bottom:26px}
.win{flex:1;min-width:0}
pre{font-size:14px}"""
    before = (f'<div class="copy"><div class="logo">▲ gitpush</div><h1>{html.escape(headline)}</h1>'
              f'<p>{html.escape(sub)}</p></div>')
    page = PAGE.format(page_bg="linear-gradient(135deg,#2b1055 0%,#7597de 100%)", pad=56, width=1270,
                       body_extra="height:760px", bg=BG, fg=FG, title="webapp — zsh",
                       command=html.escape(command), body=lines_to_html(lines), extra_css=css,
                       before=before, after="")
    screenshot(page, out, 1270, 760)


# ---------------------------------------------------------------- scenarios

@dataclass
class Scenario:
    name: str
    lang: str
    setup: callable
    answers: list[str]
    args: tuple[str, ...] = ()


SCENARIOS = [
    # main → new feature branch → commit everything → push, no merge yet
    Scenario("new-branch", "en", setup_new_branch, ["1", "1", "Dark mode", "1", "add dark mode toggle", "3"]),
    # existing branch → squash merge → minor release tag → cleanup
    Scenario("ship", "en", setup_ship, ["1", "2", "feat: dark mode", "y", "2", "y"]),
    Scenario("new-branch-fr", "fr", setup_new_branch, ["1", "1", "Mode sombre", "1", "ajoute le mode sombre", "3"]),
    Scenario("dry-run", "en", setup_new_branch, ["1", "1", "Dark mode", "1", "add dark mode toggle", "3"], ("--dry-run",)),
]


def main() -> None:
    ASSETS.mkdir(exist_ok=True)
    (ASSETS / "producthunt").mkdir(exist_ok=True)
    captures = {}
    for sc in SCENARIOS:
        with tempfile.TemporaryDirectory() as tmp:
            work = demo_repo(Path(tmp))
            sc.setup(work)
            raw = drive(work, list(sc.args), sc.answers, sc.lang)
        command = " ".join(["gitpush", *sc.args])
        captures[sc.name] = (raw, command)
        readme_shot(raw, command, ASSETS / f"{sc.name}.png")
        print(f"assets/{sc.name}.png")

    ph = [
        ("new-branch", "1-branch.png", "Ship a branch in one command",
         "Pick a type, name it, commit, push. gitpush runs the Git commands and shows each one.", 26),
        ("ship", "2-ship.png", "Merge, tag, clean up",
         "Squash or merge, get the next semver tag suggested, delete the branch everywhere.", 28),
        ("dry-run", "3-dry-run.png", "See every command before it runs",
         "--dry-run prints the exact Git commands. Nothing is changed.", 26),
        ("new-branch-fr", "4-francais.png", "English & français",
         "The language follows your system. Bash 3.2+, macOS, Linux, WSL.", 26),
    ]
    thumb = ('<!doctype html><html><body style="margin:0;width:240px;height:240px;display:grid;place-items:center;'
             'background:linear-gradient(135deg,#2b1055,#7597de)"><div style="text-align:center;color:#fff;'
             'font:700 92px/1 \'FiraCode Nerd Font Mono\',monospace"><div style="color:#f0c674">▲</div>'
             '<div style="font-size:30px;margin-top:14px">gitpush</div></div></body></html>')
    screenshot(thumb, ASSETS / "producthunt" / "thumbnail.png", 240, 240)
    print("assets/producthunt/thumbnail.png")
    for name, file, headline, sub, tail in ph:
        raw, command = captures[name]
        product_hunt_shot(raw, command, ASSETS / "producthunt" / file, headline, sub, tail)
        print(f"assets/producthunt/{file}")


if __name__ == "__main__":
    main()
