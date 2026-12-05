# Quick start: your first ADM task in five minutes

You need Claude Code and/or Codex installed, signed in, and started once (so its configuration folder exists).
That setup isn't counted in the five minutes.

## Step 1: install
There are two ways. Pick one per provider.

| | Install script (recommended) | Claude Code plugin |
|---|---|---|
| Providers | Claude Code and Codex | Claude Code only |
| Command | `/adm` (Claude Code), `$adm` (Codex) | `/adm:adm` |
| Update | `/adm update` (asks first) or the resident updater in a terminal | the `/plugin` update commands, run by you |
| Rollback | `/adm rollback` or the resident updater | not available |
| Integrity check | SHA-256, plus the GitHub attestation when `gh` is present | none: installed straight from git (pin a release tag) |

**Plugin:** in a Claude Code session run `/plugin marketplace add Darjjj/autonomous-delivery-mode#v1.1.0` (pinned to
the release tag; without `#v1.1.0` you get the default branch), then `/plugin install adm@autonomous-delivery-mode`,
restart Claude Code, and continue with step 2 using `/adm:adm`
wherever this guide says `/adm`. Use `/adm:adm` and not `/adm` with the plugin: a project that has its own `adm`
skill or command silently takes over a bare `/adm`.

**Install script:** paste the install command for your system from the [README](../README.md#quick-start) into a
terminal. It:
1. downloads the release archive and its `SHA256SUMS` file from this repository's release page;
2. stops with `CHECKSUM MISMATCH` (Windows) or `FAILED` (macOS/Linux) if the archive doesn't match, and installs
   nothing;
3. runs the installer from the downloaded folder.

The installer prints what it found, for example:
```
Looking for Claude Code and Codex:
  Claude Code: /home/you/.claude exists; 'claude' command on PATH
  Codex:       not found (no /home/you/.codex or /home/you/.agents folder, no 'codex' command)
  -> not installing for Codex (add --codex to install anyway)
installed claude: /home/you/.claude/skills/adm (v1.1.0)

Result:
  claude: installed v1.1.0
Done. Start a NEW session, then type:  /adm <your task>  (Claude Code)  or  $adm <your task>  (Codex).
```
If something looks wrong, run the installer's `doctor` action
([TROUBLESHOOTING.md](TROUBLESHOOTING.md)).

## Step 2: start a new session
Open your project and start a **new** Claude Code or Codex session. A session that was already running doesn't see
a newly installed skill.

## Step 3: give ADM one small, checkable task
Type `/adm` (Claude Code), `$adm` (Codex) or `/adm:adm` (Claude Code plugin), then the task. Not sure? Type
`/adm help` or `/adm examples` first: these commands only print information and don't start ADM. Good first tasks are
small and easy to verify:

| Size | Example |
|---|---|
| Small (recommended first) | `/adm add a --version flag that prints the version from package.json, with a test` |
| Small | `/adm fix the failing test in tests/test_dates.py; don't change the test's expectations` |
| Medium | `/adm add CSV export to the reports page, with tests and a short README section` |
| Medium | `/adm add input validation to the signup form; reject empty and over-long names; add tests` |

What happens next:
1. **Read-only checks.** The agent reads the bundled specification and looks at your project without changing it.
2. **One plan.** It replies with the scope, stages with acceptance criteria, the test plan and numbered decisions,
   each with a recommendation.
3. **Your approval.** Reply "approved as recommended", or change any decision ("approved, but use semicolons in
   decision 2"). Nothing in your project changes before this.
4. **Delivery.** It implements, tests and documents the work, and stops only for things it may not decide alone
   (credentials, gated or risky steps, scope changes).
5. **Closeout.** It reports what it verified and how, and what it didn't verify.

The progress record is in `.adm/<task-id>.md` in your project. If the session ends early, start a new one and type
`/adm resume <task-id>` (Claude Code) or `$adm resume <task-id>` (Codex).

## When not to use it
Use ordinary prompting for quick questions, exploration, undecided architecture, or work you want to review step by
step. The README has a [short decision table](../README.md#when-to-use-adm-and-when-ordinary-prompting-is-better).

## Next
- More examples: [USAGE.md](USAGE.md)
- What ADM can't guarantee: [LIMITATIONS.md](LIMITATIONS.md)
- Updating later: `/adm check-update`, then `/adm update` (it asks before changing anything), or the resident
  updater in a terminal ([INSTALL.md](INSTALL.md#update)). Start a new session after updating.
