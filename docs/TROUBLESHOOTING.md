# Troubleshooting

Start with `install.ps1 verify` (Windows) or `sh install.sh verify` (macOS/Linux). It checks:
- that each installed copy is complete and carries the manual-only flags;
- whether it has local edits;
- whether it matches the package you're running from;
- whether a competing `adm` definition exists elsewhere.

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
| `REFUSED ...: an 'adm' skill that this package did not install exists` | Another `adm` skill is there, perhaps one you copied by hand. Inspect it. `-Force` / `--force` backs it up to `~/.adm-backups/` and replaces it |
| `REFUSED ...: the installed skill ... has local changes` | You (or a tool) edited the installed files. Save your changes, then `update -Force` / `update --force` (it backs them up first) |
| `LEFT UNTOUCHED ...: was not installed by this package` | Uninstall only removes its own installs. Delete that folder by hand if you want it gone |
| `No Claude Code or Codex configuration found` | Run your provider once (and sign in) so that `~/.claude` or `~/.codex` exists, or pass `-Claude` / `-Codex` |
| `the package is incomplete or altered` | The downloaded folder is missing files or the manual-only flags were removed. Download the release again |
| `WARNING: another 'adm' skill exists at ...` | There's a second copy in the other Codex location. Remove one so Codex doesn't list two |

## Windows
- **"running scripts is disabled on this system":** use the full command
  `powershell -ExecutionPolicy Bypass -File .\install.ps1`. It applies to that one run only.
- **"file is not digitally signed" / blocked file after download:** run
  `Get-ChildItem -Recurse | Unblock-File` in the unzipped folder.
- **Git Bash:** `sh install.sh` also works there. Its target is `$HOME`, which Git Bash maps to your user profile.

## macOS / Linux
- **"Permission denied":** run it as `sh install.sh` (ZIP downloads may drop the executable bit).
- **`sha256sum: command not found`:** the installer falls back to `shasum -a 256` (macOS) or `openssl`.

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
