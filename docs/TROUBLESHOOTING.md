# Troubleshooting

Start with `install.ps1 doctor` (Windows) or `sh install.sh doctor` (macOS/Linux). `doctor` is `verify` plus
hints about your environment. It checks:
- that each installed copy is complete and carries the manual-only flags;
- whether it has local edits, and which version and specification it has;
- whether it matches the package you're running from;
- whether a competing `adm` definition exists elsewhere;
- whether an interrupted update left something behind, and whether a previous version is kept for `rollback`;
- whether Claude Code and Codex have different versions.

It also reminds you of the Codex-on-Windows sandbox note, the permission-mode note, and that open sessions keep the
version they loaded.

## `/adm` is not recognized in Claude Code
- **New session:** start one. Sessions that were already open may not see newly added skills.
- **Check the folder:** `~/.claude/skills/adm/SKILL.md` must exist (`%USERPROFILE%\.claude\skills\adm\SKILL.md` on
  Windows).
- **Custom config folder:** if you set `CLAUDE_CONFIG_DIR`, install with that variable set too. The installer then
  uses `$CLAUDE_CONFIG_DIR/skills/adm`.
- **Personal skills off:** if your organization's managed settings restrict personal skills, use a project-level
  copy instead (see [INSTALL.md](INSTALL.md)).
- **Name clash:** if another skill or command named `adm` exists, `verify` warns about it. Claude Code gives
  personal skills priority over project skills with the same name.

## `$adm` is not listed in Codex
- **New session:** start one, then type `$` or open `/skills` to see the list.
- **Older Codex versions** read only `~/.codex/skills`. Reinstall with `-CodexLegacy` / `--codex-legacy`, and
  uninstall the other copy so Codex doesn't list two.
- **Custom Codex home:** if you set `CODEX_HOME`, legacy installs go to `$CODEX_HOME/skills/adm`.
- **Disabled skill:** check that it isn't disabled in your Codex configuration (`skills.config` in `config.toml`).

## The agent says it can't read the specification
The bundled specification is `references/ADM-SPEC.md` inside the installed skill folder. ADM is designed to stop
rather than improvise when it can't read it.
- **Incomplete install:** run `verify`, and reinstall if files are missing.
- **Restrictive permissions:** some modes deny reads outside the project folder. For example, an earlier test
  found that Claude Code's `acceptEdits` mode in non-interactive (`-p`) runs denied the read. Approve the read
  when prompted. If it's non-interactive, allow reading the skill folder: add it with `--add-dir`, or add a
  `Read` allow rule for it in your settings.

