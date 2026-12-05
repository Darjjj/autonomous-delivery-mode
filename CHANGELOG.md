# Changelog

All notable changes are listed here. The package version (`VERSION`) and the specification version
(`skill/adm/references/ADM-SPEC.md`) follow [semantic versioning](https://semver.org/). See spec section 12 for
what counts as a major, minor or patch change to the specification.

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
