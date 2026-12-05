# skill-docs-draft (temporary)

Proposed documentation and changelog text for ADM 1.1.0, kept out of `docs/`, `README.md`, `CHANGELOG.md` and
`VERSION` while the v1.0.1 workstream changes those files. Apply after v1.0.1 lands, then delete this folder.

| File | Apply to |
|---|---|
| `CHANGELOG-1.1.0.md` | New top entry in `CHANGELOG.md` |
| `docs-additions.md` | The named sections of `docs/HOW-IT-WORKS.md`, `docs/USAGE.md`, `docs/LIMITATIONS.md`, `README.md` |
| `plugin-docs.md` | Claude Code plugin: Quick Start options, update and uninstall, coexistence, limitations, release step, installer `verify` detection spec (for WS-A), the pre-release interactive check |
| `SPEC-1.1-CHANGES.md` | Review aid only (register coverage, invariant check, open questions); not for the repository |

Also on release: set `VERSION` to `1.1.0`. The skill files and `skill/.claude-plugin/plugin.json` on this branch
already carry 1.1.0. Every later release must bump `plugin.json` together with `VERSION`, or plugin users get no
update.
