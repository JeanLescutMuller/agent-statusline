#!/usr/bin/env python3
"""iTerm2 status bar tiles: the tmux footer's parts, drawn by iTerm2 on the Mac (option B, a trial; the user, 2026-12-08).

The tmux footer runs where tmux runs (the NAS, inside `tm`); these tiles run in iTerm2 itself, so they always show the
Mac's machine and quota, whatever the terminal is ssh'd to. One tile per part, dragged into iTerm2's status bar
(Settings > Profiles > Session > Configure Status Bar):

    tile                         runs                                  shows
    agent-statusline: machine    tmux-footer-command.sh machine        name, 💾 memory, ⚙️ CPU, 💽 disks
    agent-statusline: account 1  tmux-footer-command.sh quota-row 1    account A: 5h, 7d, resets, billing
    agent-statusline: account 2  tmux-footer-command.sh quota-row 2    account B: the same

The text and its colours are the footer's own (same thresholds, same files read): its tmux styles (#[fg=green],
#[fg=colour247], bold) become the "very limited subset of HTML" iTerm2 takes from a script (iterm2 package 2.33,
statusbar.py): <font color="#rrggbb"> and <b>. iTerm2 draws <font color> only from its 2026-11-19 source
(NSAttributedString+PSM.m, commit 3c658db0be; a nightly build): each tile has a "Colours" checkbox (Configure
Component) to turn it off on an older iTerm2, which would show the tags as text.

Run by iTerm2 from its Scripts/AutoLaunch folder (install.sh links it there on a Mac), with iTerm2's Python API on
(Settings > General > Magic > Enable Python API). Reads nothing itself: it runs tmux-footer-command.sh, which reads
the machine's and the quota's files. Writes nothing.

    python3 iterm2_statusbar.py --render machine|account-1|account-2 [--plain]   # print a tile's HTML, no iTerm2
"""
from __future__ import annotations   # iTerm2's own Python runtime may be older than this repo's 3.14

import asyncio
import os
import re
import sys

FOOTER = os.environ.get("AGENT_STATUSLINE_FOOTER",
                        os.path.expanduser("~/opt/agent-statusline/providers/tmux-footer-command.sh"))
CADENCE_S = 5     # as tmux's status-interval: resource-guard writes its memory and CPU every 5 s
TIMEOUT_S = 4     # a footer run takes ~0.1 s; longer than a cadence and the next one would start before it ends
# iTerm2 starts an AutoLaunch script with launchd's PATH (/usr/bin:/bin:/usr/sbin:/sbin): the footer needs Homebrew's jq.
EXTRA_PATH = ["/opt/homebrew/bin", "/usr/local/bin", os.path.expanduser("~/.local/bin")]

# (tile name, footer arguments, exemplar shown in iTerm2's component menu)
TILES = [
    ("machine", ["machine"], "MacBook  💾 9.1G/16.0G  ⚙️  CPU 12%  💽 412G/1.0T"),
    ("account-1", ["quota-row", "1"], "A  5h [███░░░░░]  34%  7d [█░░░░░░░]  12%  Resets: 2h, 3d, 21d"),
    ("account-2", ["quota-row", "2"], "B  5h [█████░░░]  61%  7d [██░░░░░░]  25%  Resets: 4h, 5d, 9d"),
]
ID_PREFIX = "local.agent-statusline."

# tmux colour names -> #rrggbb, chosen for iTerm2's dark status bar (the footer's own colours were chosen for tmux's
# colour236 background); colourN and #rrggbb are converted exactly (xterm's 256-colour palette).
NAMED = {
    "black": "#000000", "red": "#ff5f5f", "green": "#5fd75f", "yellow": "#ffd75f", "blue": "#5f87ff",
    "magenta": "#d75fd7", "cyan": "#5fd7d7", "white": "#d0d0d0", "brightblack": "#808080", "brightred": "#ff8787",
    "brightgreen": "#87ff87", "brightyellow": "#ffff87", "brightblue": "#87afff", "brightmagenta": "#ff87ff",
    "brightcyan": "#87ffff", "brightwhite": "#ffffff",
}
BASE16 = ["#000000", "#800000", "#008000", "#808000", "#000080", "#800080", "#008080", "#c0c0c0",
          "#808080", "#ff0000", "#00ff00", "#ffff00", "#0000ff", "#ff00ff", "#00ffff", "#ffffff"]


