"""Release tooling for Autonomous Delivery Mode (ADM). Standard library only.

    python tests/release_check.py build   [--ref HEAD] [--out dist]
        Builds the release assets from a git ref: <dist>-v<version>.zip, .tar.gz and SHA256SUMS.

    python tests/release_check.py check   [--assets dist] [--ci-commit SHA] [--private-patterns FILE] [--offline]
        The release gate. It refuses to pass unless every check passes:
          - VERSION, CHANGELOG and the README install commands name the same version;
          - for 1.0.x releases, skill/adm is byte-identical to v1.0.0 (git tree hash and file hashes);
          - no privacy or secret patterns in the tracked files, the whole git history (contents, messages,
            author and committer e-mail addresses), the release archives and, with --ci-commit, the CI logs;
          - with --ci-commit, every CI workflow run for that commit completed successfully.
        --offline skips the checks that need the GitHub CLI (CI status and logs) and says so: it never passes a
        full release check. Private patterns (names, paths) are read from a local file that is never committed.

    python tests/release_check.py doctest [--assets dist] [--live]
        Runs the README Quick Start commands literally in a throwaway home folder. Without --live, the assets are
        served from 127.0.0.1 and the only change to the commands is the download address. It also checks that a
        tampered archive is refused. With --live the commands run unchanged against the published release.
"""
import argparse
import hashlib
import http.server
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import threading
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
DIST = 'autonomous-delivery-mode'
SLUG = 'Darjjj/autonomous-delivery-mode'
DOWNLOAD_PREFIX = f'https://github.com/{SLUG}/releases/download'
# Releases whose skill folder must not change, and the tag it must match.
SKILL_FROZEN = {'1.0.': 'v1.0.0'}
REQUIRED_WORKFLOWS = ('installer-tests', 'doc-test')

# Generic patterns. Private names belong in the --private-patterns file, never here.
SECRET_PATTERNS = [
    ('GitHub token', r'\b(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})'),
    ('AWS access key', r'\bAKIA[0-9A-Z]{16}\b'),
    ('private key', r'-----BEGIN [A-Z ]*PRIVATE KEY-----'),
    ('OpenAI-style key', r'\bsk-(proj-|live-)?[A-Za-z0-9_-]{32,}'),
    ('Anthropic key', r'\bsk-ant-[A-Za-z0-9_-]{20,}'),
    ('Slack token', r'\bxox[abprs]-[A-Za-z0-9-]{10,}'),
    ('Google API key', r'\bAIza[0-9A-Za-z_-]{35}\b'),
]
PRIVACY_PATTERNS = [
    ('e-mail address', r'[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'),
    ('Windows user folder', r'(?i)\b[a-z]:[\\/]+users[\\/]+[a-z0-9._ -]+'),
    ('macOS user folder', r'/Users/[A-Za-z0-9._-]+'),
    ('Linux home folder', r'/home/[A-Za-z0-9._-]+'),
]
# Generic, non-identifying values that the patterns above may match.
ALLOWED = [
    r'@users\.noreply\.github\.com', r'noreply@anthropic\.com', r'@example\.(com|org)', r'\bgit@github\.com',
    r'(?i)users[\\/]+(runner~1|runner|runneradmin|you|your-name|name|username|<you>|public|default)\b',
    r'/Users/(you|runner|name|username)\b', r'/home/(runner|you|user|name|username)\b',
    r'@v\d', r'@\{', r'actions/[a-z-]+@', r'@[0-9a-f]{7,}',
    # Fictional inputs of the summary sanitizer's own test (tests/model/test_graders.py).
    r'\ba\.b@c\.org\b', r'(?i)users[\\/]+someone\b', r'/home/bob\b',
]


def say(*a):
    print(*a, flush=True)


def git(*args, check=True):
    r = subprocess.run(['git', '-C', str(REPO)] + list(args), capture_output=True)
    if check and r.returncode != 0:
        raise SystemExit(f'git {" ".join(args)} failed: {r.stderr.decode(errors="replace")}')
    return r.stdout


def version():
    return (REPO / 'VERSION').read_text(encoding='utf-8').strip()


def sha256(data):
    return hashlib.sha256(data).hexdigest()


