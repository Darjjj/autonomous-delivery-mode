---
name: adm
description: "Autonomous Delivery Mode (ADM): opt-in, manually invoked development methodology for one explicitly named task or milestone (/adm in Claude Code, /adm:adm for the Claude Code plugin, $adm in Codex). Never use it unless the user invoked it explicitly."
disable-model-invocation: true
---
# ADM adapter v1.1.0 (shared by Claude Code and Codex)

The owner (the user) has explicitly invoked Autonomous Delivery Mode. This adapter only routes the invocation;
the specification governs. Its one routing rule is step 1. All paths are relative to this skill's folder (the
folder that contains this SKILL.md).

1. **Commands:** if the whole text that came with this invocation is exactly one of `help`, `status`, `doctor`,
   `examples`, `version`, `check-update`, `update` or `rollback` (ignoring case and surrounding spaces; `status`
   may add one task ID), read `references/ADM-COMMANDS.md` and follow it. Don't read the specification and don't
   activate ADM. Any other text, even text that starts with one of these words, is a task: go to step 2.
2. **Tasks:** read the specification in full before doing anything else: `references/ADM-SPEC.md` (progress
   records: `references/ADM-RECORD-FORMAT.md`). If it can't be read, or its version is not 1.x, stop and tell the
   owner. Don't improvise ADM from memory.
3. If the text is empty, ask which project and task ADM is for (and mention `/adm help`).
4. Start at spec section 3 (activation; its activation line comes first) and Stage S0. Selecting ADM is not
   authorization: no project changes until Gate A (spec section 4, S2). For `resume <task-id>`, follow spec
   section 9.3.
