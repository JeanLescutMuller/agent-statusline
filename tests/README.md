# Tests

Pure bash, no external test framework - `harness.sh` is a small assert-style
helper (`assert_eq`, `assert_contains`, `assert_file_exists`, ...) styled
after `utils.sh`'s own color/step conventions.

```bash
bash tests/run.sh          # everything, a few seconds
bash tests/test_format.sh  # one file at a time; each is independently runnable
```

Every test is hermetic: real temp git repos, a real local bare "remote", and
a temp `$HOME` - nothing here touches your actual `~/.claude` or
`~/opt/agent-statusline`.

## What's intentionally not covered

- agent-tracker itself. `test_provider_claude.sh` covers this repo's side
  of the contract against a hand-written `quota_latest.json` (its reading
  shown, a passed reset at 0%, a missing window at 0%, an absent or broken
  file never breaks a render); the tracker's side is tested in its own repo.

## Files

| File | Covers |
|---|---|
| `harness.sh` | The assert helpers + fixture/isolation utilities every test file sources |
| `test_format.sh` | `src/statusline/format.sh` - pure functions, including the `–` for a missing quota reading |
| `test_cache.sh` | `src/statusline/cache.sh` - freshness, locking, refresh, host read |
| `test_refresh_git.sh` | `src/statusline/refresh-git.sh` against real temp repos and a local bare remote |
| `test_provider_claude.sh` | `providers/claude-statusline-command.sh` end to end: the two lines (bold account label, host, path, context bar colors, short session id, branch; no quota, resets or memory), a minimal payload, the account label from `CLAUDE_ACCOUNT` only (`[?]` when unset or not a plain name), and nothing created under agent-tracker's directory |
| `test_provider_tmux.sh` | `providers/tmux-footer-command.sh`: this machine's row (memory, CPU, disks, their colours, stale readings), the other machine's row over a fake ssh (its name and colour, the 5-s cache, unreachable, hanging, no resource-guard there, which machine by this one's name), and the Claude account rows |
| `test_install.sh` | `install.sh` - what it deploys (the lib, the Claude status line's symlink, the tmux footer), idempotency, a stale copy replaced by the symlink |
| `test_uninstall.sh` | `uninstall.sh` - full removal, orphan reporting |
| `test_utils.sh` | `utils.sh` |
| `test_repo_hygiene.sh` | `bash -n` on every script, shellcheck if installed, that only the tmux footer (and the Claude status line's accounts.json) touches agent-tracker, and nothing calls its old reader or keeps a heartbeat |

## Fixtures

`fixtures/` holds captured-payload JSON for the provider tests. `__CWD__` is
a placeholder each test substitutes with a real temp directory before piping
the payload in.
