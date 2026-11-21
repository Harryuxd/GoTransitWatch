# Agent history

Archived Claude Code, Codex and Cursor conversations for this repo. See `INDEX.md`.

Refresh (incremental, never deletes, redacts secrets, fails on any scan finding):

```bash
node scripts/export-agent-history.mjs            # export new/changed chats
node scripts/export-agent-history.mjs --dry-run  # list what would export
node scripts/export-agent-history.mjs --scan-only
```

Requires the `agent-recall` skill. Edit only the Summary column in `INDEX.md` via `.manifest.json`; the rest is generated.
