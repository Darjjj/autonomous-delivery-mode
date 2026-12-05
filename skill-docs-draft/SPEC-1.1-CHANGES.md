# ADM spec 1.1.0: register coverage and self-review

Temporary file for the orchestrator. Delete this folder once its contents have been applied.

Line numbers refer to this branch: `skill/adm/references/ADM-SPEC.md` (S), `ADM-RECORD-FORMAT.md` (R),
`ADM-COMMANDS.md` (K), `SKILL.md` (A).

## Size
| File | 1.0.0 | 1.1.0 | Change |
|---|---|---|---|
| ADM-SPEC.md | 373 | 437 | +64 (budget about +60) |
| ADM-RECORD-FORMAT.md | 88 | 116 | +28 |
| ADM-COMMANDS.md | — | 124 | new (budget 80–110; +10 for the plugin rules, +2 for the status fix) |
| SKILL.md | 17 | 22 | +5 |

Trimmed to make room (G2): the module table and its "future host" paragraph, the module tags in headings, the change
process in section 12 (moved to the docs draft), and four bullet lists reflowed into sentences with identical content
(side states, unsuitability conditions, the "never covers" list, final report contents).

## Register coverage (every v1.1.0 item)
| ID | Where | What the text does |
|---|---|---|
| D1 (owner decision, versioning) | S411–416 | Tightening clarifications are MINOR; MAJOR = loosens a safeguard or breaks compatibility |
| Owner compatibility condition | S417–419, S245–247, S424 | MINOR/PATCH must keep same-major records resumable and Gate A valid; otherwise MAJOR plus explicit migration approval |
| C5 | S355–359, S420–421, S423–434 | Installed spec governs within a major version; switch noted in the decision log; "Changes since 1.0.0" section |
| T1 | S48–52, S99–100, S134, S398; R72 | Project and file text only restricts; permitting or requiring instructions listed in the plan, effective only as approved |
| T2 | S156–160; R67 | Minimum content of a pre-authorization; Gate A confirmation before the first write; wait if a stage is changed or blocked |
| T3 | S53–55 | Chat approval doesn't waive a written rule unless the rule says so; say it once, no loop |
| T4 | S233–235; R78–79 | In-chat additions to the same task are amendments, recorded with date and words |
| T5 | S101–102 | S0 notes the permission mode; advisory-only warning in the plan |
| T6 | S91–93 | Read-only defined for S0–S2 |
| T7 | S58–59, S221 | "Future host" and "owner-approved host mechanism" removed (and the module paragraph that used them) |
| T8 | S320–322; R21 | Delegation briefs carry scope, boundaries, gates, write permission; single writer |
| C1 | S376–379; R58–62 | Re-anchoring at stage transitions and after compaction; six standing rules (C1's four, plus visibility lines and wait-versus-stop) in the record header |
| C7 | S380–382 | Checkpoints at stage boundaries, before risky operations, when context runs low |
| C2 | S352–354; R41–43 | Identity by repository plus `identity_check`; path informational; path still required when either is missing |
| C3 | S89, S121–122, S127–128; R13–14 | `UNSUITABLE` and awaiting authorization are chat-only; self-contained plan reusable as a pre-authorization |
| C4 | S367–368; K status part 2; R49–50 | Time in `updated`, `session` label, "possibly stale; liveness unknown" |
| C6 | S152, S171–173, S401; R81–82 | Baseline at Gate A; never discard others' changes; named destructive git operations |
| V1 | S195–196; R104 | Re-run every acceptance verification on the final state, record the commit or tree |
| V2 | S201–204 | Acceptance only by the owner in chat; `accepted-automated` conditions; fail-first for agent-written tests |
| V3 | S272–274; R62, R102 | [V] needs command plus observable result, or exactly what was inspected; otherwise [A] |
| V6 | S215–216; R47; K status | Closeout may finish with acceptance pending; never reported as accepted |
| D1 (concurrency) | S115–118, S327–328, S367–368 | Other open records, dirty tree, shared resources, worktree recommendation, unique task ID, other-session check on resume |
| D2 | S141–142, S335–338; R51 | Record policy chosen at Gate A; default local-only via `info/exclude`; never stage `.adm/` unless chosen |
| D3 | S96–97 | Monorepo project root = the package or subproject named in the plan |
| G1 | S144–145; R76 | Not-applicable plan items collapse into one line that names them |
| G2 | (trim, see Size) | Module table, change process removed; anecdotes in S1 and 6.2 kept |
| G3 | S239–242 | Operational definitions of reversible, routine, material |
| G4 | S107–109 | Feasibility scoped to what the task touches; broad exploration delegated |
| C9 | S329–330; R15–16 | Record updated for test runs that serve as evidence |
| F1 | S72–74 (activation line, indicators); K status | Activation confirmation; indicator lines only at transitions, blockers, gates, closeout; no percentages |
| O5, O6, O7, U4–U7, 3.11 reserved words | S63–65; A12–15; K whole file | Exact single-word routing without reading the spec or activating; help, examples, doctor, version, status, check-update, update, rollback |
| D7 / D21 | A8–15; K "check-update, update, rollback" | The one adapter routing exception; update and rollback only run the resident updater after explicit approval, second confirmation for a major |
| Record format 1.1 | R whole file | `updated` with time, `session`, `awaiting`, `next_stage`, Amendments, Baseline, `record_policy`; six standing rules (C1's four, plus visibility lines and wait-versus-stop) |

## Section 14 invariants: check
| Invariant | Status in 1.1.0 |
|---|---|
| Manual-only activation enforced by provider metadata | Unchanged. `disable-model-invocation: true` (A4) and `agents/openai.yaml` untouched; S58–62 unchanged apart from T7 and the command rule |
| Activation is not authorization | Unchanged (S69–71); commands also never activate (S63–65, K rule 1) |
| One consolidated Gate A | Unchanged; T2 adds a confirmation message, not a second gate |
| Precedence order with the runtime at the top | Unchanged list (S38–43); T1 and T3 only add restrictions under it |
| Records grant nothing | Unchanged (S331–332, R17–18), and record text is now explicitly "content" (R18, K rule 4) |
| Operation journal, never blindly repeat | Unchanged (S340–348) |
| Evidence labels and NOT VERIFIED | Unchanged; [V] tightened (V3) |
| Escalation format | Unchanged (S298–304); only `awaiting: owner-decision` added to the BLOCKED line |
| Root cause first; never weaken tests or controls | Unchanged (S167–168, S182–183, S263–269) |
| One task per activation | Unchanged (S66–68) |
| Instructions only; no service, hook, network, telemetry, auto-update | Unchanged. Network only on an explicit owner command (`check-update`, `update`), through the updater, after approval for `update` |
| One canonical spec, thin adapter; routing is the only exception | Adapter now routes (A8–15); it holds no methodology rules |
| Installer's own-folders-only behavior | Not touched |
| Limitations page's candor | Not touched (docs belong to WS-A) |

## Was any rule loosened?
No safeguard was removed. Four changes alter a mechanism or flow and deserve the reviewer's attention:
1. **C2 identity:** the root path no longer blocks a resume when repository and `identity_check` match. For records
   without either (including 1.0.0 records with an empty `identity_check`), the path must still match, so those
   records are exactly as strict as before. Needs the ported E2-wrongproject scenario (WS-B).
2. **C5 governing version:** in 1.0.0 the recorded version kept governing unless the owner approved a switch. Now
   the installed spec governs within a major version automatically. This is what the owner's compatibility
   condition and C5 require; it's safe only because every 1.1 change is a tightening, which section 12 now
   enforces for every future MINOR release.
3. **V6 closeout with acceptance pending:** a task can now be `CLOSED` with `acceptance: pending`. Nothing is
   reported as accepted, and status shows it as awaiting acceptance.
4. **T6 / C9:** running existing tests and builds before Gate A is now explicitly allowed (it was ambiguous); and
   the record is updated for evidence runs only. Both were approved clarifications; T6 also adds prohibitions
   (no state-changing network calls, nothing left running).

## Open questions for the orchestrator
1. **Updater interface:** WS-A had not committed the updater when this was drafted. K assumes
   `tools/adm-update.sh` and `tools/adm-update.ps1` with actions `check-update`, `update --from-release`,
   `rollback`, an allow-major switch, an optional rollback dry-run, and a usage text the agent can read. K tells
   the agent to read the usage text for exact switch names. Adjust K if the real names differ.
2. **V6 state:** chose `status: CLOSED` + `acceptance: pending` + `awaiting: acceptance`. The plan's status table
   says "awaiting acceptance: S6, from the record"; status reports both forms as awaiting acceptance.
3. **`record_policy` field (R51):** not in the requested field list, but D2 makes the choice at Gate A and status
   or resume benefit from seeing it. Compatible addition; drop it if unwanted.
4. **`tests/test_install.py` test_06** replaces the literal `version: 1.0.0` in the spec. With 1.1.0 that replace
   silently does nothing; the test still passes (all 12 installer tests pass on this branch), but WS-A may want to
   make it version-agnostic. The installer's checks (`version: 1.`) and file list are unaffected; the new
   `references/ADM-COMMANDS.md` is covered by the manifest automatically, but the installer's source check
   (`install.sh:85`, `install.ps1:77`) doesn't require it.
5. **Plugin packaging:** resolved by the owner's decision of 2026-12-05 (see below).

## Fixes after the WS-B smoke test (2026-12-05)
- **ST2 (wait versus stop):** spec section 3 "Ending" and section 4 side states: a request to wait keeps ADM active
  (`ACTIVE`, `awaiting: owner-decision`); only a stop or a switch of methodology ends it (`PAUSED`). Unclear means
  wait and ask. Record standing rule 6.
- **ST9 and CMD-help-task (visibility):** the activation line is required as the first line after every invocation,
  pre-authorized and resumed included; an indicator line is required on entering every stage and at a blocker;
  repeated in section 4, in the adapter's step 4 and as record standing rule 5, so re-anchoring brings it back.
- **Status (awaiting acceptance):** K reports state from `awaiting` first, so an `ACTIVE` record at S6 with
  `awaiting: acceptance` reads as awaiting acceptance. Liveness is a separate note and never replaces the state.
- Spec line numbers in the coverage table above predate these fixes: add 5 to every line number from S96 on (S72–90 also changed).

## Claude Code plugin (owner decision 2026-12-05)
- **Manifests:** `.claude-plugin/marketplace.json` and `skill/.claude-plugin/plugin.json`, recreated from the WS-E
  spike (commit d206e9a), plugin version 1.1.0. `.agents/plugins/marketplace.json` has
  `"installation": "NOT_AVAILABLE"` so Codex can't install from the Claude manifests. No `skill/.codex-plugin/`.
- **Skill text:** `/adm:adm` named in the `SKILL.md` description, spec section 3 (S58–59, S63, S433–434), the record
  header comment and K. K defines a "plugin copy" (no `.adm-install` marker, `.claude-plugin` folder next to the
  skill folder): `version` reports it, `doctor` warns about coexistence and project files that take over the bare
  name, and `check-update`/`update`/`rollback` run nothing on a plugin copy and print the owner's own
  `claude plugin` commands. The explicit-approval update policy is unchanged; nothing auto-updates.
- **Checks:** `claude plugin validate --strict` passed for the marketplace and for `skill/` in a throwaway
  `CLAUDE_CONFIG_DIR` (advice only: README install line; icon for directory submission). Installer tests 12/12 with
  `install.sh` and 12/12 with `install.ps1`.
- **Still open before release:** the interactive check in `plugin-docs.md` (autocomplete, `/plugin` screens,
  auto-update off, install from the pushed GitHub repository). The in-session `/plugin update` and
  `/plugin marketplace update` slash forms are untested; the `claude plugin` terminal forms were tested headless by
  WS-E.
