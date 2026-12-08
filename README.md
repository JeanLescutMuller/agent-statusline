# agent-statusline

**The Claude Code status line and the tmux footer: model, machine, folder, context, git status, memory and every account's quota, no root needed.**

Two displays sharing `src/statusline/` (colours, bars, countdowns, lazy caches): the Claude Code status line and the tmux footer. The Codex status line was dropped on 2026-12-06 (the user): Codex shows its built-in status line.

The Claude status line shows two lines (since 2026-12-03, the user: the quotas, resets and memory moved to the tmux footer, below):

```
🤖 [A] Opus 5.5 (med)  🖥️  BabisNAS:~/dev/infra/my-setup
💬 [█░░░░░░░] 13%  🆔 bb2bde5e  🌿 main
```

| Part | Color |
|---|---|
| `[A]` the account, upper case: the one whose login the session uses, agent-tracker's `accounts.json` entry for `CLAUDE_CONFIG_DIR` (no `accounts.json`: `CLAUDE_ACCOUNT`); `[?]` when unknown | bold |
| the machine's name | its own color, from my-setup's `get_host_color` |
| 💬 the context bar and % | green below 40%, yellow 40-89%, red from 90% |
| 🆔 the session id's first 8 characters | dark gray |

Personal, user-space tool - safe to run on any machine you don't own (no root/sudo assumed anywhere).

