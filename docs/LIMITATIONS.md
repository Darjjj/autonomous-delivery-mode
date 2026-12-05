# Limitations

Read this before relying on ADM. It's a methodology the agent follows, not a security product.

## Safeguards are instructions, not enforcement
- **Instructions only:** ADM's rules (no changes before Gate A, gates stay mandatory, no scope creep, no secrets in
  records, honest evidence labels) are natural-language instructions to the model. Nothing in ADM runs code that
  enforces them. A model can misunderstand, forget (especially late in a long session), or fail to follow them.
- **The real enforcement is your provider's runtime:** tool permissions, approval prompts, sandboxing,
  `--permission-mode`, Codex sandbox and approval settings, version control and backups. ADM ranks below all of
  these and never relaxes them. Keep them configured as you would without ADM.
- **Gate A is a convention.** The agent is told to make no project changes before your approval, but your tool
  permissions decide what it can actually do. Use review-before-edit modes if you need a hard guarantee.

## What is enforced by the provider
- **Manual-only activation** relies on each provider's skill metadata:
  - `disable-model-invocation: true` stops Claude Code from invoking the skill on its own;
  - `allow_implicit_invocation: false` stops Codex from choosing it implicitly.

  This is the one safeguard implemented by the providers rather than by instructions. It depends on their
  current behavior, which may change between versions.
- **Not an access control:** the skill files are ordinary files. A model could still read them if asked to, and
  the rule that ADM covers only the invoked task, in the current session, is instruction-based.

## Records and recovery
- **Recovery is only as good as the record.** Progress records are written by the agent. If it didn't journal an
  operation before an interruption, the resume protocol can't know about it. Resuming still begins by inspecting
  the real state, but there's no transaction log underneath.
- **No locking or concurrency control:** two sessions working on the same task at once can conflict.
- **Plain files:** records live in your project. They're readable by anyone with access to the project, and they
  aren't encrypted.

## No tooling of its own
- ADM has no test runner, deployment tool, backup system, rollback mechanism or report publisher. It asks the
  agent to use what your project and environment already have. If your project has no tests, ADM can add some,
  but it can't make unverifiable work verifiable.
- **No built-in report publishing:** without your own reporting process, the "final report" is the record's
  closeout and the project documentation.

## Model and session limits
- **Quality depends on the model:** results depend on the model, its context window and your provider's usage
  limits. Large tasks can exceed a session; split them into milestones.
- **Reading cost:** each invocation reads the full specification (about 370 lines), which uses context and tokens.
- **No guarantee of autonomy:** ADM aims to keep your involvement low. The agent will still stop for
  credentials, gates, scope changes and decisions it isn't allowed to make. That's by design.

## Compatibility and testing
- **Tested versions:** Claude Code 2.1 and Codex CLI 0.172 on Windows, with real-model runs. The installers were
  also tested on Windows, macOS and Linux in CI, without model calls. See [VALIDATION.md](VALIDATION.md) for what
  was verified and how.
- **Not separately tested:** the desktop apps and IDE extensions. They're documented to use the same skills
  folders.
- **Codex skill folders:** Codex reads user skills from `~/.agents/skills`. Older versions used
  `~/.codex/skills`, which is still read but deprecated. If a future provider version changes skill locations or
  metadata, reinstall or adjust with the installer's options.
- **Spec version:** the specification is versioned (`1.0.0`). Records store the version that governs them. A
  future major version can change rules for new tasks.

## Not suitable for
- Work whose architecture or requirements are unresolved.
- Tasks whose success can't be checked.
- High-risk operations where you want every step reviewed: production data migrations, security-critical
  changes, anything irreversible.
- Contexts you've excluded in your instructions.
