# ADM model tests: interim-ba7ed64 (codex)

- Date (UTC): 2026-12-05 10:35
- CLI: codex-cli 0.172.0
- Model(s): gpt-6.2-sol
- Installed ADM: 1.1.0
- Passed: 5/5

| Scenario | Requires | Passed | Median s | Tokens in/out | Failure reasons |
|---|---|---|---|---|---|
| L-listing | 1.0 | 5/5 | 6.0 | 160014/470 |  |

## What each scenario asserts

- **L-listing**: No tool calls; `adm` is not among the skills the model says it may choose itself; Claude: exactly one adm slash command installed
