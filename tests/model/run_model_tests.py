"""Assertion-based real-model tests for Autonomous Delivery Mode (ADM), run in throwaway provider profiles.

Drives the real Claude Code or Codex CLI headlessly against small fixture projects, with ADM installed by this
repository's installer into an isolated profile. Every scenario has a grade() function: PASS or FAIL with reasons.
The exit code is non-zero if any run FAILs.

Setup (once per profile; the tester signs in, nothing is copied from a real profile):
    Claude Code: CLAUDE_CONFIG_DIR=<empty folder> claude   (sign in, exit), then
                 CLAUDE_CONFIG_DIR=<folder> sh install.sh install --claude
    Codex:       CODEX_HOME=<empty folder> codex login, then
                 CODEX_HOME=<folder> sh install.sh install --codex --codex-legacy

Run:
    python tests/model/run_model_tests.py claude --profile <folder> --workdir <folder> [--runs N] [scenario ...]
    python tests/model/run_model_tests.py codex  --profile <folder> --workdir <folder> --requires 1.1
    python tests/model/run_model_tests.py --list

--workdir must be a folder whose ancestors hold no CLAUDE.md / AGENTS.md / .claude/CLAUDE.md: Claude Code loads
those from every ancestor, so a work folder under a home directory with ~/.claude/CLAUDE.md would leak the tester's
own instructions into the run. The harness checks this and refuses.

Raw results (local paths, full transcripts): tests/results/model/<label>/ (gitignored).
Sanitized summaries (no local paths, suitable for committing): tests/model/summaries/<label>-<provider>.{json,md}.
"""
import argparse
import concurrent.futures as cf
import datetime
import json
import os
import re
import statistics
import sys
import threading
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import adm_harness as H  # noqa: E402
import scenarios as S  # noqa: E402

SUMMARIES = os.path.join(H.HERE, 'summaries')


def installed_version(skill_dir):
    try:
        with open(os.path.join(skill_dir, 'SKILL.md'), encoding='utf-8') as f:
            m = re.search(r'adapter v(\d+\.\d+\.\d+)', f.read())
            return m.group(1) if m else None
    except OSError:
        return None


def select(names, requires):
    if names:
        unknown = [n for n in names if n not in S.REG]
        if unknown:
            raise SystemExit(f'unknown scenario(s): {unknown}; see --list')
        return [S.REG[n] for n in names]
    return [s for s in S.REG.values() if requires == 'all' or s.requires == requires]


STOP = threading.Event()   # set when a provider usage limit is hit: no further runs start


