# Edition notes: portable edition of ADM 1.0.0

ADM was first written and validated as a personal installation for one developer's machine. This repository is
the **portable edition**.
- **Methodology unchanged:** activation, lifecycle, authorization and gates, assurance, routing, records, resume
  protocol, reporting and prohibitions are the same as in the original specification 1.0.0.
- **Edited:** only wording that referred to the original author's own machine, tools or projects was made generic.
- **Version stays 1.0.0,** because no rule changed (see the spec's own versioning rules in section 12).

## Changes to the specification
| Section | Original (personal edition) | Portable edition |
|---|---|---|
| Frontmatter | Absolute file paths on the author's machine | `references/ADM-SPEC.md` in the installed skill folder; `edition: portable` |
| Frontmatter, `owner` | "the repository owner (the person who invoked ADM)" | "the person who invoked ADM (the user directing the agent)". Whoever invokes ADM is the owner for that task, whether or not they own the repository |
| Intro | Named the specific project ADM was derived from | "Distills lessons from a real multi-stage, agent-delivered project" |
| Intro | Stated independence from two specific personal tools | Depends on no external service, MCP server, orchestration tool or repository access |
| Modules | Example host: a specific personal orchestration tool | "A workflow profile in an orchestration tool" |
| 3 Excluded contexts | Never use ADM to develop one specific personal tool, unless the owner later authorizes it | Never use ADM in projects or contexts the owner excluded in their own instructions, unless later authorized. Same mechanism, now configurable |
| S1, 6.2 examples | Named the original project | "The project ADM is based on" |
| S7, 10 Reporting | The author's specific report publisher and its commands | The owner's existing reporting process if any, following its rules; otherwise the record's closeout and project documentation |
| 11 Prohibitions | Listed specific personal tools that must not be modified | Owner's global instructions, hooks, permissions, MCP or tool configuration, reporting infrastructure, and any system the owner excluded |
| 12 Change process | Paths and tool on the author's machine | Distribution source, `CHANGELOG.md`, the installer's `verify` |
| 9.1, record format | Windows-style paths (`\.adm\`) | `/.adm/` |

## Changes to the adapter (`SKILL.md`)
- It reads the specification from `references/` in its own folder instead of an absolute path.
- Its description says "unless the user invoked it explicitly" instead of "the owner".
- The manual-only flag (`disable-model-invocation: true`) and the Codex policy
  (`allow_implicit_invocation: false`) are unchanged.

## Not included
The original installation's machine-specific tooling (snapshots of the author's configuration), baselines,
backups, validation results, design notes about personal tools, and lessons that named private projects.
