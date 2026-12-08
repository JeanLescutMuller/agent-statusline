# agent-statusline development instructions

Development home: NAS (`~/dev/agents/agent-statusline` on the NAS, since 2026-11-22; no copy on the Mac: `tm agent-statusline` opens it). Why (U19, the user, 2026-11-22): the NAS by default; its Mac parts are installed on the Mac from GitHub with one command: `dev-install agent-statusline` (my-setup).

These instructions govern development of this repository. User-facing usage,
runtime layout, and the cache design are documented in `README.md` — this
file only covers things relevant to *working on* the project.

## Instruction-file scope

`CLAUDE.md` at the repository root is a compatibility symlink to this file.

## Repo layout

The mandate: the Claude status line and the tmux footer, sharing `src/statusline/` (colours, bars, countdown). The Codex status line (its provider, its binary patch, the skill patch-statusline) was dropped on 2026-12-06 (the user): Codex shows its built-in status line. See README.md's "Architecture" section for the call-graph diagram.

```
agent-statusline/
├── install.sh                    # deploy onto a bare machine: shared lib, the Claude status line (symlinked from ~/.claude), the tmux footer. No migration logic - see uninstall.sh
├── uninstall.sh                  # removes everything install.sh deploys; flags anything else left over as an orphan
├── utils.sh                      # shared echo/color helpers for install.sh and uninstall.sh
├── providers/                    # the Claude status line, the tmux footer (call into src/statusline/), iTerm2's status bar tiles (run the tmux footer)
├── src/statusline/               # shared cache/format lib + the git refresh script
└── tests/                        # hermetic bash test suite, see tests/README.md
```

## Install/uninstall

`install.sh` assumes a bare machine and carries no one-time migration logic. Past renames/restructurings (`lib/` → `src/statusline/`, the `agent-quota-tracker` fold-in and the 2026-09-30 split back out into `agent-usage-tracker`) would each have needed a permanent guard block in `install.sh`, and that only ever grows. If a change needs a layout migration: run `uninstall.sh` (removes what `install.sh` deploys, flags anything else left over as an orphan to check by hand), resolve any reported orphans, then run `install.sh` fresh. Don't add a migration guard back into `install.sh` instead - that's the pattern this pair replaced.

## Cross-project dependencies

Both are optional: absent, the statusline still renders.

- `src/statusline/cache.sh`'s `statusline_read_host` shells out to `~/opt/my-setup/bin/get_host_color` for the deterministic per-host color (falls back to a default). Owned by `my-setup`.
- **agent-tracker** (`~/dev/agents/agent-tracker`, was `agent-usage-tracker`, split out of this repo on 2026-09-30 - git history before that is here, up to `d744951`). The contract is one file, specified in README.md's "agent-tracker" section: the tmux footer reads `$AGENT_TRACKER_HOME/data/claude/quota_latest.<name>.json` (default `~/opt/agent-tracker`) and shows it, after rule 8 (a passed `resets_at` is 0%); the Claude provider does not read it (since 2026-12-03: no quota on its line; the account from `CLAUDE_ACCOUNT`). Since 2026-11-07 this repo is display only: no tracker script is run here and no heartbeat is written (before: the payload piped into `src/statusline_payload_reader.py`, and `state/heartbeat/*` mtimes). The chain `agent-tracker tick | bash ~/.claude/statusline-command.sh` is my-setup's `statusLine` setting, never this repo's. Rules that keep it clean:
  - Only `providers/tmux-footer-command.sh` references the tracker (enforced by `tests/test_repo_hygiene.sh`), and this repo never writes into the tracker's tree.
  - Never call a tracker script from a render; never write a file for the tracker.
  - Never let the tracker break a render: a missing or unreadable file falls back to the session's own stdin reading, or `–`. The file is the only Claude quota this repo shows besides the session's own (no copy kept here).
  - The file's format is agent-tracker's (its `IMPLEMENTATION.md` §4, the shape of stdin's `rate_limits`); changing it is a change in both repos.

## Tests

`bash tests/run.sh` before committing a change to `src/statusline/`, `providers/`, `install.sh` or `uninstall.sh`. See `tests/README.md` for what the suite covers and what it deliberately doesn't (agent-tracker itself, replaced by a hand-written `quota_latest.json` under `AGENT_TRACKER_HOME`). It's hermetic — temp git repos and a temp `$HOME` — and never touches this machine's real `~/.claude` or account state.
