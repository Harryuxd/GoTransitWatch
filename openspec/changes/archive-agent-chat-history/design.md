# Design

## Context

See proposal.md. `agent-recall` indexes Claude Code (19 project conversations), Cursor (12) and Codex (5) locally (about 20k messages; OpenCode has none). It exposes `read <handle> --out DIR` which writes a full Markdown transcript including subagents. Observed: `--project` matches only the project name, so worktree chats (e.g. `jolly-lovelace-adbcce`) need filtering by `cwd` containing `Go Transit-Tracker`. `memory.md` is already ~260 KB and read at the start of every prompt. `.cursor/` and `.agents/` are gitignored; `docs/` is tracked.

## Goals / Non-Goals

**Goals:**
- Complete, durable, searchable in-repo transcripts with an index.
- Cheap for agents: `memory.md` stays small and links out.
- One-command repeatable refresh.

**Non-Goals:**
- Pasting transcripts into `memory.md`.
- Summarizing with an LLM on every run (summaries are written once per new conversation, by the agent at apply time).
- Chats from other projects or from OpenCode (no data).

## Decisions

1. **Transcripts in `docs/agent-history/`, not `memory.md`.** Alternatives: append to `memory.md` (rejected: would grow from 260 KB to several MB and slow every prompt); a separate git branch (rejected: invisible to agents). `memory.md` gets a short section: index link, decisions digest, refresh command.
2. **Export script wraps `recall.mjs`.** `scripts/export-agent-history.mjs` calls `recent --json` (limit 500), filters by `cwd`, then `read --out`. Alternative: reimplement parsers per tool (rejected: duplicated, brittle). Depends on the skill path `~/.claude/skills/agent-recall`; the script fails with a clear message if missing.
3. **Incremental via manifest.** `docs/agent-history/.manifest.json` maps session id to `updated` timestamp and message count. Only changed ids are re-exported; files are never deleted (survives tools purging transcripts).
4. **File naming:** `<provider>/<YYYY-MM-DD>-<handle>-<title-slug>.md`. Handle is stable per agent-recall; id kept in front matter.
5. **Redaction pass before write.** Regexes for common key shapes (`sk-`, `AIza`, `AKIA`, `ghp_`, JWTs, `-----BEGIN ... PRIVATE KEY-----`, `KEY=`/`TOKEN=`/`SECRET=` assignments) plus literal values taken from `.env*` and `Config/LocalSecrets.xcconfig` at run time (values never stored). Then a verification scan fails the run on any hit. Tool output excerpts are excluded by default (no `--outputs`) to reduce leakage and size.
6. **Index summaries:** script writes title/metadata; a one-line summary is taken from the conversation's first user message by default and may be hand-improved. The summary is preserved across reruns via the manifest.
7. **Retention setting** `cleanupPeriodDays: 36500` is changed in `~/.claude/settings.json` only after explicit user confirmation.
8. **Doc hooks:** `AGENTS.md` and `.cursor/rules/memory.mdc` get a line to consult the index when historical rationale is needed and run the export at session end.

## Risks / Trade-offs

- Secrets or personal data in transcripts → redaction + verification scan + review of the first diff before commit; consider a private repo reminder.
- Repo bloat (tens of MB) → exclude tool outputs, keep Markdown only, split by provider; revisit Git LFS if over ~50 MB.
- Claude transcripts older than 30 days are already gone → only what exists now is recoverable; the retention setting prevents further loss.
- Skill/script dependency on local machine → script documented, fails loudly.
- Cursor chats carry the largest volume (about 60k messages across all projects) → project filter keeps scope to this repo.

## Open Questions

- Whether to also commit the manifest or gitignore it (default: commit).
