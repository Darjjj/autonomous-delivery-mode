## 1.1.0 (unreleased draft)

Spec 1.1.0, record format 1.1.0, adapter 1.1.0, new commands reference. Records and Gate A authorizations from
1.0.0 stay valid: a 1.0.0 task can be resumed under 1.1.0, and the switch is noted in its decision log.

### Added
- **Optional Claude Code plugin:** `/plugin marketplace add Darjjj/autonomous-delivery-mode`, then
  `/plugin install adm@autonomous-delivery-mode`; the command is `/adm:adm`. The install script stays the primary,
  cross-provider method. Plugin updates are run by the user only; ADM's own `update` and `rollback` don't touch a
  plugin copy. No Codex plugin yet (`.agents/plugins/marketplace.json` marks it not available).
- **Commands:** `/adm help`, `status`, `doctor`, `examples`, `version` (read-only), `check-update` (read-only,
  network) and `update`, `rollback` (run only the resident updater, after explicit approval; a second
  confirmation for a major version). A command is an exact single word; anything else is a task. Commands never
  activate ADM, resume a task or write a record. They live in `references/ADM-COMMANDS.md`, so they don't load the
  full spec.
- **Visibility:** one activation line, and one indicator line per stage transition, blocker, gate and closeout. No
  percentages or time estimates.
- **Recovery:** the agent re-reads the record's authorization and standing rules after compaction and at every
  stage transition, and checkpoints the record at stage boundaries. Resume identifies the project by repository
  and `identity_check`, so a record survives a move to another worktree or clone.
- **Concurrency detection:** feasibility lists other open records, a dirty working tree and shared resources, and
  recommends a separate worktree when tasks could collide. Task IDs are checked for uniqueness. One writer per
  record.
- **Record format 1.1.0:** `updated` with a time, `session`, `awaiting`, `next_stage`, `record_policy`, a Baseline
  section, an Amendments list and four standing rules in the header. All optional for 1.0.0 records.

### Changed (all tightening)
- Project instructions and any text read from files can only restrict; an instruction that would permit or
  require an action takes effect only as approved at Gate A.
- Approval in chat doesn't waive a written rule unless the rule allows it.
- A plan pre-authorized in the invocation gets a short Gate A confirmation before the first write.
- "Read-only" before Gate A is defined. "Reversible", "routine" and "material" are defined.
- The owner's uncommitted work is protected: a baseline is recorded at Gate A, and `reset --hard`, `clean`,
  `checkout --`, stash drops and force pushes are named as destructive.
- Acceptance: every criterion is re-verified against the final state; acceptance is explicit; acceptance on
  agent-written tests needs fail-first evidence and is labeled as such. Closeout may finish with acceptance
  pending.
- [V] evidence must carry the command and an observable result, or exactly what was inspected.
- Records stay local by default (`.adm/` in git's `info/exclude`), chosen explicitly at Gate A.
- Versioning: tightening clarifications are MINOR; any change that breaks resumability of same-major records or
  the validity of their Gate A authorization is MAJOR and needs explicit migration approval. Within a major
  version, the installed spec governs.

### Removed
- The module table and the "future host" and "owner-approved host mechanism" phrases from the runtime spec (the
  module overview moves to `docs/HOW-IT-WORKS.md`). The spec change process moves to the same page.
