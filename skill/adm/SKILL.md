---
name: adm
description: "Autonomous Delivery Mode (ADM): opt-in, manually invoked development methodology for one explicitly named task or milestone (/adm in Claude Code, $adm in Codex). Never use it unless the user invoked it explicitly."
disable-model-invocation: true
---
# ADM adapter v1.0.0 (shared by Claude Code and Codex)

The owner (the user) has explicitly invoked Autonomous Delivery Mode. This adapter only loads the methodology;
the specification governs and this file adds no rules of its own.

1. Read the specification in full before doing anything else. It is bundled in this skill's folder (the folder
   that contains this SKILL.md): `references/ADM-SPEC.md` (progress records: `references/ADM-RECORD-FORMAT.md`).
   If it can't be read, or its version is not 1.x, stop and tell the owner. Don't improvise ADM from memory.
2. The owner's request is the text that came with this invocation. If it is empty, ask which project and task
   ADM is for.
3. Start at spec section 3 (activation) and Stage S0. Selecting ADM is not authorization: no project changes
   until Gate A (spec section 4, S2). For `resume <task-id>`, follow spec section 9.3.
