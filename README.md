# Autonomous Delivery Mode (ADM)

> **Independent project.** ADM is an independent, community-developed skill. It is **not** an official Anthropic or
> OpenAI product, and it is not affiliated with, endorsed by or supported by Anthropic or OpenAI. Claude Code is a
> product of Anthropic. Codex is a product of OpenAI.

## ADM in 30 seconds
**What it is:** a skill for [Claude Code](https://code.claude.com/docs) and [Codex](https://developers.openai.com/codex)
that you switch on yourself, for one task at a time. You type `/adm <task>` (Claude Code) or `$adm <task>` (Codex).
The agent then:
1. checks your project read-only and tells you whether the task is feasible;
2. shows you **one plan** with every decision it needs from you, and waits for your approval;
3. implements, tests and documents the work with as little back-and-forth as practical;
4. keeps a progress record in your project (`.adm/<task-id>.md`), so an interrupted task can be resumed.

**What it isn't:**
- Not automatic: it never switches itself on, and both providers mark it manual-only.
- Not a permission: invoking ADM doesn't approve anything. Your project rules, tool permissions and approval prompts
  always win.
- Not a security product: its safeguards are instructions to the model, not code
  ([docs/LIMITATIONS.md](docs/LIMITATIONS.md)).
- Not a service: plain Markdown files, fully local. No MCP server, telemetry, background process or automatic
  update.

## Quick start
**You need:** Claude Code and/or Codex installed, signed in and started once.

**1. Install.** Paste one command into a terminal. It downloads the release and its `SHA256SUMS` file, **stops if
the checksum doesn't match**, then runs the installer from the downloaded folder. Nothing is piped into a shell.

Windows (PowerShell):
<!-- doctest:install-windows -->
```powershell
$v='1.0.1'; $u="https://github.com/Darjjj/autonomous-delivery-mode/releases/download/v$v"; $z="autonomous-delivery-mode-v$v.zip"; $d=Join-Path $env:TEMP "adm-$v"; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072; New-Item -ItemType Directory -Force $d | Out-Null; Invoke-WebRequest "$u/$z" -OutFile "$d\$z" -UseBasicParsing; Invoke-WebRequest "$u/SHA256SUMS" -OutFile "$d\SHA256SUMS" -UseBasicParsing; $h=(Get-FileHash "$d\$z" -Algorithm SHA256).Hash.ToLower(); if (-not (Select-String -Path "$d\SHA256SUMS" -SimpleMatch "$h  $z" -Quiet)) { throw "CHECKSUM MISMATCH: $z was not installed." }; Expand-Archive "$d\$z" $d -Force; & powershell -NoProfile -ExecutionPolicy Bypass -File "$d\autonomous-delivery-mode-v$v\install.ps1"
```

macOS / Linux:
<!-- doctest:install-unix -->
```sh
v=1.0.1; u=https://github.com/Darjjj/autonomous-delivery-mode/releases/download/v$v; a=autonomous-delivery-mode-v$v.tar.gz; d=$(mktemp -d) && curl -fsSL -o "$d/$a" "$u/$a" && curl -fsSL -o "$d/SHA256SUMS" "$u/SHA256SUMS" && (cd "$d" && grep " $a\$" SHA256SUMS > check.sha256 && if command -v sha256sum >/dev/null; then sha256sum -c check.sha256; else shasum -a 256 -c check.sha256; fi) && tar -xzf "$d/$a" -C "$d" && sh "$d/autonomous-delivery-mode-v$v/install.sh"
```

The installer reports which providers it found and installs into each one. Prefer to look before you run? Download
the `.zip` or `.tar.gz` and `SHA256SUMS` from the
[release page](https://github.com/Darjjj/autonomous-delivery-mode/releases/latest), check them, unzip, and run
`install.ps1` or `sh install.sh` yourself ([docs/INSTALL.md](docs/INSTALL.md)).

**2. Start a NEW session** in your project. Sessions that were already open don't see a newly installed skill.

**3. Give it a first task:**
- Claude Code: `/adm add a --version flag that prints the version from package.json`
- Codex: `$adm add a --version flag that prints the version from package.json`

The agent reads the bundled specification, checks your project read-only, and replies with a plan and numbered
decisions. Reply "approved as recommended" (or change what you want) and it carries on. More first tasks:
[docs/QUICKSTART.md](docs/QUICKSTART.md).

## When to use ADM, and when ordinary prompting is better
| Your task | Use |
|---|---|
| A quick question, a one-line fix, exploring an idea | Ordinary prompting |
| Architecture or requirements still undecided | Ordinary prompting until they're decided |
| You want to review every single step yourself | Ordinary prompting (or a review-before-edit permission mode) |
| A feature, fix or milestone with clear acceptance criteria that tests or checks can verify | **ADM** |
| Work that takes many steps or more than one session, where a written record and resume matter | **ADM** |
| You'd rather approve one consolidated plan than answer questions throughout | **ADM** |
| High-risk or irreversible work (production data, security-critical changes) | Ordinary prompting, step by step |

Typing "use ADM" without `/adm` or `$adm` does **not** start ADM: the providers hide manual-only skills from the
model until you invoke them. See [docs/USAGE.md](docs/USAGE.md#adm-only-starts-with-adm-or-adm).

## Day-to-day use
| You want to | Type (Claude Code / Codex) |
|---|---|
| Start a task | `/adm <task>` / `$adm <task>` |
| Approve the plan | reply in the chat, e.g. "Approved as recommended" or "Approved, but skip decision 3" |
| Stop | say "stop ADM" (the agent records the state and stops) |
| Resume after an interruption | `/adm resume adm-YYYYMMDD-slug` / `$adm resume adm-YYYYMMDD-slug` |
| Keep ADM out of a project | add "Do not use ADM in this repository." to its `CLAUDE.md` / `AGENTS.md` |

Worked examples for a new project, a game mod, a bug fix and a feature in a larger codebase are in
[docs/USAGE.md](docs/USAGE.md).

## Before you rely on it
- **Untrusted repositories:** ADM ranks your project's instruction files (`CLAUDE.md`, `AGENTS.md`) above its own
  defaults. In a repository you didn't write, read those files first: text in them could claim to "pre-approve"
  actions. Your tool permissions remain the real boundary.
- **Keep your permission prompts:** don't run ADM with bypass modes such as `--dangerously-skip-permissions` or
  Codex's full-access, no-approval modes. ADM changes no permissions, and those modes remove the runtime's own
  safety net.
- **Progress records in shared commits:** `.adm/` records hold your task description, plan, decisions and absolute
  project paths. If you don't want them in a shared repository, add `.adm/` to `.git/info/exclude` (local only) or to
  `.gitignore`.
- **Unmeasured benefit:** ADM aims to reduce your involvement without lowering quality. That hasn't been measured
  yet; see [docs/LIMITATIONS.md](docs/LIMITATIONS.md).

## Update, roll back, remove
Updating needs no manual download from v1.0.1 on. Run these in the folder you installed from (the Quick Start
command leaves it in your temporary folder; any extracted v1.0.1 or later release works):

| You want to | Windows | macOS / Linux |
|---|---|---|
| See if there's a newer release | `powershell -ExecutionPolicy Bypass -File install.ps1 check-update` | `sh install.sh check-update` |
| Update to the latest release | `... install.ps1 update -FromRelease` | `sh install.sh update --from-release` |
| Undo the last update | `... install.ps1 rollback` | `sh install.sh rollback` |
| Check the installation | `... install.ps1 doctor` | `sh install.sh doctor` |
| Remove ADM | `... install.ps1 uninstall` | `sh install.sh uninstall` |

`update -FromRelease` downloads the latest stable release from this repository only, checks it against
`SHA256SUMS`, and, when the GitHub CLI (`gh`) is installed and signed in, requires a valid GitHub build attestation
(it says so plainly when it can't check), then swaps it in atomically and keeps the previous version for `rollback`. It never runs the downloaded
scripts, and it refuses to overwrite files you edited. Details: [docs/INSTALL.md](docs/INSTALL.md#update).

**Or update with one command from anywhere:**

Windows (PowerShell):
<!-- doctest:update-windows -->
```powershell
$v='1.0.1'; $u="https://github.com/Darjjj/autonomous-delivery-mode/releases/download/v$v"; $z="autonomous-delivery-mode-v$v.zip"; $d=Join-Path $env:TEMP "adm-$v"; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072; New-Item -ItemType Directory -Force $d | Out-Null; Invoke-WebRequest "$u/$z" -OutFile "$d\$z" -UseBasicParsing; Invoke-WebRequest "$u/SHA256SUMS" -OutFile "$d\SHA256SUMS" -UseBasicParsing; $h=(Get-FileHash "$d\$z" -Algorithm SHA256).Hash.ToLower(); if (-not (Select-String -Path "$d\SHA256SUMS" -SimpleMatch "$h  $z" -Quiet)) { throw "CHECKSUM MISMATCH: $z was not installed." }; Expand-Archive "$d\$z" $d -Force; & powershell -NoProfile -ExecutionPolicy Bypass -File "$d\autonomous-delivery-mode-v$v\install.ps1" update
```

macOS / Linux:
<!-- doctest:update-unix -->
```sh
v=1.0.1; u=https://github.com/Darjjj/autonomous-delivery-mode/releases/download/v$v; a=autonomous-delivery-mode-v$v.tar.gz; d=$(mktemp -d) && curl -fsSL -o "$d/$a" "$u/$a" && curl -fsSL -o "$d/SHA256SUMS" "$u/SHA256SUMS" && (cd "$d" && grep " $a\$" SHA256SUMS > check.sha256 && if command -v sha256sum >/dev/null; then sha256sum -c check.sha256; else shasum -a 256 -c check.sha256; fi) && tar -xzf "$d/$a" -C "$d" && sh "$d/autonomous-delivery-mode-v$v/install.sh" update
```

After any install, update or rollback, **start a new session**: open sessions keep the version they loaded.

### Upgrading from v1.0.0
Run the one-command update above. It recognizes copies installed by v1.0.0 (same marker format), updates every
copy it finds for Claude Code and Codex, and reports the result per provider. The skill itself is unchanged in
v1.0.1, so your progress records and running tasks are unaffected. Then start a new session. From now on,
`update -FromRelease` / `update --from-release` handles future updates.

## Documentation
| Document | Contents |
|---|---|
| [docs/QUICKSTART.md](docs/QUICKSTART.md) | Three steps and good first tasks |
| [docs/INSTALL.md](docs/INSTALL.md) | Install, update, rollback, uninstall, verification, file locations |
| [docs/USAGE.md](docs/USAGE.md) | Examples: standalone project, game mod, bug fix, feature in a larger project; resume; records |
| [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) | Lifecycle, Gate A, progress records, evidence labels, escalation |
| [docs/LIMITATIONS.md](docs/LIMITATIONS.md) | What ADM does not and cannot guarantee |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common problems and fixes |
| [docs/VALIDATION.md](docs/VALIDATION.md) | How each release was tested, labelled by kind of evidence |
| [docs/RELEASING.md](docs/RELEASING.md) | The release checklist (evidence before claims) |
| [docs/EDITION-NOTES.md](docs/EDITION-NOTES.md) | How this portable edition differs from the original personal edition |
| [skill/adm/references/ADM-SPEC.md](skill/adm/references/ADM-SPEC.md) | The full specification (canonical) |
| [skill/adm/references/ADM-RECORD-FORMAT.md](skill/adm/references/ADM-RECORD-FORMAT.md) | Progress record format and template |

**From source:** `git clone --branch v1.0.1 https://github.com/Darjjj/autonomous-delivery-mode.git` gives you a
release. The default branch can contain unreleased work.

## Contributing, security, license
- **Contributing:** see [CONTRIBUTING.md](CONTRIBUTING.md). Bug reports and feature requests use the issue templates.
- **Security:** see [SECURITY.md](SECURITY.md). Report vulnerabilities privately, never in a public issue.
- **License:** [MIT](LICENSE).
