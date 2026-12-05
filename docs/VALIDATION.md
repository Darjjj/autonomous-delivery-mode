# Validation of release 1.0.0

How this release was tested. Each result is labelled by the kind of evidence:
- **[V]** automated test or direct inspection;
- **[M]** real-model run: the real Claude Code or Codex CLI, driven headlessly in an isolated profile;
- **[C]** simulation or compatibility check;
- **[A]** assumption, not verified.

Static checks and simulations are kept apart from real-model invocation tests.

## Installer (static and automated) [V]
`tests/test_install.py`, 12 tests, against throwaway home folders. See [tests/README.md](../tests/README.md).

| Environment | Result |
|---|---|
| Windows 10, Git Bash `sh install.sh` | 12/12 pass |
| Windows 10, Windows PowerShell 5.1 `install.ps1` | 12/12 pass |
| CI: Ubuntu, macOS, Windows (sh, PowerShell 5.1, PowerShell 7) | pending |

## Real-model invocation tests [M]
Pending.

## Not verified
- The desktop apps and IDE extensions of both providers (same skill folders as the CLIs) [A].
