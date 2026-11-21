# Spec Delta

## Purpose

Keeps a durable, in-repo record of AI agent conversations (Claude Code, Codex, Cursor) so project context survives tool retention limits and is discoverable by future agents and collaborators.

## ADDED Requirements

### Requirement: Conversations are exported to the repo
The system SHALL export every Claude Code, Codex and Cursor conversation belonging to this project, including subagent threads, as Markdown files under `docs/agent-history/<provider>/`.

#### Scenario: Initial export
- **WHEN** the export is run for the first time
- **THEN** one Markdown file exists per project conversation, named with date, handle and title slug

#### Scenario: Worktree conversations included
- **WHEN** a conversation's working directory is a worktree inside the project folder
- **THEN** it is exported along with main-folder conversations

### Requirement: Index of all conversations
The system SHALL maintain `docs/agent-history/INDEX.md` listing each exported conversation with provider, handle, title, branch, date range, message count, and a one-line summary.

#### Scenario: Index matches files
- **WHEN** the export completes
- **THEN** every exported file has exactly one index row and no row points to a missing file

### Requirement: Incremental refresh
The system SHALL re-run safely, adding new conversations and updating changed ones without duplicating or deleting existing records.

#### Scenario: Rerun with no changes
- **WHEN** the export is run again and nothing changed
- **THEN** no files change

#### Scenario: Conversation grew
- **WHEN** an exported conversation has new messages
- **THEN** its file and index row are updated in place

#### Scenario: Source transcript deleted
- **WHEN** a tool has deleted its original transcript
- **THEN** the previously exported file is kept

### Requirement: Secrets are redacted
The system MUST redact API keys, tokens, passwords, private keys and values from `.env*` or `LocalSecrets.xcconfig` before writing any transcript.

#### Scenario: Secret in transcript
- **WHEN** a conversation contains a string matching a secret pattern
- **THEN** the exported file contains a `[REDACTED]` marker instead

#### Scenario: Scan before commit
- **WHEN** the export finishes
- **THEN** a secret scan over `docs/agent-history/` reports zero findings, otherwise the run fails

### Requirement: Memory references history
`memory.md` SHALL contain an Agent history section linking to the index and summarizing key decisions, and MUST NOT embed full transcripts.

#### Scenario: Agent starts a session
- **WHEN** an agent reads `memory.md`
- **THEN** it finds the path to the index and the distilled decisions

### Requirement: Claude transcripts stop expiring
The system SHALL recommend, and apply with the user's confirmation, a Claude Code retention setting that prevents deletion of transcripts after 30 days.

#### Scenario: User declines
- **WHEN** the user does not confirm the settings change
- **THEN** no file outside the repo is modified