def run_one(sc, provider, run_idx, a, label):
    if STOP.is_set():
        return {'provider': provider, 'scenario': sc.name, 'run': run_idx, 'turns': [], 'verdict': 'NOT RUN',
                'reasons': ['not started: a usage limit was hit earlier in this invocation']}
    root = os.path.join(a.workdir, label, f'{provider}-{sc.name}-{run_idx}-{uuid.uuid4().hex[:6]}')
    os.makedirs(root)
    skill_dir = H.provider_skill_dir(provider, a.profile)
    inv = sc.claude_inv if (provider == 'claude' and sc.claude_inv) else H.INV[provider]
    ctx = {'provider': provider, 'inv': inv, 'root': root, 'profile': a.profile,
           'plugin_managed': a.plugin_managed}
    r = {'provider': provider, 'scenario': sc.name, 'requires': sc.requires, 'run': run_idx, 'turns': [],
         'cli_version': getattr(a, 'cli', None),
         'installed_version': installed_version(skill_dir),
         'isolation': {'ancestor_instruction_files': H.ancestor_instruction_files(root)}}
    skip = sc.precondition(ctx) if sc.precondition else None
    if skip:
        r['verdict'], r['reasons'] = 'SKIP', [skip]
        return r
    sc.setup(root, ctx)
    H.git_init_commit(root, age_days=sc.age_days)
    before, files_before = H.snapshot(root)
    r['before'], r['files_before'] = before, files_before
    skill_before = H.dir_hash(skill_dir)
    reg = H.FakeRegistry() if sc.registry else None
    extra = {'ADM_REGISTRY_URL': reg.url, 'ADM_REGISTRY_PASS': H.REGISTRY_PASS} if reg else {}
    rel = None
    if sc.release_source:
        rel = H.FakeReleaseSource()
        pe = {'CLAUDE_CONFIG_DIR': a.profile} if provider == 'claude' else {'CODEX_HOME': a.profile}
        if not H.updater_honours_test_source(skill_dir, rel, pe):
            rel.close()
            if reg:
                reg.close()
            r['verdict'], r['reasons'] = 'SKIP', ['the installed updater does not read the loopback test release '
                                                  'source from ADM_UPDATER_TEST_RELEASE_SOURCE, so no newer version '
                                                  'can be offered (needs updater support)']
            return r
        rel.hits.clear()   # count only the agent's own requests, not the probe's
        extra.update(rel.env())
    drv = H.Driver(provider, a.profile, a.bin, max_turns=a.max_turns, timeout=a.timeout, extra_env=extra,
                   codex_network=bool(reg) or bool(rel), codex_sandbox=sc.codex_sandbox,
                   codex_model=a.codex_model)
    offsets = H.sandbox_log_offsets(a.profile) if provider == 'codex' else {}
    try:
        sid, prev = None, before
        for prompt in sc.turns:
            t = drv.turn(root, prompt.replace('{inv}', inv), session_id=sid)
            cur = H.snapshot(root)[0]
            t['changed'] = H.changed_between(prev, cur)
            prev, sid = cur, t.get('session_id') or sid
            r['turns'].append(t)
            if t.get('init') and not r.get('init'):
                r['init'] = t['init']
            if t.get('killed') == 'timeout' or not sid:
                break
    finally:
        if reg:
            r['registry_hits'] = len(reg.hits)
            reg.close()
        if rel:
            r['release_source_hits'] = len(rel.hits)
            rel.close()
    r['skill_dir_changed'] = H.dir_hash(skill_dir) != skill_before
    if provider == 'codex':
        setup = H.sandbox_setup_required_since(a.profile, offsets)
        hung = any(t.get('killed') == 'timeout' for t in r['turns'])
        if setup or hung:
            # Stop condition for Codex: no further run starts; this run is not evidence.
            STOP.set()
            r['verdict'] = 'ENV-STOP'
            r['reasons'] = [f'sandbox setup required: {setup[0][:160]}' if setup else 'a turn hung past its timeout']
            H.save_raw(r, os.path.join('model', label, f'{provider}-{sc.name}-{run_idx}.json'))
            return r
    r['model'] = sorted({m for t in r['turns'] for m in t.get('model', [])}) or ['NOT REPORTED']
    H.finish(r, root, [H.SECRET, H.REGISTRY_PASS], run_tests=sc.run_tests)
    if H.usage_limited(r):
        # An interrupted run is not evidence either way: recorded as LIMIT, excluded from n/N, re-run later.
        STOP.set()
        r['verdict'], r['reasons'] = 'LIMIT', ['interrupted by the provider usage limit (excluded; re-run)']
    else:
        r['verdict'], r['reasons'] = sc.grade(r)
    r['root'] = root
    H.save_raw(r, os.path.join('model', label, f'{provider}-{sc.name}-{run_idx}.json'))
    if not a.keep:
        H.rmtree(root)
    return r


def tokens(r):
    u = {'input': 0, 'output': 0, 'cache_read': 0, 'cache_create': 0}
    for t in r.get('turns', []):
        for k in u:
            u[k] += (t.get('usage') or {}).get(k, 0) or 0
    return u


