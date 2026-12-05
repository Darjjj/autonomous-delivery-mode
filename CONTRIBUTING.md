# Contributing

Thanks for helping improve ADM. Bug reports, documentation fixes and well-argued proposals are all welcome.

## Before you open an issue
- **Bugs:** use the bug report template. Include:
  - the provider and version (`claude --version`, `codex --version`);
  - your OS;
  - the output of `install.ps1 verify` or `sh install.sh verify`;
  - what you invoked;
  - what happened.
- **Ideas:** use the feature request template, and describe the problem before the solution.
- **Never paste** credentials, tokens, private code, internal hostnames or personal data. Trim logs and
  transcripts first.
- **Security problems:** report them privately (see [SECURITY.md](SECURITY.md)), not in an issue.

## Ground rules for changes
ADM's value comes from being small, predictable and safe. Pull requests should keep these properties:
- **Manual-only activation:** `disable-model-invocation: true` in `SKILL.md` and `allow_implicit_invocation: false`
  in `agents/openai.yaml` must stay.
- **One canonical specification:** the adapter stays thin and adds no rules; provider-specific behavior belongs in
  the installer, not in forked specs.
- **No new moving parts:** no network access, telemetry, auto-update, background services, MCP servers or other
  external dependencies.
- **The installer only touches its own folders.** It never edits user instruction files, settings, permissions,
  hooks or MCP configuration, and never overwrites local modifications without `--force` plus a backup.
- **Honest documentation:** don't describe untested behavior as tested. Keep
  [docs/LIMITATIONS.md](docs/LIMITATIONS.md) accurate.

## Changing the specification
- **Spec section 12 decides the version bump:**
  - MAJOR: changes to authorization, gates, activation or record semantics;
  - MINOR: new optional guidance or compatible record fields;
  - PATCH: wording.
- **Each change:** bump `version:` in `skill/adm/references/ADM-SPEC.md` (and the record format's `version:` if
  it changed), update `VERSION` and `CHANGELOG.md`, and explain the reasoning in the pull request.
- **Major changes** need a clear rationale, and should come as an issue first.

## Running the tests
```
python tests/test_install.py                       # shell installer (macOS, Linux, Git Bash)
ADM_INSTALLER=ps1  python tests/test_install.py    # Windows PowerShell 5.1
ADM_INSTALLER=pwsh python tests/test_install.py    # PowerShell 7
```
- **Installer tests:** they use throwaway home folders and never touch your real configuration. CI runs them on
  Windows, macOS and Linux.
- **Real-model tests:** changes that affect behavior (the adapter or the specification) should also be checked
  with the real-model harness in isolated profiles; see [tests/README.md](tests/README.md). Report which scenarios
  you ran.
- **Model selection:** every test harness, agent and reviewer run must select an authorized model explicitly (for example `--model claude-opus-5-5`) and verify the model that actually ran (from the run's own output or log) before its results count. Never rely on a provider's default model.

## Pull requests
- Keep each pull request focused on one change, and describe what you tested and how.
- By contributing, you agree that your contribution is licensed under the [MIT License](LICENSE).
