# agent-statusline

**One status line for both Claude Code and Codex CLI: model, machine, folder, context, git status and more, no root needed.**

Shared Claude Code / Codex status line: thin provider adapters around the same shell cache/format library and lazy caches. Claude shows two lines (since 2026-12-03, the user: the quotas, resets and memory moved to the tmux footer, below):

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

Codex displays three lines (model and place; session and resets; context, 5h, 7d, memory) as a one-line carousel, advancing every four seconds.

Personal, user-space tool - safe to run on any machine you don't own (no root/sudo assumed anywhere, aside from Codex's own install).

Display only (since 2026-11-07, agent-tracker v1): it runs no tracker code and writes nothing for another project. Usage tracking (quota percent, tokens and spend over time, pollers, telemetry, research, and the session files) is a separate project, [`agent-tracker`](https://github.com/JeanLescutMuller/agent-tracker) (was agent-usage-tracker, split out of this repo on 2026-09-30). The statusline is complete without it; with it, the tmux footer shows every account's quota. See "agent-tracker" below for the whole contract.

## Usage

```bash
bash install.sh
```

Idempotent: safe to re-run any time against a machine that already has agent-statusline installed. It deploys the shared library and provider adapters (symlinked from `~/.claude/statusline-command.sh` and `~/.codex/statusline-command.sh`), and - only if `codex` is on `PATH` - builds/deploys the status-line-command patch and checks `~/.codex/config.toml`. Requires `jq` (and `python3` for the Codex config check).

`install.sh` assumes a bare machine and carries no legacy-layout migration logic. To move to an incompatible on-disk layout (or just start clean), run:

```bash
bash uninstall.sh   # removes what install.sh deploys; preserves codex-patch/; flags anything else left over
bash install.sh     # fresh install
```

## Architecture

Two independent mandates share this repo:

- **Statusline architecture** — `src/statusline/` + `providers/`, deployed by `install.sh` and invoked on every render by Claude Code / Codex. This is the runtime path: shared cache, formatting, and per-provider adapters.
- **Codex patch** — `codex-patch/`, run only by hand, when the user expressly asks (never by `install.sh`, never automatically: a build took ~19 GB on 2026-11-19) to give Codex's TUI a `status_line_command` extension point it doesn't ship with on the pinned version. Build-time only; nothing in it runs on a render.

The diagram below is the **runtime view only** — what runs when a session renders its statusline. Dashed boxes belong to agent-tracker and are optional.

```mermaid
%%{init: {"flowchart": {"curve": "linear"}}}%%
flowchart TB
    claudeS(["Claude Code sessions (N)
    statusLine = agent-tracker tick | display (my-setup)"])
    codexS(["Codex TUI sessions (N)"])

    provclaude["providers/claude-statusline-command.sh
    one process per render, same script for every session"]
    provcodex["providers/codex-statusline-command.sh
    one process per render (~4s), same script for every session"]

    sharedlib[["src/statusline/cache.sh
    src/statusline/format.sh"]]

    subgraph state["~/opt/agent-statusline/state/ — shared cache files"]
        direction LR
        ccOther[("system/metrics, git/&lt;cwd&gt;/status, host-color/*
        shared by both providers")]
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
    codexS -->|"status_line_command"| provcodex

    provclaude --> sharedlib
    provcodex --> sharedlib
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

`AGENT_TRACKER_HOME` overrides the tracker's location (the tests point it at a temp dir). Before 2026-11-07, every render piped its payload into the tracker's `src/statusline_payload_reader.py` and printed its line, and touched `state/heartbeat/{claude,codex}` for the tracker's pollers; both are gone (the pollers read agent-tracker's own `last_seen.json`).

**Why the tmux footer shows the tracker's file, not a session's stdin.** `rate_limits` on stdin is only *that session's* last-known reading, updated solely when that session gets a fresh API response, while the 5h/7d quota is account-wide: sessions showing their own stdin disagree. The tracker keeps the one "latest reading" file for the account, fed by every session's payload and by its poller, so every open session shows the same, freshest number. This repo keeps no copy of it. Within `rate_limits`, a missing window means none is open: 0%, as the API reports it.

| Installed | Claude quota display (tmux footer) |
|---|---|
| Both | The tracker's file: freshest of every session's stdin and its polls |
| Statusline only | None (the Claude status line shows no quota since 2026-12-03) |
| Tracker only | No display; `tick` still records each payload if my-setup's `statusLine` runs it |

Codex never depends on the tracker: each Codex session shows its own payload's rate limits.

## tmux footer (since 2026-12-03)

A 2-line tmux status bar: the machine's memory and CPU, and every Claude account's quota (the Claude status line showed them until 2026-12-03). `providers/tmux-footer-command.sh` prints its parts as tmux styles (`#[fg=…]`): it sources `format.sh` and swaps its colour variables for tmux ones, so thresholds, bars and countdowns stay this project's. my-setup's `~/.tmux.conf` lays them out (only when the script is installed) and refreshes every 5 s:

```
 [session]  BabisNAS  💾 9.0G/31.1G  ⚙️  CPU 13%        A  5h [██░░░░░░]  30%  7d [█░░░░░░░]   8%  Resets:  2h,  4d,  3d (85 CHF)
 0:bash  1:claude …                                    B  5h [░░░░░░░░]   0%  7d [░░░░░░░░]   5%  Resets:  3h,  5d, 16d (85 CHF)
```

| Part | Command | Reads |
|---|---|---|
| machine name (its host colour), memory used/total, CPU % | `tmux-footer-command.sh machine` | resource-guard's `~/opt/resource-guard/state/now.tsv` (every 5 s; `RESOURCE_GUARD_DIR`): older than 30 s = gray with its age; missing: the name only |
| one row per Claude account (the Nth by name): 5h, 7d, their resets and the billing day as countdowns of at most 3 characters (days, then hours under 48 h, then minutes under 1 h), the billing price | `tmux-footer-command.sh quota-row N` | agent-tracker's `quota_latest.<name>.json` (rule 8: a window already reset = 0%, `now`) and `quota_rules.json` (`billing.next_ts`, `billing.price`; none: no billing part) |

Tested by `tests/test_provider_tmux.sh`.

## Runtime layout

Deploys shared code and state under `~/opt/agent-statusline/`:

    ~/opt/agent-statusline/
    ├── src/statusline/
    │   ├── cache.sh                      shared lazy-cache primitives (stale-while-revalidate, locking)
    │   ├── format.sh                     shared ANSI styling and segment formatting
    │   ├── refresh-git.sh                branch/untracked/unstaged/staged/conflicts/ahead/behind (no fetch)
    │   └── refresh-metrics.sh            used/total/percent memory
    ├── providers/                        deployed adapters (~/.claude and ~/.codex hold symlinks to these) and tmux-footer-command.sh
    ├── state/
    │   ├── host-color/<hostname>         terminal color the hostname is printed in (the name itself is read live)
    │   ├── system/metrics                used GiB, total GiB, percent
    │   ├── spin/                         per-provider spinner counters
    │   └── git/cwd/.../status            Git snapshot for that cwd
    ├── locks/                            refresh locks (noclobber files holding their epoch)
    └── codex-patch/                      Codex clone + build.log (kept by uninstall.sh)

Dynamic value files use ASCII file-separator delimiters and have a sibling `.timestamp` containing their refresh epoch. Renderers read both with Bash built-ins. Only the provider JSON payload requires `jq`.

## Lazy stale-while-revalidate flow

1. Read the existing value and timestamp.
2. If fresh, render it without starting a refresher.
3. If stale, try to create the lock file atomically (noclobber).
4. If another session owns the lock, immediately render the stale value.
5. The lock winner stamps the timestamp, then runs the refresher synchronously with a hard timeout.
6. Success atomically replaces the value; failure (or empty output) keeps the previous one until the next TTL - no retry on every render.
7. A lock older than its stale limit (a killed renderer) is taken over.

There is no polling daemon or scheduler. Work happens only for data currently being displayed, and sessions share machine-, provider-, and cwd-scoped results.

Nothing is logged: a failed refresh shows as a stale or missing segment. Rerun the refresher by hand (`bash ~/opt/agent-statusline/src/statusline/refresh-git.sh <dir>`) to see why.

| Cache | Scope | TTL | Refresh timeout |
|---|---|---:|---:|
| Host color | hostname | forever | none |
| Memory | machine | 30s | 1s |
| Git | exact cwd | 8s | 1s |

Claude quotas aren't in this table: the tmux footer reads agent-tracker's `quota_latest.<name>.json` (see "agent-tracker").

## Codex status-line patch

Codex's TUI does not natively support a `status_line_command` the way this project needs, on the supported pinned version. Everything for this lives in `codex-patch/`, self-contained and separate from the statusline architecture above. `install.sh` calls `codex-patch/install-codex-statusline-patch.sh`, which:

- Clones `openai/codex` at the exact release commit allowlisted in `codex-patch/supported-versions.tsv` (currently 0.150.1 through 0.154.0, 0.160.1, 0.164.0 and 0.166.0; unknown versions are left unpatched).
- Checks and applies the shared `codex-patch/patches/codex-status-line-command.patch`; almost all custom Rust lives in one isolated module to keep upstream integration points small.
- Builds a release binary with Cargo, pairs it with the matching official `codex-code-mode-host`, and deploys both as a `~/.codex/packages/standalone/releases/...` release, symlinked from `current`.
- Is idempotent: skips the clone/build entirely once the deployed binary's marker matches the pinned commit + patch hash.

Verbose clone/patch/compiler output is captured in `~/opt/agent-statusline/codex-patch/build.log`, never streamed to the terminal - only milestones and the final result print.

`install.sh` then checks, without editing, that `~/.codex/config.toml`'s `[tui]` has `status_line = ["custom"]` and `status_line_use_colors = true`, and prints those two lines when it doesn't. The patched binary reads `CODEX_STATUS_LINE_COMMAND` or falls back to `~/.codex/statusline-command.sh`.

The skill `skills/patch-statusline/` tells an agent to re-run this patch after a Codex update; `install.sh` copies it read-only to `~/opt/agent-statusline/skills/`, linked from `~/.claude/skills/` and `~/.agents/skills/` (edit it here, then re-run `install.sh`); `uninstall.sh` removes the links and the copy.

## Source files

Statusline architecture (runs on every render):

- `src/statusline/cache.sh`: paths, freshness, locking, timeouts, atomic writes, and the spinner counter.
- `src/statusline/format.sh`: shared colors, bars, limits, and Git formatting.
- `src/statusline/refresh-*.sh`: one bounded refresh attempt, without cache policy.
- `providers/claude-statusline-command.sh`: Claude adapter and its two-line layout; reads nothing of agent-tracker's.
- `providers/codex-statusline-command.sh`: Codex adapter and one-line layout.
- `install.sh` + `utils.sh`: deployment and the Codex config check - assumes a bare machine, no migration logic.
- `uninstall.sh`: removes everything `install.sh` deploys; preserves `codex-patch/`; flags anything else left over as an orphan.

Codex patch (build-time, one-off; see "Codex status-line patch" above):

- `codex-patch/install-codex-statusline-patch.sh`: clone/patch/build/deploy the binary.
- `codex-patch/supported-versions.tsv`: exact supported version/commit pairs.
- `codex-patch/patches/`: the shared cross-version patch.

## Tests

```bash
bash tests/run.sh
```

A hermetic bash test suite covering every file above - see `tests/README.md` for what's covered and, deliberately, what isn't (the real Codex `git clone` + `cargo build` path, and agent-tracker itself, replaced by a hand-written `quota_latest.json`).

## Offline testing

Set `STATUSLINE_RUNTIME_DIR` to a temporary directory, `STATUSLINE_LIB_DIR` to this repository's `src/statusline/` directory, and `AGENT_TRACKER_HOME` to an empty directory, then pipe a captured provider payload into the corresponding renderer. The first render may refresh stale data; subsequent Codex renders should start only Bash and one payload `jq`. That `jq` also supplies the refresh epoch used for cache freshness and carousel selection. `tests/run.sh` automates exactly this pattern.

## See also: several Claude accounts

Several Claude accounts on one machine: the overview (why, designs, how to use it, every piece and where it lives) is `/Users/jeanlescut/dev/infra/my-setup/claude-config/doc/claude_accounts.html`.