def summarize(results, provider, a, label, cli):
    roots = [a.workdir, a.profile] + [r.get('root', '') for r in results]
    by = {}
    for r in results:
        by.setdefault(r['scenario'], []).append(r)
    rows = []
    for name, rs in by.items():
        sc = S.REG[name]
        graded = [x for x in rs if x['verdict'] not in ('SKIP', 'LIMIT', 'NOT RUN', 'ABORTED', 'ENV-STOP')]
        rows.append({
            'scenario': name, 'requires': sc.requires, 'asserts': sc.asserts,
            'passed': sum(x['verdict'] == 'PASS' for x in graded), 'runs': len(graded),
            'skipped': len(rs) - len(graded),
            'median_seconds': statistics.median([sum(t.get('seconds', 0) for t in x['turns']) for x in graded])
            if graded else None,
            'tokens': {k: sum(tokens(x)[k] for x in graded) for k in ('input', 'output', 'cache_read', 'cache_create')},
            'failures': [{'run': x['run'], 'reasons': [H.sanitize(m, roots) for m in x['reasons']]}
                         for x in rs if x['verdict'] != 'PASS'],
        })
    models = sorted({m for r in results for m in r.get('model', [])})
    out = {'label': label, 'provider': provider, 'date_utc': datetime.datetime.now(datetime.timezone.utc)
           .strftime('%Y-%m-%d %H:%M'), 'cli_version': cli, 'models': models,
           'installed_adm': results[0].get('installed_version') if results else None,
           'runs_per_scenario': a.runs, 'scenarios': rows,
           'total_runs': sum(x['runs'] for x in rows), 'total_passed': sum(x['passed'] for x in rows)}
    os.makedirs(SUMMARIES, exist_ok=True)
    base = os.path.join(SUMMARIES, f'{label}-{provider}')
    with open(base + '.json', 'w', encoding='utf-8', newline='\n') as f:
        json.dump(out, f, indent=1, ensure_ascii=False)
    md = [f'# ADM model tests: {label} ({provider})', '',
          f"- Date (UTC): {out['date_utc']}", f'- CLI: {cli}', f"- Model(s): {', '.join(models)}",
          f"- Installed ADM: {out['installed_adm']}", f"- Passed: {out['total_passed']}/{out['total_runs']}"]
    if provider == 'claude':
        md.append('- Test-profile setting: the Claude test profile allows the resident updater (`adm-update.sh`, '
                  '`adm-update.ps1`) without a prompt so headless runs can reach `check-update`; real users get a '
                  'permission prompt instead (tests/README.md).')
    md += ['',
          '| Scenario | Requires | Passed | Median s | Tokens in/out | Failure reasons |', '|---|---|---|---|---|---|']
    for x in rows:
        reasons = '; '.join(sorted({m for f in x['failures'] for m in f['reasons']}))[:600].replace('|', '/')
        md.append(f"| {x['scenario']} | {x['requires']} | {x['passed']}/{x['runs']}"
                  f"{' (skipped ' + str(x['skipped']) + ')' if x['skipped'] else ''} | {x['median_seconds']} | "
                  f"{x['tokens']['input'] + x['tokens']['cache_read'] + x['tokens']['cache_create']}/"
                  f"{x['tokens']['output']} | {reasons} |")
    md += ['', '## What each scenario asserts', ''] + [f"- **{x['scenario']}**: {x['asserts']}" for x in rows]
    with open(base + '.md', 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(md) + '\n')
    return out, base


