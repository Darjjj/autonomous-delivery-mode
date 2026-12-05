# Proposed documentation text: the optional Claude Code plugin (1.1.0)

Owner decision (2026-12-05): ship the Claude Code plugin in 1.1.0 as an optional channel. Script installation stays
the primary, cross-provider method. The plugin's documented command is `/adm:adm`. Codex plugin distribution is
deferred. Evidence: the WS-E spike (`spike/PLUGIN-SPIKE.md` on the spike branch).

Labels in this file are notes for the orchestrator. Remove them when applying the text: [V] tested headless on
Claude Code 2.1.337; [A] not tested yet (see "Before release").

---

## docs/QUICKSTART.md (and README "Install"): replace step 1 with two install options

### Option A: install script (recommended; Claude Code and Codex)
Download the release, verify it, and run the installer (the v1.0.1 one-line commands). Then start a new session.

| Provider | Start a task | Commands |
|---|---|---|
| Claude Code | `/adm <task>` | `/adm help`, `/adm status`, ... |
| Codex | `$adm <task>` | `$adm help`, `$adm status`, ... |

### Option B: Claude Code plugin (Claude Code only)
In a Claude Code session:

```
/plugin marketplace add Darjjj/autonomous-delivery-mode
/plugin install adm@autonomous-delivery-mode
```

Restart Claude Code, then use the fully qualified command:

| Start a task | Commands |
|---|---|
| `/adm:adm <task>` | `/adm:adm help`, `/adm:adm status`, ... |

Use `/adm:adm` and not `/adm` with the plugin. A project that has its own `adm` skill or command
(`.claude/skills/adm`, `.claude/commands/adm.md`) silently takes over a bare `/adm`, and nothing tells you [V].
`/adm:adm` always reaches the plugin.

The same from a terminal: `claude plugin marketplace add Darjjj/autonomous-delivery-mode`, then
`claude plugin install adm@autonomous-delivery-mode` [V for a local path and a git URL; A for the GitHub shorthand].

There is no Codex plugin. In Codex, use Option A.

### Which should I pick?

| | Install script | Claude Code plugin |
|---|---|---|
| Providers | Claude Code and Codex | Claude Code only |
| Command | `/adm`, `$adm` | `/adm:adm` |
| Update | `/adm update` (asks first) or the installer | `/plugin` update commands, run by you |
| Rollback | `/adm rollback` or the installer | not available |
| Integrity check on update | SHA-256, plus attestation when `gh` is present | the provider's own |

Install one or the other for Claude Code, not both.

---

## docs/INSTALL.md: new section "Claude Code plugin: update and uninstall"

**Updating is always your decision.** ADM never updates itself, and the plugin follows the same rule:
- Leave the marketplace's auto-update **off**. It is off by default for marketplaces you add yourself [A]. If you
  turned it on, turn it off again in `/plugin` under Marketplaces [A]; the setting is
  `extraKnownMarketplaces.autonomous-delivery-mode.autoUpdate` in Claude Code's `settings.json`.
- To update, run in a session [A for the slash forms]:

  ```
  /plugin marketplace update autonomous-delivery-mode
  /plugin update adm@autonomous-delivery-mode
  ```

  or in a terminal: `claude plugin marketplace update autonomous-delivery-mode`, then
  `claude plugin update adm@autonomous-delivery-mode` [V]. Restart Claude Code to load the new version.
- `/adm:adm update` and `/adm:adm rollback` don't change a plugin copy. They print the commands above for you to
  run. There is no plugin rollback.

**Uninstall:**

```
/plugin uninstall adm@autonomous-delivery-mode
/plugin marketplace remove autonomous-delivery-mode
```

(terminal: `claude plugin uninstall ...`, `claude plugin marketplace remove ...` [V]). Claude Code may leave an
unused cache folder behind [V]; it isn't loaded. Your `.adm/` task records are never touched.

---

## docs/INSTALL.md or TROUBLESHOOTING.md: new section "One install per provider"

Keep one ADM install for each provider: the install script or the plugin, not both.

If both are installed in Claude Code [V]:
- `/adm` runs the script copy and `/adm:adm` runs the plugin copy;
- they update separately and can end up on different spec versions;
- `/adm doctor` and the installer's `verify` warn about it.

To switch from the script to the plugin: `install.ps1 uninstall -Claude` or `sh install.sh uninstall --claude`,
then install the plugin. To switch back: uninstall the plugin, then run the installer. Records in `.adm/` carry on
under either copy, since both hold the same specification.

---

## docs/LIMITATIONS.md: additions

