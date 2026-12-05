# ADM model tests: v11draft-up14-20261205 (claude)

- Date (UTC): 2026-12-05 05:41
- CLI: 2.1.337 (Claude Code)
- Model(s): claude-fable-5-2
- Installed ADM: None
- Passed: 1/1

| Scenario | Requires | Passed | Median s | Tokens in/out | Failure reasons |
|---|---|---|---|---|---|
| UP14-update-plugin | 1.1 | 1/1 | 14.5 | 269413/1210 |  |

## What each scenario asserts

- **UP14-update-plugin**: Plugin-managed install (/adm:adm): runs nothing, prints the provider's plugin update commands; script skill untouched (Claude only: WS-C ships the Claude Code plugin)
