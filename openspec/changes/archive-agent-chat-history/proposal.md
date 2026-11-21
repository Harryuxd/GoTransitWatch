# Proposal

## Why

Project decisions and context live in chats with Claude Code, Codex and Cursor, but those transcripts sit outside the repo. Claude Code deletes transcripts after 30 days by default, and the only copy of most history is a local index on one machine. Agents starting fresh sessions (and collaborators) can't see why things were built the way they were. We want that history kept in the repo so it is durable and always available.

## What Changes

- Export every conversation for this project (Claude Code, Codex, Cursor; main chats plus subagents) via `agent-recall` into Markdown under `docs/agent-history/`, one file per conversation, grouped by provider.
- Add `docs/agent-history/INDEX.md`: a table of handle, provider, title, branch, date range, message count, and a one-line summary.
- Add a short **Agent history** section to `memory.md` that points to the index and lists the key decisions distilled from the chats. Full transcripts are NOT pasted into `memory.md`, which is already ~260 KB.
- Add a repeatable script (`scripts/export-agent-history.mjs`) that incrementally re-exports new or updated conversations, so records keep growing without manual work.
- Redact secrets (API keys, tokens, `.env` values, promo codes marked private) before anything is written.
- Set `"cleanupPeriodDays": 36500` in `~/.claude/settings.json` (user-level, with confirmation) so Claude transcripts stop expiring.
- Update `AGENTS.md` and the memory rule so agents know to consult the index and re-run the export at end of a session.

## Capabilities

### New Capabilities
- `agent-history-archive`: How agent conversations are exported, indexed, redacted, refreshed and referenced from `memory.md`.

### Modified Capabilities
<!-- None: no app behavior changes. -->

## Impact

- New files: `docs/agent-history/**`, `scripts/export-agent-history.mjs`, `openspec/specs/agent-history-archive/spec.md` (after archive).
- Edited: `memory.md` (new section + change log), `AGENTS.md`.
- Outside repo: `~/.claude/settings.json` (one key).
- No iOS app, backend, Free/Pro gating or localization impact.
- Risk: transcripts contain secrets and personal data; repo size growth (about 20k messages across 36 conversations for this project at last count); transcripts are only as complete as what each tool retained.