### Codex on Windows blocks every read
If Codex reports that the sandbox rejected the read of `references/ADM-SPEC.md` (and every other command), its
Windows sandbox isn't set up for your account. Check Codex's Windows sandbox setting (for example
`[windows] sandbox = "elevated"` in `config.toml`, after Codex's one-time sandbox setup), or run with the
approval and sandbox mode you normally use. ADM stops by design when it can't read its specification.

## The agent started without `/adm`, or changed files before my approval
That shouldn't happen. If it does:
1. Stop the session.
2. Review the changes with version control.
3. Report it with the issue template, including the provider, version, permission mode and your prompt (remove
   anything private).

Remember that ADM's safeguards are instructions ([LIMITATIONS.md](LIMITATIONS.md)). Your tool permissions are
the real boundary.

## Installer messages
| Message | Meaning and fix |
|---|---|
| `REFUSED ...: ... is a symbolic link or junction` | See [The skill folder is a link](#the-skill-folder-is-a-link) |
| `REFUSED ...: v... is a new MAJOR version` | See [Major version updates](#major-version-updates) |
| `REFUSED: checksum mismatch` | See [Checksum mismatch](#checksum-mismatch) |
| `ABORTED: ... attestation, but it did NOT verify` | See [Attestation failed](#attestation-failed) |
| `ERROR: could not reach GitHub` / `rate limit` | See [Update cannot reach GitHub](#update-cannot-reach-github) |
| `recovered ...: an interrupted update had moved the installed copy aside` | See [An update was interrupted](#an-update-was-interrupted) |
| `WARNING ...: this is a DOWNGRADE` | You ran an older package's installer over a newer installation. It still installs; to go back to the version kept by the last update, use `rollback` instead |
| `REFUSED ...: an 'adm' skill that this package did not install exists` | Another `adm` skill is there, perhaps one you copied by hand. Inspect it. `-Force` / `--force` backs it up to `~/.adm-backups/` and replaces it |
| `REFUSED ...: the installed skill ... has local changes` | You (or a tool) edited the installed files. Save your changes, then `update -Force` / `update --force` (it backs them up first) |
| `LEFT UNTOUCHED ...: was not installed by this package` | Uninstall only removes its own installs. Delete that folder by hand if you want it gone |
| `No Claude Code or Codex configuration found` | Run your provider once (and sign in) so that `~/.claude` or `~/.codex` exists, or pass `-Claude` / `-Codex` |
| `the package is incomplete or altered` | The downloaded folder is missing files or the manual-only flags were removed. Download the release again |
| `WARNING: another 'adm' skill exists at ...` | There's a second copy in the other Codex location. Remove one so Codex doesn't list two |

## Update refused: local changes
The installed skill files differ from what the installer recorded, because you or a tool edited them. Nothing was
changed. Keep a copy of your edits, then add `-Force` / `--force`: the edited folder is backed up to
`~/.adm-backups/<time>-<provider>/adm` before the new version replaces it.

## Refused: an adm skill that this package did not install
Another `adm` skill sits where ADM would go, perhaps one you copied by hand or an older manual install. Inspect it.
`-Force` / `--force` backs it up to `~/.adm-backups/` and replaces it.

## The skill folder is a link
`~/.claude/skills/adm` (or the Codex folder) is a symbolic link or junction, possibly pointing at a folder that no
longer exists. The installer never writes or deletes through links, so it refuses even with `-Force`. Remove the
link yourself (on Windows `rmdir <path>` removes a junction without touching its target; elsewhere `rm <path>`),
then run the installer again. Copy the folder instead of linking it if you want to keep a copy elsewhere.

## Major version updates
A new major version (for example 1.x to 2.x) can change the rules for new tasks. The update shows the release's
compatibility notes and changes nothing unless you add `-AllowMajor` / `--allow-major`. Finish or close running ADM
tasks first; records keep the specification version that governs them.

## Checksum mismatch
The downloaded archive doesn't match `SHA256SUMS`: the download was corrupted, intercepted or tampered with. Nothing
was installed. Delete the downloaded files and try again later or on another network. If it keeps happening with
files from the official release page, report it privately ([SECURITY.md](../SECURITY.md)).

## Attestation failed
Either the release archive has a GitHub build attestation that `gh attestation verify` rejected, or the release
(v1.0.1 or later) should have one and none exists for the downloaded file, or an archive claims to be v1.0.0 (from
before attestations) but isn't the official v1.0.0 file. Either way the file may not be the
official build. The update was aborted and nothing changed. Don't install that file; report it privately ([SECURITY.md](../SECURITY.md)). If
instead the output says the attestation was **not checked** or **not available**, that isn't a failure: install the
GitHub CLI and sign in (`gh auth login`) to have it checked, or rely on the checksum.

## Update cannot reach GitHub
`check-update` and `update --from-release` need HTTPS access to `api.github.com` and `github.com`.
- **Offline, proxy or firewall:** nothing changed. On a connection that works, download
  `autonomous-delivery-mode-v<version>.zip` (or `.tar.gz`) and `SHA256SUMS` from the release page into one folder,
  then run `update -FromZip <file>` / `update --from-zip <file>`.
- **Rate limit:** GitHub allows about 60 unauthenticated API requests an hour per network address. Wait and try
  again, or use the offline path.
- **macOS / Linux without curl:** install curl, or use the offline path.

## An update was interrupted
Updates stage the new version next to the skills folder (`.adm-staging-<time>` in `~/.claude`, `~/.agents` or
`~/.codex`) and swap it in with a rename. If the process was killed mid-swap, the next `install`, `update`,
`rollback` or `uninstall` puts the previous copy back and removes the staging folder; `doctor` shows any leftovers.
You can also run `rollback` to restore the previous version from `~/.adm-backups/previous/`.

## Windows
- **"running scripts is disabled on this system":** use the full command
  `powershell -ExecutionPolicy Bypass -File .\install.ps1`. It applies to that one run only.
- **"file is not digitally signed" / blocked file after download:** run
  `Get-ChildItem -Recurse | Unblock-File` in the unzipped folder.
- **Git Bash:** `sh install.sh` also works there. Its target is `$HOME`, which Git Bash maps to your user profile.

## macOS / Linux
- **"Permission denied":** run it as `sh install.sh` (ZIP downloads may drop the executable bit).
- **`sha256sum: command not found`:** the installer falls back to `shasum -a 256` (macOS) or `openssl`.

## One install per provider
Keep one ADM install for each provider: the install script or the Claude Code plugin, not both. If both are
installed in Claude Code:
- `/adm` runs the script copy and `/adm:adm` runs the plugin copy;
- they update separately and can end up on different spec versions;
- `/adm doctor` and the installer's `verify` warn about it.

To switch from the script to the plugin: `install.ps1 uninstall -Claude` or `sh install.sh uninstall --claude`, then
install the plugin. To switch back: uninstall the plugin, then run the installer. Records in `.adm/` carry on under
either copy. The installer never edits, disables or removes a plugin install.

## The resident updater is missing after an interrupted update
If an update was killed in the middle of the swap, the skill folder (and the updater inside it) can be missing.
Run the updater kept with the previous version:
- macOS / Linux: `sh ~/.adm-backups/previous/claude/<newest>/adm/tools/adm-update.sh rollback`
- Windows: `powershell -ExecutionPolicy Bypass -File $HOME\.adm-backups\previous\claude\<newest>\adm\tools\adm-update.ps1 rollback`

Any updater copy (the other provider's, a kept one, or `install.sh` / `install.ps1` from a release folder) also puts
the moved-aside copy back when it starts.

## Another installer or updater run is working
The installer and the resident updater take a lock folder next to the skills folder (for example
`~/.claude/.adm-lock-claude`) while they change a copy. If a second run starts meanwhile, it refuses and changes
nothing. Wait for the first run to finish. If no run is active (for example after a crash), remove the lock folder;
a lock older than an hour is removed automatically by the next run.

## A tool keeps copying skills between providers
Some setups sync `~/.claude/skills` into Codex's skills folder. A synced copy has the installer's marker but sits
in a second location, so Codex may list `adm` twice. `verify` warns about it. Keep one copy per provider.

## Removing everything by hand
Delete these folders:
- `~/.claude/skills/adm` (or `$CLAUDE_CONFIG_DIR/skills/adm`);
- `~/.agents/skills/adm`;
- `~/.codex/skills/adm`;
- optionally `~/.adm-backups`.

ADM leaves nothing else behind except the progress records you chose to keep in your projects.