# -- build ------------------------------------------------------------------------------------------------------
def build(ref, out):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    ver = git('show', f'{ref}:VERSION').decode().strip()
    top = f'{DIST}-v{ver}'
    names = []
    for fmt, ext in (('zip', 'zip'), ('tar.gz', 'tar.gz')):
        target = out / f'{top}.{ext}'
        git('archive', f'--format={fmt}', f'--prefix={top}/', '-o', str(target), ref)
        names.append(target)
    sums = ''.join(f'{sha256(p.read_bytes())}  {p.name}\n' for p in names)
    (out / 'SHA256SUMS').write_text(sums, encoding='utf-8', newline='\n')
    say(f'built v{ver} from {ref}:')
    say(sums.rstrip())
    return ver, names


# -- check ------------------------------------------------------------------------------------------------------
class Gate:
    def __init__(self):
        self.failed = []

    def result(self, name, ok, detail=''):
        say(f'{"PASS" if ok else "FAIL"}  {name}{": " + detail if detail else ""}')
        if not ok:
            self.failed.append(name)


def load_private(path):
    pats = []
    if path and Path(path).is_file():
        for line in Path(path).read_text(encoding='utf-8').splitlines():
            line = line.strip()
            if line and not line.startswith('#'):
                pats.append(('private pattern', re.escape(line) if not line.startswith('re:') else line[3:]))
    return pats


def find_hits(text, patterns, where):
    """Findings for every pattern match, except generic matches covered by an ALLOWED pattern."""
    hits = []
    for label, pat in patterns:
        flags = re.IGNORECASE if label == 'private pattern' else 0
        for m in re.finditer(pat, text, flags):
            if label != 'private pattern':
                lo = max(0, m.start() - 30)
                ctx = text[lo:m.end() + 30]
                if any(a.start() + lo < m.end() and a.end() + lo > m.start()
                       for al in ALLOWED for a in re.finditer(al, ctx)):
                    continue
            hits.append(f'{where}: {label}: {m.group(0)[:60]!r}')
    return hits


def scan_text(text, patterns, where):
    return find_hits(text, patterns, where)


