# Changelog

All notable changes are listed here. The package version (`VERSION`) and the specification version
(`skill/adm/references/ADM-SPEC.md`) follow [semantic versioning](https://semver.org/). See spec section 12 for
what counts as a major, minor or patch change to the specification.

## 1.0.1 (2026-12-05)
Corrective patch. **The skill folder (`skill/adm`) is byte-identical to 1.0.0**, so the specification, agent
behavior and existing progress records are unchanged.
- **Updates without manual downloads:** new installer actions `check-update`, `update --from-release`
  (`-FromRelease`), `update --from-zip` (`-FromZip`) and `rollback`.
  - Source: the latest stable release of this repository only, fixed in the installer.
  - Integrity: HTTPS plus `SHA256SUMS`. When the GitHub CLI can query GitHub, a GitHub build attestation is
    required for releases from 1.0.1 on, and a failed or missing attestation aborts. When it can't be checked, the
    output says so.
  - The release is treated as data: its scripts are never run, archives with unsafe paths or links are refused.
  - Each provider is updated on its own; a failure restores only that provider. Major versions need
    `--allow-major` / `-AllowMajor`. The previous version is kept (two per provider) for `rollback`.
  - Copies installed by 1.0.0 are recognized, so upgrading is one command.
- **Installer fixes:**
  - Updates are atomic: the new copy is staged next to the skills folder (never inside it, so no second `adm`
    skill can appear) and swapped in by rename. A failure leaves the previous copy installed; an interrupted swap
    is repaired by the next run.
  - `install.sh`: a failed copy could still report success and write a marker for an incomplete folder (errexit is
    disabled inside functions called with `||`). Every step is now checked explicitly.
  - Backups made in the same second no longer merge into one folder (shell installer: data loss; PowerShell: the
    install aborted).
  - `install.ps1`: a relative `-HomeDir` crashed or recorded relative paths in the marker.
  - A skill folder that is a symbolic link or junction (including a dangling one) is refused instead of producing
    errors and a false success. Folder trees are deleted without following links.
  - `install.sh` no longer uses `eval`. Installing an older package over a newer one now warns about the downgrade.
  - Markers are compared independently of line order: the 1.0.0 PowerShell installer wrote them in a different
    order from the shell installer, so a copy installed with one was reported as changed by the other.
  - Release archives with link entries are refused before unpacking (some `tar` builds turn links into copies of
    what they point to).
- **Clearer output:** the installer reports what it found for each provider and why, ends with a per-provider
  result and the next step, and points each refusal to a troubleshooting section. New `doctor` action (`verify`
  plus environment hints).
- **Onboarding:** "ADM in 30 seconds", a verified one-command install and update per platform (download, checksum,
  run; no `curl | sh`), `docs/QUICKSTART.md`, a "when to use ADM" table, and upgrade instructions for 1.0.0 users.
- **Documentation:** warnings about untrusted repositories, bypass-permission modes and records in shared commits;
  the efficiency benefit stated as unmeasured; the soft-trigger behavior explained; validation labels aligned with
  the specification (`[C]` instead of `[M]`); the publish check described accurately; the owner-definition change
  added to the edition notes; the README clone command pinned to a release.
- **Release:** assets are built from the tag in GitHub Actions with a build provenance attestation: `.zip`,
  `.tar.gz` and `SHA256SUMS`. A release check (`tests/release_check.py`) and a CI doc-test that runs the README
  Quick Start on clean Windows, macOS and Linux runners gate each release.

## 1.0.0 (2026-12-04)
- **First public release:** the portable edition of ADM specification 1.0.0. The methodology is unchanged from
  the original edition; only owner-specific wording was generalized (see `docs/EDITION-NOTES.md`).
- **One self-contained skill folder** for Claude Code (`/adm`) and Codex (`$adm`). It is manual-only for both,
  with the specification and record format bundled inside.
- **Installers** for Windows (`install.ps1`) and macOS/Linux (`install.sh`): install, update, verify,
  uninstall, dry run.
  - They detect local modifications and never silently overwrite them.
  - They refuse to replace an `adm` skill they didn't install.
  - They touch no other files.
- **Documentation:** quick start, install, usage examples, how it works, limitations, troubleshooting,
  validation.
- **Tests:** installer tests (CI on Windows, macOS and Linux) and a real-model test harness for isolated profiles.