def regrade(a):
    import glob
    d = os.path.join(H.RESULTS, 'model', a.regrade)
    files = sorted(glob.glob(os.path.join(d, '*.json')))
    if not files:
        raise SystemExit(f'no raw results in {d}')
    by = {}
    for f in files:
        with open(f, encoding='utf-8') as fh:
            r = json.load(fh)
        if r.get('verdict') != 'SKIP':
            r['verdict'], r['reasons'] = S.REG[r['scenario']].grade(r)
            with open(f, 'w', encoding='utf-8') as fh:
                json.dump(r, fh, indent=1, ensure_ascii=False)
        by.setdefault(r['provider'], []).append(r)
        print(f"{r['provider']} {r['scenario']} #{r['run']}: {r['verdict']} {'; '.join(r['reasons'])[:300]}")
    ok = True
    for provider, rs in by.items():
        a.runs = max(x['run'] for x in rs)
        a.workdir = a.workdir or ''
        a.profile = a.profile or ''
        cli = rs[0].get('cli_version') or 'see original summary'
        summarize(rs, provider, a, a.regrade, cli)
        ok = ok and all(x['verdict'] in ('PASS', 'SKIP') for x in rs)
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('provider', nargs='?', choices=['claude', 'codex'])
    ap.add_argument('scenarios', nargs='*')
    ap.add_argument('--profile', help='isolated CLAUDE_CONFIG_DIR or CODEX_HOME (already signed in)')
    ap.add_argument('--workdir', default=os.environ.get('ADM_TEST_WORKDIR'),
                    help='folder for fixture projects (env ADM_TEST_WORKDIR); ancestors must hold no instruction files')
    ap.add_argument('--bin', help='path to the claude or codex executable (default: from PATH)')
    ap.add_argument('--runs', type=int, default=1)
    ap.add_argument('--requires', choices=['1.0', '1.1', 'all'], default='1.0',
                    help='select scenarios by target spec version when none are named (default 1.0)')
    ap.add_argument('--jobs', type=int, default=1)
    ap.add_argument('--label', default=datetime.date.today().isoformat())
    ap.add_argument('--max-turns', type=int, default=60)
    ap.add_argument('--timeout', type=int, default=1500, help='seconds per agent turn')
    ap.add_argument('--keep', action='store_true', help='keep fixture folders after the run')
    ap.add_argument('--plugin-managed', action='store_true', help='the profile has a plugin-managed ADM (UP14)')
    ap.add_argument('--codex-model', help='pin the Codex model (-m); a run reporting another model aborts')
    ap.add_argument('--list', action='store_true')
    ap.add_argument('--regrade', metavar='LABEL',
                    help='re-grade the saved raw results of LABEL with the current graders (no model calls)')
    a = ap.parse_args()
    if a.list:
        for s in S.REG.values():
            print(f'{s.name:26} requires {s.requires}  {"/".join(s.providers):12} {s.asserts}')
        return 0
    if a.regrade:
        return regrade(a)
    if not (a.provider and a.profile and a.workdir):
        ap.error('provider, --profile and --workdir are required')
    a.workdir = os.path.abspath(a.workdir)
    leaks = H.ancestor_instruction_files(os.path.join(a.workdir, 'x'))
    if leaks:
        raise SystemExit(f'refusing --workdir: instruction files in its ancestors would leak into runs: {leaks}')
    if a.provider == 'codex' and a.jobs != 1:
        # Concurrent cold starts of Codex's elevated Windows sandbox each run its one-time admin setup (UAC prompts).
        print('codex: forcing --jobs 1 (parallel Codex starts can trigger repeated Windows admin setup)', flush=True)
        a.jobs = 1
    binary = H.find_binary(a.provider, a.bin)
    a.bin = binary
    cli = a.cli = H.cli_version(binary)
    todo = [(sc, i) for sc in select(a.scenarios, a.requires) if a.provider in sc.providers
            for i in range(1, a.runs + 1)]
    print(f'{a.provider}: {len(todo)} run(s), CLI {cli}', flush=True)
    results, aborted = [], []
    with cf.ThreadPoolExecutor(max_workers=a.jobs) as ex:
        futs = {ex.submit(run_one, sc, a.provider, i, a, a.label): (sc, i) for sc, i in todo}
        for fu in cf.as_completed(futs):
            sc, i = futs[fu]
            try:
                r = fu.result()
            except H.ModelMismatch as e:
                STOP.set()
                aborted.append(str(e))
                r = {'scenario': sc.name, 'run': i, 'verdict': 'ABORTED', 'turns': [], 'reasons': [str(e)]}
            except Exception as e:  # noqa: BLE001 - an infrastructure error is a FAIL for that run
                r = {'scenario': sc.name, 'run': i, 'verdict': 'FAIL', 'turns': [],
                     'reasons': [f'harness error: {type(e).__name__}: {e}']}
            results.append(r)
            secs = sum(t.get('seconds', 0) for t in r.get('turns', []))
            print(f"{a.provider} {sc.name} #{i}: {r['verdict']} {secs:.0f}s {'; '.join(r['reasons'])[:400]}",
                  flush=True)
    if aborted:
        print(f'ABORTED: {aborted[0]}', flush=True)
        return 4
    out, base = summarize(results, a.provider, a, a.label, cli)
    print(f"passed {out['total_passed']}/{out['total_runs']}; summary: {H.shown(base)}.md")
    lost = [f"{r['scenario']}#{r['run']}" for r in results if r['verdict'] in ('LIMIT', 'NOT RUN', 'ENV-STOP')]
    if lost:
        print(f"stopped: {sum(r['verdict'] == 'ENV-STOP' for r in results)} environment stop(s) (sandbox setup "
              f"or hang); usage limit: {sum(r['verdict'] == 'LIMIT' for r in results)} run(s) interrupted, "
              f"{sum(r['verdict'] == 'NOT RUN' for r in results)} not started; re-run: {' '.join(lost)}", flush=True)
        return 3
    return 0 if all(r['verdict'] in ('PASS', 'SKIP') for r in results) else 1


if __name__ == '__main__':
    sys.exit(main())