def check(args):
    gate = Gate()
    ver = version()
    say(f'Release check for v{ver} (HEAD {git("rev-parse", "--short", "HEAD").decode().strip()})')

    # 1. Version consistency.
    changelog = (REPO / 'CHANGELOG.md').read_text(encoding='utf-8')
    top = re.search(r'(?m)^## (\d+\.\d+\.\d+)', changelog)
    gate.result('CHANGELOG top entry matches VERSION', bool(top) and top.group(1) == ver,
                f'CHANGELOG {top.group(1) if top else "none"}, VERSION {ver}')
    readme = (REPO / 'README.md').read_text(encoding='utf-8')
    pinned = set(re.findall(r"\$v='(\d+\.\d+\.\d+)'|\bv=(\d+\.\d+\.\d+);", readme))
    pinned = {a or b for a, b in pinned}
    gate.result('README install commands name VERSION', pinned == {ver}, f'README pins {sorted(pinned) or "nothing"}')

    # 2. Frozen skill folder.
    frozen = next((tag for prefix, tag in SKILL_FROZEN.items() if ver.startswith(prefix)), None)
    if frozen:
        base = git('rev-parse', f'{frozen}:skill/adm', check=False).decode().strip()
        head = git('rev-parse', 'HEAD:skill/adm').decode().strip()
        dirty = git('status', '--porcelain', '--', 'skill/adm').decode().strip()
        gate.result(f'skill/adm byte-identical to {frozen} (git tree)', bool(base) and base == head and not dirty,
                    f'{frozen} {base[:12] or "missing"}, HEAD {head[:12]}{", working tree differs" if dirty else ""}')
        files = git('ls-tree', '-r', '--name-only', f'{frozen}', '--', 'skill/adm', check=False).decode().split()
        same = bool(files)
        for f in files:
            if sha256(git('show', f'{frozen}:{f}')) != sha256((REPO / f).read_bytes()):
                same = False
                say(f'      differs: {f}')
        cur = sorted(str(p.relative_to(REPO)).replace('\\', '/') for p in (REPO / 'skill/adm').rglob('*') if p.is_file())
        gate.result(f'skill/adm file hashes equal {frozen}', same and cur == sorted(files), f'{len(files)} files')
    else:
        say(f'INFO  skill/adm may change in v{ver} (no frozen baseline); checking its contents instead')
    skill_checks(gate, ver)

    patterns = SECRET_PATTERNS + PRIVACY_PATTERNS + load_private(args.private_patterns)
    if not args.private_patterns or not Path(args.private_patterns).is_file():
        say('NOTE  no private pattern file given: only the generic privacy patterns were used')

    # 3. Tracked files.
    hits = []
    for rel in git('ls-files').decode().splitlines():
        p = REPO / rel
        if p.is_file():
            hits += scan_text(p.read_bytes().decode('utf-8', errors='replace'), patterns, rel)
    gate.result('privacy and secret scan: tracked files', not hits, f'{len(hits)} finding(s)')
    for h in hits[:40]:
        say('      ' + h)

    # 4. Git history: every version of every file, messages and identities.
    if args.no_history:
        say('SKIP  git history scan (--no-history)')
    else:
        # Everything that publishing HEAD makes public: every commit reachable from it, with full diffs.
        hist = git('log', 'HEAD', '-p', '--no-color', '--format=commit %H%n%an%n%cn%n%B').decode('utf-8', errors='replace')
        hits = scan_text(hist, patterns, 'history')
        idents = set(git('log', 'HEAD', '--format=%ae%n%ce').decode().split())
        bad = sorted(i for i in idents if not re.search(r'(@users\.noreply\.github\.com|^noreply@github\.com)$', i))
        gate.result('privacy and secret scan: git history', not hits, f'{len(hits)} finding(s)')
        for h in hits[:40]:
            say('      ' + h)
        gate.result('commit identities are GitHub noreply addresses', not bad, f'{len(bad)} other address(es)')

    # 5. Release archives.
    assets = Path(args.assets) if args.assets else None
    if assets and assets.is_dir():
        hits = []
        sums = (assets / 'SHA256SUMS').read_text(encoding='utf-8') if (assets / 'SHA256SUMS').is_file() else ''
        for a in sorted(assets.glob(f'{DIST}-v*')):
            ok_sum = f'{sha256(a.read_bytes())}  {a.name}' in sums
            gate.result(f'SHA256SUMS lists {a.name}', ok_sum)
            for name, data in archive_members(a):
                hits += scan_text(data.decode('utf-8', errors='replace'), patterns, f'{a.name}:{name}')
                if '/skill/adm/' in name and frozen:
                    rel = name.split('/', 1)[1]
                    if sha256(data) != sha256(git('show', f'{frozen}:{rel}', check=False)):
                        hits.append(f'{a.name}:{name}: skill file differs from {frozen}')
        gate.result('privacy and secret scan: release archives', not hits, f'{len(hits)} finding(s)')
        for h in hits[:40]:
            say('      ' + h)
    else:
        gate.result('release archives present', False, f'no assets folder ({args.assets})')

    # 6. CI status and logs.
    if args.offline:
        say('SKIP  CI status and CI log scan (--offline). An offline run is never a complete release check.')
    else:
        sha = args.ci_commit or git('rev-parse', 'HEAD').decode().strip()
        r = subprocess.run(['gh', 'run', 'list', '--repo', SLUG, '--commit', sha, '--limit', '50',
                            '--json', 'databaseId,workflowName,status,conclusion'], capture_output=True, text=True)
        if r.returncode != 0:
            gate.result('CI status', False, f'gh failed: {r.stderr.strip()[:200]}')
        else:
            runs = json.loads(r.stdout)
            latest = {}
            for run in runs:          # newest first
                latest.setdefault(run['workflowName'], run)
            for wf in REQUIRED_WORKFLOWS:
                run = latest.get(wf)
                gate.result(f'CI {wf} succeeded for {sha[:12]}',
                            bool(run) and run['status'] == 'completed' and run['conclusion'] == 'success',
                            f'run {run["databaseId"]} {run["status"]}/{run["conclusion"]}' if run else 'no run')
            hits = []
            for run in latest.values():
                lr = subprocess.run(['gh', 'run', 'view', str(run['databaseId']), '--repo', SLUG, '--log'],
                                    capture_output=True, text=True, encoding='utf-8', errors='replace')
                hits += scan_text(lr.stdout, SECRET_PATTERNS + load_private(args.private_patterns), f'CI run {run["databaseId"]}')
            gate.result('secret and private-pattern scan: CI logs', not hits, f'{len(latest)} run(s), {len(hits)} finding(s)')
            for h in hits[:40]:
                say('      ' + h)

    say('')
    if gate.failed:
        say(f'RELEASE CHECK: FAIL ({len(gate.failed)}): ' + '; '.join(gate.failed))
        return 1
    if args.offline:
        say('OFFLINE SUBSET: PASS (CI status and CI logs were not checked; this is not a release check)')
        return 0
    say('RELEASE CHECK: PASS')
    return 0