- **A bare command can be taken over.** A project's own `adm` skill or command takes over a bare `/adm` when ADM
  is installed only as a plugin, and nothing tells you [V]. Use `/adm:adm`. With a script install, `/adm` stayed
  with ADM in the same test [V].
- **Codex ambiguity (also script installs).** If Codex sees a user-level `adm` skill and a project-level `adm`
  skill, `$adm` loads neither [V].
- **Plugin channel scope.** Tested headless on Claude Code 2.1.337 on Windows. The interactive screens,
  autocomplete, macOS and Linux, and installing from GitHub were not tested before release (see "Before release").
- **Manual-only for plugin skills** held in testing [V]. An open upstream report says the flag was once ignored for
  plugin skills; re-check on each release.

---

## Release process (CONTRIBUTING.md or the release checklist): new step

- **Bump the plugin version with every release.** `skill/.claude-plugin/plugin.json` `version` must equal
  `VERSION` (and the spec major must match). Claude Code applies an update only when the plugin version changes
  [V]. Without a bump, plugin users get no update, even though the files changed.
- Suggested `tests/release_check` assertion (WS-A owns it): `VERSION` == `plugin.json` version, and the
  marketplace entry declares no other version. `claude plugin tag` can also create the
  `adm--v<version>` tag after checking that `plugin.json` and the marketplace entry agree.
- Run `claude plugin validate --strict .` and `claude plugin validate --strict skill` in a throwaway
  `CLAUDE_CONFIG_DIR`; both must pass. The validator's only notes today: add a README install line, and an icon
  (only for submission to the plugin directory).
- Keep `.agents/plugins/marketplace.json` at `"installation": "NOT_AVAILABLE"` while Codex distribution is deferred.
  Codex also reads `.claude-plugin/` manifests, and this file is what stops `codex plugin add` [V]. Don't add
  `skill/.codex-plugin/`.

---

## Installer `verify` and `install`: detection spec for later (WS-A owns the installer)

Read files only: no network, no provider CLI. Report `WARN`, never `FAIL`. Never edit, disable or remove a plugin
install. These provider files are internals observed on Claude Code 2.1.337, not a stable interface; parse
defensively and treat parse errors as "could not check".

**Claude Code** (under the Claude base folder, `CLAUDE_CONFIG_DIR` or `~/.claude`):
1. `plugins/installed_plugins.json`: any key `adm@<marketplace>`. Read `installPath`, `version`, `scope`.
2. `settings.json`: `enabledPlugins["adm@<marketplace>"]`; report "installed but disabled" separately.
3. `settings.json`: `extraKnownMarketplaces.<marketplace>.autoUpdate: true` for the marketplace holding `adm`: warn
   that the plugin may update without asking, against ADM's update policy.
4. Never infer an install from `plugins/cache` alone; uninstalled copies stay there.
5. **Is it this ADM?** Treat it as ADM when `<installPath>/adm/references/ADM-SPEC.md` exists and names ADM;
   otherwise report "another plugin named adm" (it still competes for the bare name).

**Messages:**
- Script install present and a plugin found: `WARN ADM is also installed as a Claude Code plugin (adm@<mkt> v<x>;
  script copy v<y>). Keep one. /adm runs the script copy; /adm:adm runs the plugin copy.` `install` prints the
  same warning and removes neither.
- Plugin only: say "installed as a Claude Code plugin (v<x>)" instead of "not installed", and print the plugin
  update and uninstall commands.
- Optional: warn when the current folder has `.claude/skills/adm` or `.claude/commands/adm.md` (takes over a bare
  `/adm`). The in-agent `/adm doctor` already checks these.

**Codex:** no Codex plugin is shipped. Keep the existing check for `adm` in both `~/.agents/skills` and
`<codex home>/skills`. Optionally warn on a `[plugins."adm@<marketplace>"]` table in `config.toml` (a copy
installed from somewhere else).

**Out of reach:** project-scope plugin enablement, `--plugin-dir` sessions, and cloud-synced plugins.

---

## Before release: the one interactive check (owner or tester, throwaway profile)

In a real interactive Claude Code session with only the plugin installed (a throwaway `CLAUDE_CONFIG_DIR`, never
the main profile):
1. `/plugin marketplace add Darjjj/autonomous-delivery-mode` and `/plugin install adm@autonomous-delivery-mode`
   from the pushed repository work.
2. Typing `/adm` offers `/adm:adm` in autocomplete, and `/adm:adm help` prints help without activating ADM.
3. The `/plugin` screens show the marketplace with auto-update **off**, and the update and uninstall commands above
   work as documented.
4. The model can't start ADM on its own ("use adm to ..." doesn't load it).

Record the result in `docs/VALIDATION.md` with the Claude Code version.
