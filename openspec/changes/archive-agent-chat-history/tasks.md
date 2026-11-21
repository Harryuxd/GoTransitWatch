# Tasks

## 1. Export script

- [x] 1.1 Create `scripts/export-agent-history.mjs` that lists sessions via agent-recall, filters by `cwd` containing `Go Transit-Tracker`, and exports each with `read --out`; verify a dry run (`--dry-run`) prints the expected 36+ sessions split Claude/Cursor/Codex.
- [x] 1.2 Add manifest-based incremental logic (`docs/agent-history/.manifest.json`); verify a second run changes no files and a simulated updated session rewrites only its file.
- [x] 1.3 Add redaction (pattern + literal values from `.env*`/`LocalSecrets.xcconfig`) and a post-write scan that exits non-zero on findings; verify with a fixture transcript containing fake keys that output shows `[REDACTED]`.
- [x] 1.4 Add a short usage doc at `docs/agent-history/README.md` and verify the documented command runs as written.

## 2. Initial export and index

- [x] 2.1 Run the export; verify `docs/agent-history/{claude,cursor,codex}/` contain one file per conversation and worktree chats are included.
- [x] 2.2 Generate `docs/agent-history/INDEX.md`; verify each file has exactly one row and no row is dangling (script check).
- [x] 2.3 Review the diff and run the secret scan; verify zero findings and spot-check three transcripts manually.

## 3. Memory and agent guidance

- [x] 3.1 Add an **Agent history** section to `memory.md` (index link, refresh command, digest of key decisions drawn from the index); verify no transcript text is embedded and file size grows by under 10 KB.
- [x] 3.2 Add a dated change-log entry and bump **Last updated** in `memory.md`.
- [x] 3.3 Update `AGENTS.md` and `.cursor/rules/memory.mdc` to point to the index and the refresh command; verify both mention the path.

## 4. Retention

- [x] 4.1 With the user's confirmation, set `"cleanupPeriodDays": 36500` in `~/.claude/settings.json` preserving existing keys; verify JSON is valid and `agent-recall doctor` no longer warns.

## Workflow follow-up

- Run `openspec validate archive-agent-chat-history` and archive the change after review.