REQUIRED_SKILL_FILES = ['SKILL.md', 'agents/openai.yaml', 'references/ADM-SPEC.md', 'references/ADM-RECORD-FORMAT.md']
REQUIRED_SKILL_FILES_11 = ['references/ADM-COMMANDS.md', 'tools/adm-update.sh', 'tools/adm-update.ps1']


def frontmatter_version(path):
    m = re.search(r'(?m)^version: (\d+\.\d+\.\d+)', path.read_text(encoding='utf-8')) if path.is_file() else None
    return m.group(1) if m else ''


def skill_checks(gate, ver):
    """The skill folder's manifest, manual-only flags, versions and packaging, for every release."""
    skill = REPO / 'skill/adm'
    need = REQUIRED_SKILL_FILES + ([] if ver.startswith('1.0.') else REQUIRED_SKILL_FILES_11)
    missing = [f for f in need if not (skill / f).is_file()]
    gate.result('skill/adm has every required file', not missing, ', '.join(missing) or f'{len(need)} files')
    links = [str(p) for p in skill.rglob('*') if p.is_symlink()]
    gate.result('skill/adm contains no links', not links, ', '.join(links))
    text = (skill / 'SKILL.md').read_text(encoding='utf-8') if (skill / 'SKILL.md').is_file() else ''
    yaml = (skill / 'agents/openai.yaml').read_text(encoding='utf-8') if (skill / 'agents/openai.yaml').is_file() else ''
    gate.result('manual-only flags (Claude Code and Codex) and skill name',
                bool(re.search(r'(?m)^disable-model-invocation: true\s*$', text)) and bool(re.search(r'(?m)^name: adm\s*$', text))
                and bool(re.search(r'(?m)^\s+allow_implicit_invocation: false\s*$', yaml)))
    spec = frontmatter_version(skill / 'references/ADM-SPEC.md')
    gate.result('specification major version equals the package major version', spec.split('.')[0] == ver.split('.')[0],
                f'spec {spec or "missing"}, package {ver}')
    for f in ('references/ADM-RECORD-FORMAT.md', 'references/ADM-COMMANDS.md'):
        if (skill / f).is_file():
            v = frontmatter_version(skill / f)
            gate.result(f'{f} has major version {spec.split(".")[0]}', v.split('.')[0] == spec.split('.')[0], v or 'no version')
    plugin = REPO / 'skill/.claude-plugin/plugin.json'
    if plugin.is_file():
        pv = json.loads(plugin.read_text(encoding='utf-8')).get('version')
        gate.result('Claude Code plugin version equals VERSION (plugin users only get an update when it changes)',
                    pv == ver, f'plugin.json {pv}, VERSION {ver}')
        for mp in (REPO / '.claude-plugin/marketplace.json', REPO / '.agents/plugins/marketplace.json'):
            if mp.is_file():
                entries = json.loads(mp.read_text(encoding='utf-8')).get('plugins', [])
                gate.result(f'{mp.relative_to(REPO).as_posix()} declares no plugin version of its own',
                            all('version' not in e for e in entries))
        codex = REPO / '.agents/plugins/marketplace.json'
        if codex.is_file():
            pol = [e.get('policy', {}).get('installation') for e in json.loads(codex.read_text(encoding='utf-8')).get('plugins', [])]
            gate.result('Codex plugin distribution stays NOT_AVAILABLE', pol and all(x == 'NOT_AVAILABLE' for x in pol), str(pol))
        gate.result('no Codex plugin manifest is shipped', not (REPO / 'skill/.codex-plugin').exists())
    if not ver.startswith('1.0.'):
        for f, needle in (('install.sh', 'skill/adm/tools/adm-update.sh'), ('install.ps1', 'skill\\adm\\tools\\adm-update.ps1')):
            gate.result(f'{f} runs the resident updater for its release folder', needle in (REPO / f).read_text(encoding='utf-8'))
    files = sorted(p for p in skill.rglob('*') if p.is_file())
    tree = git('rev-parse', 'HEAD:skill/adm').decode().strip()
    say(f'INFO  skill/adm at HEAD: git tree {tree}; {len(files)} files:')
    for p in files:
        say(f'      {sha256(p.read_bytes())}  {p.relative_to(REPO).as_posix()}')


