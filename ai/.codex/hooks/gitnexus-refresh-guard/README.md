# GitNexus refresh guard

This local Codex Stop hook checks existing indexes under `~/workspace.ord`
and `~/workspace`. It does not execute commands from the repository or
change permissions, source files, or index metadata.

Before a turn finishes, the hook compares the current checkout's own index
`repoPath` and `lastCommit` with its root and Git HEAD. A stale or missing linked
worktree index forces one continuation with the exact command and
`sandbox_permissions="require_escalated"`. Existing Auto-review policy handles
the request. This also catches a failed ordinary-sandbox attempt followed by an
early final reply.

An unindexed main repository is ignored. An indexed main checkout does not count
as a linked worktree's index. A persistent failure after the continuation emits
an explicit warning rather than causing an infinite loop. An explicit user skip
or stop takes precedence over automatic maintenance.

The Stop hook is added alongside existing hooks in `~/.codex/hooks.json`.
The execution rule is in `~/.codex/AGENTS.md`; existing Auto-review policy stays
unchanged. Codex requires new hooks to be reviewed once in `/hooks` or
Settings > Hooks before they run. New sessions load the global instructions.

Run regression tests:

```sh
node --test ~/.codex/hooks/gitnexus-refresh-guard/guard.test.cjs
```

Reference: https://learn.chatgpt.com/docs/hooks#stop