def xterm_hex(n: int) -> str:
    """xterm's 256-colour palette: 0-15 the base colours, 16-231 a 6x6x6 cube, 232-255 a gray ramp."""
    if n < 16:
        return BASE16[n]
    if n < 232:
        n -= 16
        steps = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (steps[n // 36], steps[n // 6 % 6], steps[n % 6])
    g = 8 + 10 * (n - 232)
    return "#%02x%02x%02x" % (g, g, g)


def tmux_colour(name: str) -> str | None:
    """A tmux colour (green, colour247, #rrggbb) as #rrggbb; None for default or an unknown name."""
    name = name.lower()
    if re.fullmatch(r"#[0-9a-f]{6}", name):
        return name
    m = re.fullmatch(r"colou?r(\d{1,3})", name)
    if m and int(m.group(1)) < 256:
        return xterm_hex(int(m.group(1)))
    return NAMED.get(name)


def escape(text: str) -> str:
    # Only what iTerm2's parser decodes back (&amp; &lt; &gt;): html.escape's &#x27; would show as is.
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def tmux_to_html(text: str, colours: bool = True) -> str:
    """The footer's tmux-styled line as iTerm2's HTML: fg -> <font color>, bold -> <b>, default -> neither.

    Every run of text is wrapped on its own (no tag left open across runs), so the result never depends on how
    iTerm2 nests tags. colours=False: no <font> (an iTerm2 older than 2026-11-19 shows it as text), <b> kept.
    """
    out, fg, bold = [], None, False
    for style, run in re.findall(r"#\[([^\]]*)\]|((?:(?!#\[).)+)", text.rstrip("\n"), flags=re.S):
        if run:
            piece = escape(run)
            if bold and run.strip():
                piece = "<b>%s</b>" % piece
            if colours and fg and run.strip():
                piece = '<font color="%s">%s</font>' % (fg, piece)
            out.append(piece)
            continue
        for attr in (a.strip() for a in style.split(",")):
            if attr == "default":
                fg, bold = None, False
            elif attr.startswith("fg="):
                fg = tmux_colour(attr[3:])
            elif attr == "bold":
                bold = True
            elif attr in ("nobold", "none"):
                bold = False
            # bg=, fill=, align=, range=...: nothing in a tile (its background is iTerm2's, its place is the bar's)
    return "".join(out).rstrip()


async def footer_line(args: list[str]) -> str:
    """The footer's first line for these arguments, or a short ⚠ reason (shown in the tile instead of nothing)."""
    env = dict(os.environ)
    env["PATH"] = ":".join(EXTRA_PATH + [env.get("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")])
    try:
        proc = await asyncio.create_subprocess_exec(
            "/bin/bash", FOOTER, *args, env=env,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
    except OSError as e:
        return "⚠ agent-statusline: %s" % e.strerror
    try:
        out, err = await asyncio.wait_for(proc.communicate(), TIMEOUT_S)
    except asyncio.TimeoutError:
        proc.kill()
        await proc.wait()
        return "⚠ agent-statusline: the footer took over %d s" % TIMEOUT_S
    if proc.returncode != 0:
        reason = (err.decode(errors="replace").strip().splitlines() or ["exit %d" % proc.returncode])[-1]
        return "⚠ agent-statusline: %s" % reason[:80]
    return out.decode(errors="replace").split("\n", 1)[0]


async def render(tile: str, colours: bool = True) -> str:
    args = next(a for name, a, _ in TILES if name == tile)
    line = await footer_line(args)
    return escape(line) if line.startswith("⚠") else tmux_to_html(line, colours)


def make_rpc(iterm2, tile: str):
    """The function iTerm2 calls every CADENCE_S for this tile. iTerm2 knows a script's functions by name, so each
    tile's gets its own (agent_statusline_machine, ...) before StatusBarRPC registers it."""
    async def rpc(knobs):
        return await render(tile, bool(knobs.get("colours", True)))
    rpc.__name__ = "agent_statusline_" + re.sub(r"\W", "_", tile)
    return iterm2.StatusBarRPC(rpc)


async def main(connection) -> None:
    import iterm2
    for tile, args, exemplar in TILES:
        component = iterm2.StatusBarComponent(
            short_description="agent-statusline: " + tile.replace("-", " "),
            detailed_description="The tmux footer's `%s` part, run on this Mac every %d s" % (" ".join(args), CADENCE_S),
            knobs=[iterm2.CheckboxKnob("Colours (iTerm2 from 2026-11-19; off: plain text)", True, "colours")],
            exemplar=exemplar,
            update_cadence=CADENCE_S,
            identifier=ID_PREFIX + tile,
            format=iterm2.StatusBarComponent.Format.HTML)
        await component.async_register(connection, make_rpc(iterm2, tile))


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--render":
        if sys.argv[2] not in [t[0] for t in TILES]:
            sys.exit("usage: %s --render %s [--plain]" % (sys.argv[0], "|".join(t[0] for t in TILES)))
        print(asyncio.run(render(sys.argv[2], "--plain" not in sys.argv[3:])))
    else:
        import iterm2
        iterm2.run_forever(main)