def archive_members(path):
    if path.name.endswith('.zip'):
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                if not i.is_dir():
                    yield i.filename, z.read(i)
    else:
        with tarfile.open(path, 'r:gz') as t:
            for m in t.getmembers():
                if m.isfile():
                    yield m.name, t.extractfile(m).read()


# -- doctest ----------------------------------------------------------------------------------------------------
def readme_blocks():
    """{marker: code} for every fenced block that follows an <!-- doctest:NAME --> comment in README.md."""
    text = (REPO / 'README.md').read_text(encoding='utf-8')
    out = {}
    for m in re.finditer(r'<!-- doctest:([a-z-]+) -->\s*\n```[a-z]*\n(.*?)\n```', text, re.S):
        out[m.group(1)] = m.group(2)
    return out


class Serve:
    def __init__(self, root):
        root = Path(root)

        class H(http.server.SimpleHTTPRequestHandler):
            def __init__(self, *a, **k):
                super().__init__(*a, directory=str(root), **k)

            def log_message(self, *_a):
                pass

        self.httpd = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H)
        self.url = f'http://127.0.0.1:{self.httpd.server_address[1]}'
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()


def run_block(kind, code, home, tmp):
    env = dict(os.environ)
    for k in ('CLAUDE_CONFIG_DIR', 'CODEX_HOME'):
        env.pop(k, None)
    if kind == 'windows':
        env['USERPROFILE'] = str(home)
        env['TEMP'] = env['TMP'] = str(tmp)
        cmd = ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', code]
    else:
        env['HOME'] = str(home)
        env['TMPDIR'] = str(tmp)
        cmd = [os.environ.get('ADM_DOCTEST_SHELL', 'sh'), '-c', code]
    r = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=600, cwd=str(tmp))
    return r.returncode, r.stdout + r.stderr


def verify_install(kind, home, tmp, ver):
    """Runs verify with the checked-out installer of the same version (where `mktemp -d` unpacked the download
    differs between systems, so the unpacked copy isn't searched for)."""
    if (REPO / 'VERSION').read_text(encoding='utf-8').strip() != ver:
        return 1, 'the checkout is not the version under test'
    pkg = REPO / ('install.ps1' if kind == 'windows' else 'install.sh')
    if kind == 'windows':
        code = f"& '{pkg}' verify -HomeDir '{home}'"
        return run_block('windows', code, home, tmp)
    return run_block('unix', f"sh '{pkg.as_posix()}' verify", home, tmp)


