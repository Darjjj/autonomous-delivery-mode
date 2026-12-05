# Installing, updating and removing ADM

## Requirements
- **Claude Code** (CLI, desktop app or IDE extension) and/or **Codex** (CLI, app or IDE extension), installed
  and signed in. Run each provider once before installing, so that its configuration folder exists.
- **Windows:** Windows PowerShell 5.1 (built in) or PowerShell 7.
- **macOS / Linux:** `sh` and the standard tools (`find`, `sort`, `tar`, and `sha256sum` or `shasum`). `curl` is
  needed only for `check-update` and `update --from-release`.
- Nothing else: no Python, Node, MCP servers or accounts other than your provider's. The GitHub CLI (`gh`) is
  optional; when present, updates also verify the release's build attestation.

## 1. Get the files
**One command (recommended):** the README's [Quick start](../README.md#quick-start) downloads the release archive and
`SHA256SUMS`, stops on a checksum mismatch, and runs the installer from the downloaded folder. It never pipes a
script into a shell.

**By hand:**
- Open the [latest release](https://github.com/Darjjj/autonomous-delivery-mode/releases/latest). Under **Assets**,
  download `autonomous-delivery-mode-v<version>.zip` (Windows) or `.tar.gz` (macOS/Linux) and `SHA256SUMS`.
- Check the archive:
  - Windows: `(Get-FileHash .\autonomous-delivery-mode-v<version>.zip -Algorithm SHA256).Hash` must match the line
    for that file in `SHA256SUMS` (case doesn't matter).
  - macOS / Linux: `sha256sum -c --ignore-missing SHA256SUMS` (or `shasum -a 256 -c SHA256SUMS`, which also lists
    the archive you didn't download as missing).
  - Optional, with the GitHub CLI: `gh attestation verify autonomous-delivery-mode-v<version>.zip --repo
    Darjjj/autonomous-delivery-mode` proves the file was built by this repository's release workflow (from v1.0.1).
- Unzip it anywhere.
- With the GitHub CLI instead: `gh release download --repo Darjjj/autonomous-delivery-mode` downloads all assets.
- **Windows:** if PowerShell warns that the downloaded script is blocked, run
  `Get-ChildItem -Recurse | Unblock-File` in the unzipped folder once.

**Git:** `git clone --branch v<version> https://github.com/Darjjj/autonomous-delivery-mode.git` checks out a release.
The default branch can contain unreleased work.

## 2. Install
Open a terminal **in the unzipped folder**. In the table, `...` stands for
`powershell -ExecutionPolicy Bypass -File .\install.ps1`.

| | Windows (PowerShell) | macOS / Linux / Git Bash |
|---|---|---|
| Install for every provider found | `powershell -ExecutionPolicy Bypass -File .\install.ps1` | `sh install.sh` |
| Claude Code only | `... -Claude` | `sh install.sh --claude` |
| Codex only | `... -Codex` | `sh install.sh --codex` |
| Show what would happen | `... -DryRun` | `sh install.sh --dry-run` |
| Check the installation | `... verify` (or `doctor` for hints) | `sh install.sh verify` (or `doctor`) |
| All options | `... -Help` | `sh install.sh --help` |

`-ExecutionPolicy Bypass` applies to that one command only. It doesn't change your system's policy.

The installer first prints what it found for each provider and why (configuration folder, command on `PATH`), and
which providers it will and won't install for. It ends with a one-line result per provider and what to do next.

### Where it installs
| Provider | Folder | How you invoke it |
|---|---|---|
| Claude Code | `~/.claude/skills/adm` (or `$CLAUDE_CONFIG_DIR/skills/adm`) | `/adm <task>` |
| Codex | `~/.agents/skills/adm` (current Codex user-skills folder) | `$adm <task>` |
| Codex, older versions | `~/.codex/skills/adm` (or `$CODEX_HOME/skills/adm`), with `-CodexLegacy` / `--codex-legacy` | `$adm <task>` |

`~` is your home folder (`%USERPROFILE%` on Windows). The desktop apps and IDE extensions of both providers are
documented to read the same personal skills folders as their CLIs. Releases were tested with the CLIs only (see
[VALIDATION.md](VALIDATION.md)).

### What the installer does and does not do
- **Creates:** the folder `adm` in each target skills folder, and a small marker file inside it
  (`adm/.adm-install`). The marker records the version and a checksum of every installed file. If the parent
  folders didn't exist (for example `~/.agents/skills`), it creates them and records that, so uninstalling removes
  them again when they are empty.
- **Keeps backups in** `~/.adm-backups`: the previous version after each update (the newest two intact copies per
  provider, for `rollback`), and any copy it replaced with `-Force` / `--force` (never deleted automatically).
  Backups hold the regular files; a link you added inside the skill folder counts as a local change and is not
  copied (what it points to lies outside the folder and is never touched).
- **Never touches:** `CLAUDE.md`, `AGENTS.md`, `settings.json`, `config.toml`, permissions, hooks, MCP configuration,
  other skills, or ADM records in your projects. It starts nothing in the background. Only `check-update` and
  `update --from-release` use the network.
- **Refuses** if an `adm` skill that it did not install already exists there. That skill is left untouched. With
  `-Force` / `--force` it backs that folder up to `~/.adm-backups/<time>-<provider>/` first, then installs.
- **Refuses** if the `adm` folder is a symbolic link or junction: it never writes or deletes through links.
- **Swaps with recovery:** the new copy is prepared and checked next to the skills folder (for example
  `~/.claude/.adm-staging-<time>`, which no provider scans), then swapped in with two renames on the same file
  system: the installed folder is moved aside, then the new copy is moved into its place. If the second rename fails,
  the first is undone. If the process is killed between the two, the skill folder is briefly missing; the next run
  (or `rollback`) puts the previous copy back. A lock folder (`.adm-lock-<provider>`) keeps two runs apart.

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
Start a **new** session; already-open sessions don't see new skills. Then type `/adm <task>` (Claude Code) or
`$adm <task>` (Codex). In Codex you can also pick it from `/skills`. See [QUICKSTART.md](QUICKSTART.md).

## Update
Updates are always your decision: ADM never updates itself or checks in the background.

**From inside the agent (v1.1.0 and later):** `/adm check-update` shows what's available; `/adm update` shows the
same summary, warns about open task records, asks for your approval, and then runs the resident updater. `/adm
rollback` works the same way. The agent never moves files itself, and it prints the terminal command when it can't
run the updater (sandbox, no network, denied permission).

**The resident updater** is installed with the skill: `tools/adm-update.sh` (macOS, Linux, Git Bash) and
`tools/adm-update.ps1` (Windows) in each installed `adm` folder. It is the same program as the installer, covered by
the install marker like every other skill file. Actions: `version` (offline), `check-update`, `update` (the latest
release; `--from-zip FILE` for an archive you downloaded), `rollback` (`--dry-run` shows what it would restore),
`verify` and `doctor`. It updates every installed copy (Claude Code and Codex), whichever copy you run it from.

| You want to | Windows | macOS / Linux |
|---|---|---|
| Installed versions | `powershell -ExecutionPolicy Bypass -File $HOME\.claude\skills\adm\tools\adm-update.ps1 version` | `sh ~/.claude/skills/adm/tools/adm-update.sh version` |
| Update to the latest release | `... adm-update.ps1 update` | `sh ~/.claude/skills/adm/tools/adm-update.sh update` |
| Undo the last update | `... adm-update.ps1 rollback` | `sh ~/.claude/skills/adm/tools/adm-update.sh rollback` |

The updater can replace its own folder: the shell version runs from a temporary copy of itself, and the swap is the
same pair of renames with recovery. If anything fails before the swap, the previous folder (with its updater) stays
in place. The previous version is
kept in `~/.adm-backups/previous/`, together with its updater, so `rollback` keeps working even if an update was
interrupted ([TROUBLESHOOTING.md](TROUBLESHOOTING.md#the-resident-updater-is-missing-after-an-interrupted-update)).

**From a release folder** (any extracted v1.0.1 or later release; this is also how v1.0.0 copies migrate):

| You want to | Windows (`...` = `powershell -ExecutionPolicy Bypass -File .\install.ps1`) | macOS / Linux |
|---|---|---|
| See whether a newer release exists (changes nothing) | `... check-update` | `sh install.sh check-update` |
| Update every installed copy to the latest release | `... update -FromRelease` | `sh install.sh update --from-release` |
| Update from an archive you downloaded (offline) | `... update -FromZip <file.zip>` | `sh install.sh update --from-zip <file.tar.gz>` |
| Update from this folder's own version | `... update` | `sh install.sh update` |
| Undo the last update | `... rollback` | `sh install.sh rollback` |

The README also has a [one-command update](../README.md#update-roll-back-remove) that downloads, checks and runs the
new release's installer, which is also the way to migrate from v1.0.0.

**How `update --from-release` works:**
1. **Source:** the latest stable release (not a draft or pre-release) of `Darjjj/autonomous-delivery-mode`. The
   address is fixed in the installer; environment variables and project files can't change it.
2. **Integrity:** the archive is downloaded over HTTPS and checked against the release's `SHA256SUMS`. If the
   GitHub CLI is installed and can query GitHub (signed in), the archive must also have a GitHub build attestation
   from this repository that verifies: a failed verification aborts the update, and so does a missing attestation
   for a release from v1.0.1 on (releases are built and attested in CI since then), because that means the file
   isn't the official build. If `gh` isn't installed or can't query GitHub, or the release predates attestations,
   the output says so plainly. The summary lists exactly which checks ran.
3. **Data only:** the archive is unpacked into a temporary folder, and only its `skill/adm` folder is used. The
   release's own scripts are never run. Archives with unsafe paths, links or other special entries are refused
   before anything is unpacked.
4. **Validation:** the new skill must carry both manual-only flags and a specification version, and the archive's
   version must match the release.
5. **Swap:** for each installed copy (Claude Code and Codex, each on its own), the previous version is backed up,
   the new one is staged next to the skills folder and swapped in. If one provider fails, only that provider is
   restored; the summary reports each provider.
6. **What changed:** the summary shows the release's changelog entries since your version.

| Installed copy | What `update` does |
|---|---|
| Unchanged since install, older version | Replaces it; keeps the previous version for `rollback` |
| Already the same version | Reports "up to date"; changes nothing |
| **You edited files in it** | **Refuses** and lists the changed files; changes nothing |
| Not installed by this package, or a link | Refuses; leaves it untouched |
| A new **major** version is available | Refuses unless you add `-AllowMajor` / `--allow-major`; shows the compatibility notes first |

To update over your own edits, keep a copy of them, then add `-Force` / `--force`. Your edited folder is backed up
to `~/.adm-backups/` before it is replaced.

**After updating, start a new session.** Sessions that are already open keep the version they loaded. Progress
records stay valid within the same major version.

**Network problems:** if GitHub can't be reached (offline, proxy, firewall) or the API's rate limit is hit (about 60
checks an hour without signing in), nothing changes and the installer prints the offline path: download the
archive and `SHA256SUMS` on any connection, put them in one folder, and run `update --from-zip` (or pass
`--sha256 <hash>` / `-Sha256 <hash>` instead of the `SHA256SUMS` file).

ADM never checks for updates by itself. An installed copy keeps working indefinitely, with or without access to
this repository.

## Claude Code plugin
The plugin is an optional channel for Claude Code; the install script stays the primary, cross-provider method.

**Install:** in a Claude Code session, `/plugin marketplace add Darjjj/autonomous-delivery-mode#v1.1.0`, then
`/plugin install adm@autonomous-delivery-mode`, and restart Claude Code. In a terminal:
`claude plugin marketplace add Darjjj/autonomous-delivery-mode#v1.1.0`, then
`claude plugin install adm@autonomous-delivery-mode`. Use **`/adm:adm`**: a project with its own `adm` skill or command
takes over a bare `/adm` without telling you.

**What the plugin channel checks, and doesn't:** Claude Code installs the plugin straight from this git repository.
It verifies no SHA-256 and no build attestation (the install script does both). Without a `#<tag>` suffix the
marketplace follows the default branch, which can contain unreleased work. Pin it to a release tag:
- when adding: `Darjjj/autonomous-delivery-mode#v1.1.0` (Claude Code's documented `owner/repo#ref` form);
- or in Claude Code's `settings.json`: `"extraKnownMarketplaces": {"autonomous-delivery-mode": {"source":
  {"source": "github", "repo": "Darjjj/autonomous-delivery-mode", "ref": "v1.1.0"}}}`.

To move a pinned install to a newer release, change the tag in that `ref` setting, then run the update commands
below [A: the pinned flow follows Claude Code's documentation and was not tested for this release].

**Updating is always your decision:**
- Leave the marketplace's auto-update **off** (it is off by default for marketplaces you add yourself). If you turned
  it on, turn it off again in `/plugin` under Marketplaces; the setting is
  `extraKnownMarketplaces.autonomous-delivery-mode.autoUpdate` in Claude Code's `settings.json`. The installer's
  `verify` warns when it is on.
- To update, run `/plugin marketplace update autonomous-delivery-mode`, then `/plugin update adm@autonomous-delivery-mode`
  (terminal: `claude plugin marketplace update autonomous-delivery-mode`, then
  `claude plugin update adm@autonomous-delivery-mode`). Restart Claude Code to load the new version.
- `/adm:adm update` and `/adm:adm rollback` don't change a plugin copy; they print the commands above. There is no
  plugin rollback.

**Uninstall:** `/plugin uninstall adm@autonomous-delivery-mode`, then `/plugin marketplace remove autonomous-delivery-mode`
(terminal: `claude plugin uninstall ...`, `claude plugin marketplace remove ...`). Claude Code may leave an unused
cache folder behind; it isn't loaded. Your `.adm/` task records are never touched.

**One install per provider:** keep either the script copy or the plugin for Claude Code, not both
([TROUBLESHOOTING.md](TROUBLESHOOTING.md#one-install-per-provider)). The installer reads Claude Code's plugin files to
warn about this, and never edits, disables or removes a plugin install.

## Rollback
`rollback` restores, per provider, the previous version kept by the last update, through the same staged swap, and
rewrites the marker. The version it replaces is kept in turn, so running `rollback` again returns to it. Backups
are in `~/.adm-backups/previous/<provider>/`; the newest two are kept.

## Uninstall
Run `install.ps1 uninstall` or `sh install.sh uninstall` (`-Claude` / `-Codex` to remove one).
- It removes only folders that carry its marker, and any parent folders it created, if they're empty.
- If you edited the installed files, it refuses unless you add `-Force` / `--force`, which backs them up first.
- ADM progress records in your projects (`.adm/` folders) are never touched; delete them yourself if you want.
- **Without the scripts:** delete the `adm` folders listed under "Where it installs".
- Backups stay in `~/.adm-backups/` until you delete them.

## Files in this repository
| Path | Purpose |
|---|---|
| `skill/adm/SKILL.md` | The skill entry point (manual-only for Claude Code: `disable-model-invocation: true`) |
| `skill/adm/agents/openai.yaml` | Codex metadata (manual-only for Codex: `allow_implicit_invocation: false`) |
| `skill/adm/references/` | The specification and progress record format, bundled with the skill |
| `skill/adm/references/ADM-COMMANDS.md` | The read-only commands and the update commands (`/adm help`, `status`, ...) |
| `skill/adm/tools/adm-update.sh`, `adm-update.ps1` | The installer and resident updater (installed with the skill) |
| `install.ps1`, `install.sh` | Run the updater for the release folder they sit in (install, update, uninstall, ...) |
| `skill/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` | The optional Claude Code plugin and its marketplace |
| `.agents/plugins/marketplace.json` | Marks Codex plugin distribution as not available |
| `VERSION` | Package version |
| `tests/` | Installer tests, the release check, and the real-model test harness |
