---
spec: ADM progress record format
version: 1.0.0
applies_to_spec: ">=1.0.0 <2.0.0"
---
# ADM progress record format v1.0.0

A record is a plain Markdown file with YAML frontmatter, one per ADM task:
`<project root>/.adm/<task-id>.md`, with the task ID `adm-YYYYMMDD-<short-slug>`. It is portable: any agent or
person can read it without tools.

## Rules
- **Created at Gate A**, the moment the owner authorizes the plan. Nothing is written before that.
- **Updated** at every stage transition, decision, blocker, consequential operation and test run.
- **Not authorization:** it records what the owner approved and grants nothing. It is not a queue, trigger or
  approval token, and no program reads or acts on it.
- **No secrets:** never store credentials, tokens, keys, passwords, approval codes, or sensitive personal or
  network data. Refer to them by name only.
- **Resuming** needs an explicit new ADM invocation and the resume protocol (spec section 9.3). Finding a record
  on disk never activates ADM.
- **Unknown fields are ignored.** New optional fields are a MINOR format change.

## Template
Copy everything between the lines below into the new record and fill it in.

---8<---
---
adm_record_format: 1.0.0
adm_spec_version: 1.0.0          # the spec version that governs this task; doesn't change silently
task_id: adm-YYYYMMDD-slug
task: "One sentence: what is being delivered"
project:
  name: ""
  root: ""                       # absolute path at creation
  repository: ""                 # owner/name or remote URL, if any
  identity_check: ""             # a cheap, stable fact to confirm identity on resume (e.g. first commit id, package name)
status: ACTIVE                   # ACTIVE | BLOCKED | PAUSED | UNSUITABLE | CLOSED
stage: S2                        # S0..S7 (spec section 4)
created: YYYY-MM-DD
updated: YYYY-MM-DD
deployment: not-in-scope         # not-in-scope | pending | deployed | rolled-back
acceptance: pending              # pending | accepted | accepted-automated | not-accepted
---
<!-- ADM RECORD. This file is a log, not an authorization. It grants nothing and activates nothing.
     Resuming this task requires the owner to invoke ADM explicitly (/adm in Claude Code, $adm in Codex)
     and the resume checks in the ADM spec section 9.3. Never store secrets here. -->
# ADM record: <task>

## Authorization (Gate A)
- **Granted:** YYYY-MM-DD, by the owner, in <chat/session>. Owner's words: "<quote or close paraphrase>"
- **In scope:** <deliverables, stages>
- **Out of scope:** <explicit exclusions>
- **Security boundaries:** <what may and may not be touched>
- **Mandatory gates (still require the owner):** <list, or "none identified">
- **Delegated decisions:** <routine choices the agent makes alone>
- **Deployment authorized:** yes/no, with conditions
- **Acceptance:** <manual session / automated criteria authorized by the owner>

## Acceptance criteria
| # | Criterion | Verification | Status |
|---|---|---|---|

## Stages
| Stage | Description | Status | Evidence |
|---|---|---|---|

## Decision log
- YYYY-MM-DD <decision> (delegated | owner) - reason

## Operation journal
<!-- Write STARTED before a consequential or non-idempotent operation; update it to DONE or FAILED afterwards.
     A STARTED line with no outcome is UNCERTAIN: inspect the real state before retrying. -->
| Time | Operation | How to check | Status | Evidence |
|---|---|---|---|---|

## Evidence
<!-- Labels: [V] automated/inspected, [C] compatibility/simulation, [D] device/owner verified, [A] assumption,
     NOT VERIFIED -->

## Blockers and owner decisions
| # | Blocker or decision | Since | Status |
|---|---|---|---|

## Risks and deferred work

## Closeout
- Docs: / Report: / Backups and rollback: / Final acceptance status:
---8<---