def doctest(args):
    blocks = readme_blocks()
    kind = os.environ.get('ADM_DOCTEST_KIND') or ('windows' if os.name == 'nt' else 'unix')
    ver = version()
    failures = []
    for name in (f'install-{kind}', f'update-{kind}'):
        if name not in blocks:
            failures.append(f'README has no <!-- doctest:{name} --> block')
    if failures:
        say('\n'.join(failures))
        return 1
    server = None
    try:
        if not args.live:
            served = Path(tempfile.mkdtemp(prefix='adm-doctest-srv-'))
            (served / 'download' / f'v{ver}').mkdir(parents=True)
            for f in Path(args.assets).iterdir():
                shutil.copy2(f, served / 'download' / f'v{ver}' / f.name)
            server = Serve(served)

        def adapt(code):
            if args.live:
                return code
            assert DOWNLOAD_PREFIX in code, 'the README command does not use the official download address'
            return code.replace(DOWNLOAD_PREFIX, server.url + '/download')

        # 1. Fresh install, exactly as written (apart from the download address in local mode).
        work = Path(tempfile.mkdtemp(prefix='adm-doctest-'))
        home, tmp = work / 'home', work / 'tmp'
        (home / '.claude').mkdir(parents=True)
        tmp.mkdir()
        rc, out = run_block(kind, adapt(blocks[f'install-{kind}']), home, tmp)
        say(out)
        ok = rc == 0 and (home / '.claude/skills/adm/.adm-install').is_file()
        vrc, vout = verify_install(kind, home, tmp, ver) if ok else (1, '')
        ok = ok and vrc == 0 and 'VERIFY: PASS' in vout
        say(f'{"PASS" if ok else "FAIL"}  Quick Start install ({kind}, {"live" if args.live else "local assets"})')
        if not ok:
            failures.append('install')
            say(vout)
        # 2. The update command on the same home: nothing to do, still verified.
        rc, out = run_block(kind, adapt(blocks[f'update-{kind}']), home, tmp)
        say(out)
        ok = rc == 0 and ('up to date' in out)
        say(f'{"PASS" if ok else "FAIL"}  Quick Start update ({kind})')
        if not ok:
            failures.append('update')
        # 3. A tampered archive is refused and nothing is installed (local mode only).
        if not args.live:
            arch = served / 'download' / f'v{ver}' / f'{DIST}-v{ver}.{"zip" if kind == "windows" else "tar.gz"}'
            data = bytearray(arch.read_bytes())
            data[len(data) // 2] ^= 0xFF
            arch.write_bytes(bytes(data))
            work2 = Path(tempfile.mkdtemp(prefix='adm-doctest-'))
            home2, tmp2 = work2 / 'home', work2 / 'tmp'
            (home2 / '.claude').mkdir(parents=True)
            tmp2.mkdir()
            rc, out = run_block(kind, adapt(blocks[f'install-{kind}']), home2, tmp2)
            say(out)
            ok = rc != 0 and not (home2 / '.claude/skills/adm').exists()
            say(f'{"PASS" if ok else "FAIL"}  Quick Start refuses a tampered archive ({kind})')
            if not ok:
                failures.append('tampered archive accepted')
    finally:
        if server:
            server.close()
    say('DOCTEST: ' + ('PASS' if not failures else 'FAIL: ' + ', '.join(failures)))
    return 1 if failures else 0


def notes():
    """Release notes: the CHANGELOG section for VERSION, then how to install and verify."""
    ver = version()
    text = (REPO / 'CHANGELOG.md').read_text(encoding='utf-8')
    m = re.search(r'(?ms)^## ' + re.escape(ver) + r'\b[^\n]*\n(.*?)(?=^## |\Z)', text)
    body = m.group(1).strip() if m else ''
    frozen = next((tag for prefix, tag in SKILL_FROZEN.items() if ver.startswith(prefix)), None)
    tree = git('rev-parse', 'HEAD:skill/adm').decode().strip()
    skill_line = (f'- The skill folder (`skill/adm`) is byte-identical to the one in {frozen}.' if frozen else
                  f'- The skill folder (`skill/adm`) has git tree hash `{tree}`.')
    update_line = ('Already on v1.0.0? Run the README\'s update command once; it recognizes your installation. From v1.0.1 on, '
                   'updating is one command: `install.ps1 update -FromRelease` or `sh install.sh update --from-release`.'
                   if frozen else
                   'Already installed? Run `/adm update` (`$adm update` in Codex), the resident updater '
                   '(`adm-update update`), or the README\'s one-command update; it recognizes copies installed by every '
                   'earlier release.')
    print(f"""ADM {ver}: an opt-in, manual-only delivery methodology skill for Claude Code (`/adm`) and Codex (`$adm`).

> ADM is an independent, community-developed skill. It is not an official Anthropic or OpenAI product and is not
> affiliated with or endorsed by either company.

{body}

## Install or update
Follow the Quick Start in the [README](https://github.com/{SLUG}#quick-start). It downloads the archive and
`SHA256SUMS`, stops if the checksum does not match, and never pipes a script into a shell. Start a **new** session
afterwards.

{update_line}

## Verify the files
- `SHA256SUMS` lists the SHA-256 of both archives.
- The archives were built from tag `v{ver}` by GitHub Actions, with a build provenance attestation. With the
  GitHub CLI: `gh attestation verify autonomous-delivery-mode-v{ver}.zip --repo {SLUG} --signer-workflow
  {SLUG}/.github/workflows/release.yml --source-ref refs/tags/v{ver}`.
{skill_line}""")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    b = sub.add_parser('build')
    b.add_argument('--ref', default='HEAD')
    b.add_argument('--out', default='dist')
    c = sub.add_parser('check')
    c.add_argument('--assets', default='dist')
    c.add_argument('--ci-commit')
    c.add_argument('--private-patterns', default=os.path.expanduser('~/.adm-release-private-patterns.txt'))
    c.add_argument('--offline', action='store_true')
    c.add_argument('--no-history', action='store_true')
    sub.add_parser('notes')
    d = sub.add_parser('doctest')
    d.add_argument('--assets', default='dist')
    d.add_argument('--live', action='store_true')
    a = ap.parse_args()
    if a.cmd == 'build':
        build(a.ref, a.out)
        return 0
    if a.cmd == 'check':
        return check(a)
    if a.cmd == 'notes':
        return notes()
    return doctest(a)


if __name__ == '__main__':
    sys.exit(main())
