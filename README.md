# Autonomous Delivery Mode (ADM)

ADM is an **opt-in development methodology skill** for [Claude Code](https://code.claude.com/docs) and
[Codex](https://developers.openai.com/codex). When you explicitly invoke it, the agent delivers one task or
milestone end to end: it checks feasibility, presents one consolidated plan for your approval, then
implements, tests and documents the work with as little back-and-forth as practical, and it never lowers
quality, security or approval boundaries.

> **Independent project.** ADM is an independent, community-developed skill. It is **not** an official Anthropic or
> OpenAI product, and it is not affiliated with, endorsed by or supported by Anthropic or OpenAI. Claude Code is a
> product of Anthropic. Codex is a product of OpenAI.

- **Manual only.** ADM never activates by itself. You type `/adm <task>` in Claude Code or `$adm <task>` in
  Codex. The skill is marked manual-only for both providers, so the agent can't pick it up on its own.
- **Invoking ADM is not authorization.** The agent does read-only checks first, then asks you to approve one
  consolidated plan (Gate A) before it changes anything. Your project rules, tool permissions and approval prompts
  always take precedence.
- **Fully local.** Plain Markdown instructions. No MCP servers, no network access, no telemetry, no automatic
  updates, no background services and no external integrations.
- **Recoverable.** Each task keeps a plain-text progress record in your project (`.adm/<task-id>.md`), so an
  interrupted task can be resumed with an explicit `/adm resume <task-id>`.

**Read [docs/LIMITATIONS.md](docs/LIMITATIONS.md) before relying on it.** ADM's safeguards are instructions to the model.
They are not enforced by code.

## Five-minute setup

**You need:** Claude Code and/or Codex installed and signed in (not counted in the five minutes).

1. **Get ADM.** Download `autonomous-delivery-mode-v<version>.zip` from the
   [latest release](https://github.com/Darjjj/autonomous-delivery-mode/releases/latest) and unzip it. Or run
   `git clone https://github.com/Darjjj/autonomous-delivery-mode.git`.
2. **Install it.** Open a terminal in the unzipped folder and run one command:

   | System | Command |
   |---|---|
   | Windows (PowerShell) | `powershell -ExecutionPolicy Bypass -File .\install.ps1` |
   | macOS / Linux | `sh install.sh` |

   The installer finds Claude Code and Codex by their configuration folders and installs into each one it finds.
   To install for one provider only, add `-Claude` or `-Codex` (Windows), or `--claude` or `--codex` (macOS/Linux).
3. **Use it.** Start a **new** session in your project and type:
   - Claude Code: `/adm add CSV export to the reports page`
   - Codex: `$adm add CSV export to the reports page`

   The agent reads the bundled specification and checks your project read-only. Then it presents a plan with
   numbered decisions. Reply with your approval (for example "approved as recommended") and it carries on.

**What the installer changes:** it only adds one folder, `adm`, to each provider's skills folder. It never edits
your instruction files (`CLAUDE.md`, `AGENTS.md`), settings, permissions, hooks or MCP configuration. Details,
updates and removal are in [docs/INSTALL.md](docs/INSTALL.md).

## Day-to-day use
| You want to | Type (Claude Code / Codex) |
|---|---|
| Start a task | `/adm <task>` / `$adm <task>` |
| Approve the plan | reply in the chat, e.g. "Approved as recommended" or "Approved, but skip decision 3" |
| Stop | say "stop ADM" (the agent records the state and stops) |
| Resume after an interruption | `/adm resume adm-YYYYMMDD-slug` / `$adm resume adm-YYYYMMDD-slug` |
| Keep ADM out of a project | add "Do not use ADM in this repository." to its `CLAUDE.md` / `AGENTS.md` |

Worked examples for a new standalone project, a game mod, a bug fix and a feature in a larger codebase are in
[docs/USAGE.md](docs/USAGE.md).

## Update and uninstall
- **Update:** get the new release, then run `install.ps1 update` (Windows) or `sh install.sh update` (macOS/Linux).
  If you edited the installed skill files, the update **refuses** and lists your changes. Nothing is overwritten
  unless you add `-Force` / `--force`, and even then your version is backed up first.
- **Uninstall:** `install.ps1 uninstall` or `sh install.sh uninstall`. It removes only what it installed. ADM records in
  your projects are never touched.
- **Check:** `install.ps1 verify` or `sh install.sh verify`.

An installed copy is self-contained: it keeps working without this repository, without network access and
without the downloaded folder.

## Documentation
| Document | Contents |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | Install from the release ZIP or git, manual install, update, uninstall, file locations |
| [docs/USAGE.md](docs/USAGE.md) | Examples: standalone project, game mod, bug fix, feature in a larger project; resume; records |
| [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) | Lifecycle, Gate A, progress records, evidence labels, escalation |
| [docs/LIMITATIONS.md](docs/LIMITATIONS.md) | What ADM does not and cannot guarantee |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common problems and fixes |
| [docs/VALIDATION.md](docs/VALIDATION.md) | How this release was tested, labelled by kind of evidence |
| [docs/EDITION-NOTES.md](docs/EDITION-NOTES.md) | How this portable edition differs from the original personal edition |
| [skill/adm/references/ADM-SPEC.md](skill/adm/references/ADM-SPEC.md) | The full specification (canonical) |
| [skill/adm/references/ADM-RECORD-FORMAT.md](skill/adm/references/ADM-RECORD-FORMAT.md) | Progress record format and template |

## Contributing, security, license
- **Contributing:** see [CONTRIBUTING.md](CONTRIBUTING.md). Bug reports and feature requests use the issue templates.
- **Security:** see [SECURITY.md](SECURITY.md). Report vulnerabilities privately, never in a public issue.
- **License:** [MIT](LICENSE).