Display only (since 2026-11-07, agent-tracker v1): it runs no tracker code and writes nothing for another project. Usage tracking (quota percent, tokens and spend over time, pollers, telemetry, research, and the session files) is a separate project, [`agent-tracker`](https://github.com/JeanLescutMuller/agent-tracker) (was agent-usage-tracker, split out of this repo on 2026-09-30). The statusline is complete without it; with it, the tmux footer shows every account's quota. See "agent-tracker" below for the whole contract.

## Usage

```bash
bash install.sh
```

Idempotent: safe to re-run any time against a machine that already has agent-statusline installed. It deploys the shared library, the Claude status line (symlinked from `~/.claude/statusline-command.sh`) and the tmux footer. Requires `jq`.

`install.sh` assumes a bare machine and carries no legacy-layout migration logic. To move to an incompatible on-disk layout (or just start clean), run:

```bash
bash uninstall.sh   # removes what install.sh deploys; flags anything else left over
bash install.sh     # fresh install
```

## Architecture

`src/statusline/` (shared cache and formatting) + `providers/` (the Claude status line and the tmux footer), deployed by `install.sh`. The diagram shows what runs when a Claude session renders its status line; the tmux footer is in its own section below. Dashed boxes belong to agent-tracker and are optional.

```mermaid
%%{init: {"flowchart": {"curve": "linear"}}}%%
flowchart TB
    claudeS(["Claude Code sessions (N)
    statusLine = agent-tracker tick | display (my-setup)"])

    provclaude["providers/claude-statusline-command.sh
    one process per render, same script for every session"]

    sharedlib[["src/statusline/cache.sh
    src/statusline/format.sh"]]

    subgraph state["~/opt/agent-statusline/state/ — shared cache files"]
        direction LR
        ccOther[("git/&lt;cwd&gt;/status, host-color/*
        shared by every session")]
    end

    subgraph tracker["~/opt/agent-tracker/ — optional, separate project"]
        direction LR
        tick["agent-tracker tick
        records the payload, copies it to stdout"]
        ccC[("data/claude/quota_latest.&lt;name&gt;.json")]
        pollers["pollers (LaunchAgent)"]
    end

    claudeS -->|"payload on stdin"| tick
    tick -->|"same payload, unchanged"| provclaude

    provclaude --> sharedlib
    sharedlib --> ccOther

    tick -->|"writes if fresher"| ccC
    pollers -->|"writes if fresher"| ccC

    style tracker stroke-dasharray: 5 5
```

## agent-tracker

The whole contract between the two projects is one file, written by agent-tracker, read here. Only the tmux footer (`providers/tmux-footer-command.sh`, below) touches it (the Claude provider too until 2026-12-03) (enforced by `tests/test_repo_hygiene.sh`), and this repo never runs a tracker script. The chain that feeds the tracker, `agent-tracker tick | bash ~/.claude/statusline-command.sh`, is my-setup's `statusLine` setting (`modules/claude_config.sh`), so reinstalling or rewriting this display cannot drop the tracking.

| Interface | Written by | Read by | What |
|---|---|---|---|
| `$AGENT_TRACKER_HOME/data/claude/quota_latest.<name>.json` (one per Claude account; default `~/opt/agent-tracker`) | agent-tracker (`tick`, its pollers), temp + rename | tmux footer | The account's freshest 5h/7d reading: `{"ts","dt","source","machine","five_hour":{"used_percentage","resets_at"},"seven_day":{…}}`, the shape of stdin's `rate_limits` (agent-tracker's `IMPLEMENTATION.md` §4), read after its `FOR_READERS.md` rule 8 (a window whose `resets_at` has passed is at 0%; a missing window: 0%). The Claude status line no longer reads it (since 2026-12-03). |
| `$AGENT_TRACKER_HOME/data/claude/accounts.json` | agent-tracker (`claude_accounts.py --cache`), temp + rename | Claude status line | `{"ts","accounts":{<config folder>:{"name","org_uuid"}}}`: the session's account is the entry for its `CLAUDE_CONFIG_DIR` (unset: `~/.claude`), the folder Claude takes its login from (agent-tracker `FOR_READERS.md` rule 19; 2026-12-04) |

`AGENT_TRACKER_HOME` overrides the tracker's location (the tests point it at a temp dir). Before 2026-11-07, every render piped its payload into the tracker's `src/statusline_payload_reader.py` and printed its line, and touched `state/heartbeat/*` for the tracker's pollers; both are gone (the pollers read agent-tracker's own `last_seen.json`).

**Why the tmux footer shows the tracker's file, not a session's stdin.** `rate_limits` on stdin is only *that session's* last-known reading, updated solely when that session gets a fresh API response, while the 5h/7d quota is account-wide: sessions showing their own stdin disagree. The tracker keeps the one "latest reading" file for the account, fed by every session's payload and by its poller, so every open session shows the same, freshest number. This repo keeps no copy of it. Within `rate_limits`, a missing window means none is open: 0%, as the API reports it.

| Installed | Claude quota display (tmux footer) |
|---|---|
| Both | The tracker's file: freshest of every session's stdin and its polls |
| Statusline only | None (the Claude status line shows no quota since 2026-12-03) |
| Tracker only | No display; `tick` still records each payload if my-setup's `statusLine` runs it |

## tmux footer (since 2026-12-03)

A 2-line tmux status bar: the machine's memory and CPU, and every Claude account's quota (the Claude status line showed them until 2026-12-03). `providers/tmux-footer-command.sh` prints its parts as tmux styles (`#[fg=…]`): it sources `format.sh` and swaps its colour variables for tmux ones, so thresholds, bars and countdowns stay this project's. my-setup's `~/.tmux.conf` lays them out (only when the script is installed) and refreshes every 5 s:

```
 [session]  BabisNAS  💾 9.0G/31.1G  ⚙️  CPU 13%  💽 private 8.7G/901G · public 435G/901G · sys 94G/107G · home 386G/442G        A  5h [██░░░░░░]  30%  7d [█░░░░░░░]   8%  Resets:  2h,  4d,  3d (85 CHF)
 0:bash  1:claude …                                    B  5h [░░░░░░░░]   0%  7d [░░░░░░░░]   5%  Resets:  3h,  5d, 16d (85 CHF)
```

| Part | Command | Reads |
|---|---|---|
| machine name (its host colour), memory used/total, CPU %, each disk's available/total (💽, since 2026-12-08: amber from 80 % used, red from 90 %; one disk: no name) | `tmux-footer-command.sh machine` | resource-guard's `~/opt/resource-guard/state/now.tsv` (every 5 s; `RESOURCE_GUARD_DIR`): older than 30 s = gray with its age; missing: the name only. Its `state/disks.tsv` (every 60 s): older than 3 min = gray; missing: no disk part |
| one row per Claude account (the Nth by name): 5h, 7d, their resets and the billing day as countdowns of at most 3 characters (days, then hours under 48 h, then minutes under 1 h), the billing price | `tmux-footer-command.sh quota-row N` | agent-tracker's `quota_latest.<name>.json` (rule 8: a window already reset = 0%, `now`) and `quota_rules.json` (`billing.next_ts`, `billing.price`; none: no billing part) |

Tested by `tests/test_provider_tmux.sh`.

## iTerm2 status bar tiles (a trial, since 2026-12-08)

The tmux footer runs where tmux runs: inside `tm` on the NAS, it shows the NAS. iTerm2's own status bar runs in iTerm2, on the Mac, whatever the terminal is ssh'd to. `providers/iterm2_statusbar.py` gives it the footer's parts as 3 tiles, each dragged into the bar on its own; their text and colours are the footer's (it runs `tmux-footer-command.sh` every 5 s and turns its tmux styles into iTerm2's `<font color>` and `<b>`).

```
 MacBook  💾 9.1G/16.0G  ⚙️  CPU 12%  💽 412G/1.0T │ A  5h [███░░░░░]  34% … │ B  5h [█████░░░]  61% …
 └──────────── agent-statusline: machine ─────────┘ └─ … account 1 ──────────┘ └─ … account 2 ──────────┘
```

| What | How |
|---|---|
| Deployed | `install.sh`, only where iTerm2's folder exists (a Mac): a symlink `~/Library/Application Support/iTerm2/Scripts/AutoLaunch/agent-statusline.py`; iTerm2 starts it at its own start |
| Turned on | iTerm2: Settings > General > Magic > Enable Python API; then Settings > Profiles > Session > Status bar enabled > Configure Status Bar, drag the `agent-statusline: …` tiles; Settings > Appearance > General > Status bar location: Bottom |
| Colours | `<font color>` is drawn by iTerm2 from its 2026-11-19 source (a nightly build); an older one shows the tags as text: untick the tile's "Colours" checkbox (Configure Component) |
| By hand | `python3 ~/opt/agent-statusline/providers/iterm2_statusbar.py --render machine` prints a tile's HTML, no iTerm2 |
| Failures | the tile shows `⚠ agent-statusline: <reason>` (footer missing, failing, or over 4 s) |
| Limits | one line for the whole bar; only the Mac's data (the NAS's: not yet) |

Tested by `tests/test_provider_iterm2.sh` (a fake `iterm2` module in `tests/fixtures/fake_iterm2/`).

## Runtime layout

Deploys shared code and state under `~/opt/agent-statusline/`:

    ~/opt/agent-statusline/
    ├── src/statusline/
    │   ├── cache.sh                      shared lazy-cache primitives (stale-while-revalidate, locking)
    │   ├── format.sh                     shared ANSI styling and segment formatting
    │   └── refresh-git.sh                branch/untracked/unstaged/staged/conflicts/ahead/behind (no fetch)
    ├── providers/                        claude-statusline-command.sh (~/.claude holds a symlink to it), tmux-footer-command.sh,
    │                                     iterm2_statusbar.py (a Mac: iTerm2's Scripts/AutoLaunch holds a symlink to it)
    ├── state/
    │   ├── host-color/<hostname>         terminal color the hostname is printed in (the name itself is read live)
    │   └── git/cwd/.../status            Git snapshot for that cwd
    └── locks/                            refresh locks (noclobber files holding their epoch)

Dynamic value files use ASCII file-separator delimiters and have a sibling `.timestamp` containing their refresh epoch. Renderers read both with Bash built-ins. Only the provider JSON payload requires `jq`.

## Lazy stale-while-revalidate flow

1. Read the existing value and timestamp.
2. If fresh, render it without starting a refresher.
3. If stale, try to create the lock file atomically (noclobber).
4. If another session owns the lock, immediately render the stale value.
5. The lock winner stamps the timestamp, then runs the refresher synchronously with a hard timeout.
6. Success atomically replaces the value; failure (or empty output) keeps the previous one until the next TTL - no retry on every render.
7. A lock older than its stale limit (a killed renderer) is taken over.

There is no polling daemon or scheduler. Work happens only for data currently being displayed, and sessions share machine- and cwd-scoped results.

Nothing is logged: a failed refresh shows as a stale or missing segment. Rerun the refresher by hand (`bash ~/opt/agent-statusline/src/statusline/refresh-git.sh <dir>`) to see why.

| Cache | Scope | TTL | Refresh timeout |
|---|---|---:|---:|
| Host color | hostname | forever | none |
| Git | exact cwd | 8s | 1s |

Memory and Claude quotas aren't in this table: the tmux footer reads resource-guard's `now.tsv` and agent-tracker's `quota_latest.<name>.json` directly (see "tmux footer" and "agent-tracker").

## Source files

- `src/statusline/cache.sh`: paths, freshness, locking, timeouts, atomic writes, and the host read.
- `src/statusline/format.sh`: shared colors, bars, countdowns, and Git formatting.
- `src/statusline/refresh-git.sh`: one bounded refresh attempt, without cache policy.
- `providers/claude-statusline-command.sh`: Claude adapter and its two-line layout; reads only agent-tracker's `accounts.json`.
- `providers/tmux-footer-command.sh`: the tmux footer (see "tmux footer").
- `providers/iterm2_statusbar.py`: iTerm2's status bar tiles, made of the tmux footer's parts (see "iTerm2 status bar tiles").
- `install.sh` + `utils.sh`: deployment - assumes a bare machine, no migration logic.
- `uninstall.sh`: removes everything `install.sh` deploys; flags anything else left over as an orphan.

## Tests

```bash
bash tests/run.sh
```

A hermetic bash test suite covering every file above - see `tests/README.md` for what's covered and, deliberately, what isn't (agent-tracker itself, replaced by a hand-written `quota_latest.json`).

## Offline testing

Set `STATUSLINE_RUNTIME_DIR` to a temporary directory, `STATUSLINE_LIB_DIR` to this repository's `src/statusline/` directory, and `AGENT_TRACKER_HOME` to an empty directory, then pipe a captured provider payload into the corresponding renderer. The first render may refresh stale data. `tests/run.sh` automates exactly this pattern.

## See also: several Claude accounts

Several Claude accounts on one machine: the overview (why, designs, how to use it, every piece and where it lives) is `/Users/jeanlescut/dev/infra/my-setup/claude-config/doc/claude_accounts.html`.
