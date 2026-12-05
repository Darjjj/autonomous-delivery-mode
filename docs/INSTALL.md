# Installing, updating and removing ADM

## Requirements
- **Claude Code** (CLI, desktop app or IDE extension) and/or **Codex** (CLI, app or IDE extension), installed
  and signed in. Run each provider once before installing, so that its configuration folder exists.
- **Windows:** Windows PowerShell 5.1 (built in) or PowerShell 7.
- **macOS / Linux:** `sh` and the standard tools (`find`, `sort`, and `sha256sum` or `shasum`).
- Nothing else: no Python, Node, MCP servers, network access or accounts other than your provider's.

## 1. Get the files
**Release ZIP (recommended).**
- In a browser: open the repository's **Releases** page
  (`https://github.com/Darjjj/autonomous-delivery-mode/releases`). Under **Assets**, download
  `autonomous-delivery-mode-v<version>.zip` and unzip it anywhere.
- With the GitHub CLI: `gh release download --repo Darjjj/autonomous-delivery-mode --pattern "*.zip"`.

  If the repository is private, you need read access to it: ask its owner for access, then sign in on github.com
  or with `gh auth login` before downloading.
- **Windows:** if PowerShell warns that the downloaded script is blocked, run
  `Get-ChildItem -Recurse | Unblock-File` in the unzipped folder once.

**Git:** `git clone https://github.com/Darjjj/autonomous-delivery-mode.git`, then
`git checkout v<version>` to use a release rather than the development branch.

## 2. Install
Open a terminal **in the unzipped folder**.

| | Windows (PowerShell) | macOS / Linux / Git Bash |
|---|---|---|
| Install for every provider found | `powershell -ExecutionPolicy Bypass -File .\install.ps1` | `sh install.sh` |
| Claude Code only | `... install.ps1 -Claude` | `sh install.sh --claude` |
| Codex only | `... install.ps1 -Codex` | `sh install.sh --codex` |
| Show what would happen | `... install.ps1 -DryRun` | `sh install.sh --dry-run` |
| Check the installation | `... install.ps1 verify` | `sh install.sh verify` |

`-ExecutionPolicy Bypass` applies to that one command only. It doesn't change your system's policy.

### Where it installs
| Provider | Folder | How you invoke it |
|---|---|---|
| Claude Code | `~/.claude/skills/adm` (or `$CLAUDE_CONFIG_DIR/skills/adm`) | `/adm <task>` |
| Codex | `~/.agents/skills/adm` (current Codex user-skills folder) | `$adm <task>` |
| Codex, older versions | `~/.codex/skills/adm` (or `$CODEX_HOME/skills/adm`), with `-CodexLegacy` / `--codex-legacy` | `$adm <task>` |

`~` is your home folder (`%USERPROFILE%` on Windows). The desktop apps and IDE extensions of both providers are
documented to read the same personal skills folders as their CLIs. This release was tested with the CLIs only
(see [VALIDATION.md](VALIDATION.md)).

### What the installer does and does not do
- **Creates:** the folder `adm` in each target skills folder, and a small marker file inside it
  (`adm/.adm-install`). The marker records the version and a checksum of every installed file. If the parent
  folders didn't exist (for example `~/.agents/skills`), it creates them and records that, so uninstalling removes
  them again when they are empty.
- **Never touches:** `CLAUDE.md`, `AGENTS.md`, `settings.json`, `config.toml`, permissions, hooks, MCP configuration,
  other skills, or ADM records in your projects. It makes no network connections and starts nothing in the
  background.
- **Refuses** if an `adm` skill that it did not install already exists there. That skill is left untouched. With
  `-Force` / `--force` it backs that folder up to `~/.adm-backups/<time>-<provider>/` first, then installs.

### Manual install (no script)
Copy the folder `skill/adm` to the locations in the table above, so that you end up with, for example,
`~/.claude/skills/adm/SKILL.md`. That's all ADM needs. Without the marker file, though, the scripts' `update` and
`uninstall` won't recognize that copy, and `verify` reports it as "not installed by this package". Remove a manual
copy by deleting the folder.

### Using a project-level copy instead
Both providers also read skills from inside a project:
- Claude Code: `<project>/.claude/skills/adm`;
- Codex: `<project>/.agents/skills/adm`.

You can copy `skill/adm` there to share ADM with a team through the repository. The installer only manages the
personal locations above.

## 3. First use
Start a **new** session; already-open sessions may not see new skills. Then type `/adm <task>` (Claude Code) or
`$adm <task>` (Codex). In Codex you can also pick it from `/skills`. See [USAGE.md](USAGE.md).

## Update
1. Get the new release (step 1).
2. Run `install.ps1 update` or `sh install.sh update` from the new folder.

| Installed copy | What `update` does |
|---|---|
| Unchanged since install, older version | Replaces it with the new version |
| Already the same version | Reports "up to date"; changes nothing |
| **You edited files in it** | **Refuses** and lists the changed files; changes nothing |
| Not installed by this package | Refuses; leaves it untouched |

To update over your own edits, keep a copy of them, then run `update -Force` / `update --force`. Your edited
folder is backed up to `~/.adm-backups/` before it is replaced.

ADM never checks for updates by itself. An installed copy keeps working indefinitely, with or without access to
this repository.

## Uninstall
Run `install.ps1 uninstall` or `sh install.sh uninstall` (`-Claude` / `-Codex` to remove one).
- It removes only folders that carry its marker, and any parent folders it created, if they're empty.
- If you edited the installed files, it refuses unless you add `-Force` / `--force`, which backs them up first.
- ADM progress records in your projects (`.adm/` folders) are never touched; delete them yourself if you want.
- **Without the scripts:** delete the `adm` folders listed under "Where it installs".
- Backups made with `-Force` stay in `~/.adm-backups/` until you delete them.

## Files in this repository
| Path | Purpose |
|---|---|
| `skill/adm/SKILL.md` | The skill entry point (manual-only for Claude Code: `disable-model-invocation: true`) |
| `skill/adm/agents/openai.yaml` | Codex metadata (manual-only for Codex: `allow_implicit_invocation: false`) |
| `skill/adm/references/` | The specification and progress record format, bundled with the skill |
| `install.ps1`, `install.sh` | Installers (install, update, verify, uninstall) |
| `VERSION` | Package version |
| `tests/` | Installer tests and the real-model test harness |
