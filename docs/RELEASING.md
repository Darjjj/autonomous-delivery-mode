# Releasing ADM

The rule: **evidence first, claims second.** Nothing in `docs/VALIDATION.md`, `CHANGELOG.md` or the release notes may
claim a check that hasn't run and passed. `tests/release_check.py` enforces the mechanical part and refuses to pass
otherwise.

## Checklist
1. **Scope.** The change is in `CHANGELOG.md` under the new version, and `VERSION` names it. For a 1.0.x release the
   skill folder must stay byte-identical to v1.0.0. For later releases the release check verifies the skill folder's
   required files, the manual-only flags and the version majors instead, and prints its git tree hash.
   - **Bump the plugin version with every release:** `skill/.claude-plugin/plugin.json` `version` must equal
     `VERSION` (the release check enforces it). Claude Code applies a plugin update only when that version changes.
   - Keep `.agents/plugins/marketplace.json` at `"installation": "NOT_AVAILABLE"` and ship no `skill/.codex-plugin/`
     while Codex distribution is deferred (the release check enforces both).
   - Run `claude plugin validate --strict .` and `claude plugin validate --strict skill` in a throwaway
     `CLAUDE_CONFIG_DIR`; both must pass.
   - Before a release with plugin changes, do the interactive plugin check in a throwaway profile (marketplace add,
     install, `/adm:adm help`, the `/plugin` screens with auto-update off, uninstall) and record it in VALIDATION.md.
2. **Local tests.** `python tests/test_install.py` with `ADM_INSTALLER=sh`, `ps1` and, where available, `pwsh`. Add
   a test for every installer fix that fails before the fix and passes after it.
3. **Push the branch.** CI runs `installer-tests` (five configurations, plus the offline release gate) and
   `doc-test` (the README Quick Start on clean Windows, macOS and Linux runners, including a tampered-archive
   refusal). All must pass.
4. **Review.** An independent review of the installer diff for installer changes; specification changes need the
   review and model tests described in the plan for that release.
5. **Record evidence.** Only now update `docs/VALIDATION.md` with what ran and its results, labelled `[V]`, `[C]`,
   `[D]` or `[A]`, and list what was NOT VERIFIED.
6. **Merge and gate.** Merge into `main`, push, wait for CI on that commit, then run the full gate:
   ```
   python tests/release_check.py build --out dist
   python tests/release_check.py check --assets dist --ci-commit <main commit> --private-patterns <local file>
   ```
   The private pattern file lists names and paths that must never be published. It lives outside the repository.
   The gate scans the tracked files, the whole history being published, the archives and the CI logs, checks the
   skill folder hash and the CI status, and must print `RELEASE CHECK: PASS`.
7. **Tag.** `git tag -a v<version> -m "ADM v<version>"` and push the tag. The `release` workflow runs the tests,
   builds the `.zip`, `.tar.gz` and `SHA256SUMS` from the tag, attests their provenance, and creates the release.
8. **Verify the published release.** Download the assets, check them against `SHA256SUMS` and against a local build
   of the same tag, run `gh attestation verify` on each archive, run the `doc-test` workflow with `live=true`, and
   run `check-update` / `update --from-release` in a throwaway home folder.
9. **Report.** Only after step 8, describe the release as published and verified.

## Never
- Publish from a dirty tree or a commit CI hasn't passed.
- Edit release assets by hand, or upload assets that weren't built from the tag.
- Weaken a test or a release check to make a release pass.
