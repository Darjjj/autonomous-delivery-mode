# Security policy

## Reporting a vulnerability
Please report security problems **privately**, using GitHub's private vulnerability reporting: on this
repository's **Security** tab, choose **Report a vulnerability**. Please don't open a public issue.

Include what you found, how to reproduce it, which version (`VERSION`) and provider versions you used, and the
impact you expect. Leave out real credentials or personal data.

This is a volunteer-maintained project. You can expect an acknowledgement when the report has been read, and a
fix or a documented mitigation in a new release when the issue is confirmed. There is no bug bounty.

## What counts as a security issue here
- **The installer:**
  - modifies, deletes or overwrites anything other than its own `adm` skill folders, its marker files and
    backups in `~/.adm-backups/`;
  - follows a path outside those locations;
  - silently overwrites local changes.
- **The skill files:** they enable automatic (implicit) invocation, or contain instructions that tell the agent to
  bypass tool permissions, approval prompts, project gates or the owner's instructions.
- **Records:** the specification or record template causes secrets to be stored in progress records.
- **Release archives:** they contain anything other than the repository's files.

## What is out of scope
- A model not following ADM's instructions. ADM's safeguards are instruction-based and not enforced by code, as
  documented in [docs/LIMITATIONS.md](docs/LIMITATIONS.md). Please report reproducible cases as regular bugs. If a
  case shows that the specification itself is unsafe, report it privately as above.
- Vulnerabilities in Claude Code, Codex or other third-party software. Report those to their vendors.

## Supported versions
Only the latest release receives fixes.

## Design notes relevant to security
- No telemetry, auto-update or background processes. The skill itself never uses the network. The installer uses
  it only when you run `check-update` or `update --from-release`, and only to reach this repository's releases on
  GitHub over HTTPS; downloads are checked against `SHA256SUMS` (and the build attestation when the GitHub CLI is
  available) and are never executed.
- The installer writes only to the skills folders it manages, and verifies a checksum manifest before it updates
  or removes anything.
- The spec forbids storing credentials, tokens, keys, approval codes or sensitive personal data in records.
