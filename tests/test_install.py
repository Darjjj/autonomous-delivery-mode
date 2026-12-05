"""Installer tests for Autonomous Delivery Mode (ADM).

Runs the real installer against throwaway home folders and checks, by hashing every file before and after, that
it only ever touches the adm skill folders. No model calls and no real configuration are used. The update tests
use a local release source on 127.0.0.1 (the installer's test-only --test-release-source parameter), so nothing
is downloaded from the internet.

    python tests/test_install.py                      # shell installer (sh install.sh)
    ADM_INSTALLER=ps1  python tests/test_install.py   # Windows PowerShell 5.1 (install.ps1)
    ADM_INSTALLER=pwsh python tests/test_install.py   # PowerShell 7 (install.ps1)

ADM_INSTALLER_DIR=<folder> runs the tests against the installers in another folder (for example the v1.0.0
installers, to show that a regression test fails before its fix).
"""
import hashlib
import http.server
import io
import json
import os
import re
import shutil
import socket
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import unittest
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
KIND = os.environ.get('ADM_INSTALLER', 'sh')
INSTALLERS = Path(os.environ.get('ADM_INSTALLER_DIR') or REPO)
PKG_FILES = ['SKILL.md', 'agents/openai.yaml', 'references/ADM-RECORD-FORMAT.md', 'references/ADM-SPEC.md']
PKG_VERSION = (REPO / 'VERSION').read_text(encoding='utf-8').strip()
DIST = 'autonomous-delivery-mode'
WINDOWS = os.name == 'nt'
PS_FLAGS = {'--claude': '-Claude', '--codex': '-Codex', '--codex-legacy': '-CodexLegacy', '--force': '-Force',
            '--dry-run': '-DryRun', '--allow-major': '-AllowMajor', '--from-release': '-FromRelease',
            '--from-zip': '-FromZip', '--sha256': '-Sha256', '--test-release-source': '-TestReleaseSource',
            '--test-fault': '-TestFault', '--test-gh': '-TestGh', '--test-block-network': '-TestBlockNetwork'}


def _rm(path):
    def onerr(func, p, _exc):
        os.chmod(p, stat.S_IWRITE)
        func(p)
    # Remove links (including Windows junctions) as links, never what they point to.
    for dirpath, dirnames, filenames in os.walk(path):
        for d in list(dirnames):
            full = os.path.join(dirpath, d)
            if os.path.islink(full) or _is_junction(full):
                try:
                    os.rmdir(full)
                except OSError:
                    os.unlink(full)
                dirnames.remove(d)
    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=onerr)
    else:
        shutil.rmtree(path, onerror=onerr)


def _is_junction(p):
    return bool(getattr(os.path, 'isjunction', lambda _p: False)(p))


def snapshot(root):
    """{relative path: sha256 or '<dir>' or '<link>'} for everything below root (links are not followed)."""
    out = {}
    for dirpath, dirnames, filenames in os.walk(root):
        for d in list(dirnames):
            full = os.path.join(dirpath, d)
            rel = os.path.relpath(full, root).replace('\\', '/')
            if os.path.islink(full) or _is_junction(full):
                out[rel] = '<link>'
                dirnames.remove(d)
            else:
                out[rel] = '<dir>'
        for f in filenames:
            p = os.path.join(dirpath, f)
            rel = os.path.relpath(p, root).replace('\\', '/')
            out[rel] = '<link>' if os.path.islink(p) else hashlib.sha256(Path(p).read_bytes()).hexdigest()
    return out


def diff(a, b):
    return sorted(k for k in set(a) | set(b) if a.get(k) != b.get(k))


def tree_hash(root):
    return {k: v for k, v in snapshot(root).items() if not k.endswith('.adm-install')}


def posix(p):
    """A path as Git Bash on Windows expects it in PATH."""
    s = str(p)
    if WINDOWS and len(s) > 2 and s[1] == ':':
        return '/' + s[0].lower() + s[2:].replace('\\', '/')
    return s.replace('\\', '/')


def make_dir_link(link, target, junction_ok=True):
    """A directory symlink, or on Windows a junction when symlinks are not permitted. Returns the kind or None."""
    try:
        os.symlink(target, link, target_is_directory=True)
        return 'symlink'
    except (OSError, NotImplementedError):
        pass
    if WINDOWS and junction_ok:
        r = subprocess.run(['cmd', '/c', 'mklink', '/J', str(link), str(target)], capture_output=True, text=True)
        if r.returncode == 0:
            return 'junction'
    return None


def free_port():
    s = socket.socket()
    s.bind(('127.0.0.1', 0))
    port = s.getsockname()[1]
    s.close()
    return port


class ReleaseServer:
    """A local stand-in for the GitHub API and release downloads, on 127.0.0.1 only."""

    def __init__(self, root):
        self.root = Path(root)
        self.latest = None          # e.g. 'v1.9.0'
        self.mode = 'ok'            # 'ok' | 'ratelimit' | 'prerelease'
        self.requests = []
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_a):
                pass

            def do_GET(self):
                outer.requests.append(self.path)
                if self.path == '/releases/latest':
                    if outer.mode == 'ratelimit':
                        return self._send(403, json.dumps({'message': 'API rate limit exceeded for 127.0.0.1.'}).encode())
                    if not outer.latest:
                        return self._send(404, b'{"message": "Not Found"}')
                    body = {'tag_name': outer.latest, 'name': outer.latest, 'draft': False,
                            'prerelease': outer.mode == 'prerelease',
                            'body': 'notes, with "quotes", and "tag_name": "v9.9.9" inside'}
                    return self._send(200, json.dumps(body, indent=2).encode())
                m = re.match(r'^/download/(v[0-9.]+)/([A-Za-z0-9._-]+)$', self.path)
                if m and (outer.root / m.group(1) / m.group(2)).is_file():
                    return self._send(200, (outer.root / m.group(1) / m.group(2)).read_bytes())
                return self._send(404, b'not found')

            def _send(self, code, data):
                self.send_response(code)
                self.send_header('Content-Length', str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.httpd = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        self.url = f'http://127.0.0.1:{self.httpd.server_address[1]}'
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()


def build_archives(pkg, version, out_dir):
    """The release assets for a package folder: .zip, .tar.gz and SHA256SUMS, laid out like a real release."""
    out_dir.mkdir(parents=True, exist_ok=True)
    top = f'{DIST}-v{version}'
    files = sorted(p for p in pkg.rglob('*') if p.is_file())
    zpath = out_dir / f'{top}.zip'
    with zipfile.ZipFile(zpath, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in files:
            z.write(p, f'{top}/{p.relative_to(pkg).as_posix()}')
    tpath = out_dir / f'{top}.tar.gz'
    with tarfile.open(tpath, 'w:gz') as t:
        for p in files:
            t.add(p, f'{top}/{p.relative_to(pkg).as_posix()}')
    sums = ''.join(f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n' for p in (tpath, zpath))
    (out_dir / 'SHA256SUMS').write_text(sums, encoding='utf-8', newline='\n')
    return zpath, tpath


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='adm-test-'))
        self.home = self.tmp / 'home'
        self.home.mkdir()
        self.pkg = self.tmp / 'pkg'
        shutil.copytree(REPO / 'skill', self.pkg / 'skill')
        shutil.copy2(REPO / 'VERSION', self.pkg / 'VERSION')
        for f in ('install.sh', 'install.ps1'):
            shutil.copy2(INSTALLERS / f, self.pkg / f)
        self.env = {k: v for k, v in os.environ.items() if k not in ('CLAUDE_CONFIG_DIR', 'CODEX_HOME')}
        self.env['ADM_UPDATER_TEST'] = '1'    # the installers' test-only options work only with this set
        self.server = None

    def tearDown(self):
        if self.server:
            self.server.close()
        _rm(self.tmp)

    # -- helpers ---------------------------------------------------------------------------------------------
    def make_user_config(self):
        """A realistic existing setup the installer must never modify."""
        files = {
            '.claude/CLAUDE.md': '# my global instructions\n',
            '.claude/settings.json': '{"permissions": {"allow": []}}\n',
            '.claude/skills/other-skill/SKILL.md': '---\nname: other-skill\ndescription: x\n---\nbody\n',
            '.codex/AGENTS.md': '# my codex instructions\n',
            '.codex/config.toml': 'model = "x"\n',
            'projects/game-mod/.adm/adm-20260101-x.md': '---\ntask_id: adm-20260101-x\n---\nrecord\n',
            'projects/game-mod/CLAUDE.md': 'project rules\n',
        }
        for rel, text in files.items():
            p = self.home / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding='utf-8')

    def run_installer(self, *args, env=None, pkg=None, cwd=None, home=None, path_prefix=None):
        pkg = pkg or self.pkg
        e = dict(self.env if env is None else env)
        home = self.home if home is None else home
        if KIND == 'sh':
            e['HOME'] = str(home).replace('\\', '/')
            if path_prefix:
                e['PATH'] = str(path_prefix) + os.pathsep + e.get('PATH', '')
            cmd = ['sh', str(pkg / 'install.sh').replace('\\', '/')] + [str(a) for a in args]
        else:
            exe = 'powershell' if KIND == 'ps1' else 'pwsh'
            mapped = [PS_FLAGS.get(str(a), str(a)) for a in args]
            cmd = [exe, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(pkg / 'install.ps1')] + mapped + \
                  ['-HomeDir', str(home)]
        r = subprocess.run(cmd, capture_output=True, text=True, env=e, timeout=300, cwd=cwd)
        return r.returncode, r.stdout + r.stderr

    def run_resident(self, *args, updater=None, env=None, cwd=None):
        """Runs the resident updater inside an installed skill folder (default: the Claude Code copy)."""
        folder = Path(updater) if updater else self.claude_t()
        e = dict(self.env if env is None else env)
        if KIND == 'sh':
            e['HOME'] = str(self.home).replace('\\', '/')
            cmd = ['sh', str(folder / 'tools/adm-update.sh').replace('\\', '/')] + [str(a) for a in args]
        else:
            exe = 'powershell' if KIND == 'ps1' else 'pwsh'
            cmd = [exe, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(folder / 'tools/adm-update.ps1')] + \
                  [PS_FLAGS.get(str(a), str(a)) for a in args] + ['-HomeDir', str(self.home)]
        r = subprocess.run(cmd, capture_output=True, text=True, env=e, timeout=300, cwd=cwd or self.tmp)
        return r.returncode, r.stdout + r.stderr

    def fake_plugin(self, version='1.1.0', adm=True, disabled=False, auto=False, mkt='autonomous-delivery-mode'):
        """A Claude Code plugin install as Claude Code records it (provider internals, as observed)."""
        base = self.home / '.claude'
        path = base / 'plugins' / 'cache' / mkt / 'adm' / version
        (path / 'adm' / 'references').mkdir(parents=True, exist_ok=True)
        spec = '# Autonomous Delivery Mode (ADM): canonical specification\n' if adm else '# something else\n'
        (path / 'adm' / 'references' / 'ADM-SPEC.md').write_text(spec, encoding='utf-8')
        data = {'version': 2, 'plugins': {f'adm@{mkt}': [{'scope': 'user', 'installPath': str(path), 'version': version}]}}
        (base / 'plugins' / 'installed_plugins.json').write_text(json.dumps(data, indent=2), encoding='utf-8')
        settings = {'enabledPlugins': {f'adm@{mkt}': not disabled}}
        if auto:
            settings['extraKnownMarketplaces'] = {mkt: {'source': {'source': 'github', 'repo': 'x/y'}, 'autoUpdate': True}}
        (base / 'settings.json').write_text(json.dumps(settings, indent=2), encoding='utf-8')

    def claude_t(self):
        return self.home / '.claude/skills/adm'

    def codex_t(self):
        return self.home / '.agents/skills/adm'

    def assert_pkg_installed(self, t, pkg=None):
        pkg = pkg or self.pkg
        for f in PKG_FILES:
            self.assertEqual((t / f).read_bytes(), (pkg / 'skill/adm' / f).read_bytes(), f)
        self.assertTrue((t / '.adm-install').is_file())

    def make_pkg(self, version, tag, spec_version=None):
        """A copy of the package with another version number and a visibly different specification file."""
        d = self.tmp / f'pkg-{version}-{tag}'
        shutil.copytree(self.pkg, d)
        (d / 'VERSION').write_text(version + '\n', encoding='utf-8', newline='\n')
        spec = d / 'skill/adm/references/ADM-SPEC.md'
        text = spec.read_text(encoding='utf-8')
        if spec_version:
            text = re.sub(r'(?m)^version: \S+', f'version: {spec_version}', text, count=1)
        spec.write_text(text + f'\n<!-- test build {tag} -->\n', encoding='utf-8', newline='\n')
        (d / 'CHANGELOG.md').write_text(
            f'# Changelog\n\n## {version} (test)\n- Test notes for {version} ({tag}).\n\n'
            '## 1.0.0 (2026-12-04)\n- First public release.\n', encoding='utf-8', newline='\n')
        return d

    def serve(self):
        if not self.server:
            self.server = ReleaseServer(self.tmp / 'releases')
        return self.server

    def publish(self, pkg, version, latest=True):
        zpath, tpath = build_archives(pkg, version, self.tmp / 'releases' / f'v{version}')
        srv = self.serve()
        if latest:
            srv.latest = f'v{version}'
        return zpath, tpath

    def rel_args(self):
        return ['--test-release-source', self.serve().url, '--test-gh', 'none']

    def adm_skills(self):
        """Every SKILL.md named adm that sits in a folder called 'skills' (what a provider could discover)."""
        found = []
        for p in self.home.rglob('SKILL.md'):
            if p.parent.parent.name == 'skills' and re.search(r'(?m)^name: adm\s*$', p.read_text(encoding='utf-8')):
                found.append(p.parent.relative_to(self.home).as_posix())
        return sorted(found)

    def fake_gh(self, mode):
        """A stand-in for the GitHub CLI. mode: 'exists-good', 'exists-bad', '404' or 'noauth'."""
        d = self.tmp / 'fakegh'
        d.mkdir(exist_ok=True)
        (d / 'gh.py').write_text(
            'import sys\n'
            f'mode = {mode!r}\n'
            'a = sys.argv[1:]\n'
            'if a[:2] == ["attestation", "verify"] and "--help" in a: sys.exit(0)\n'
            'if a[:1] == ["api"]:\n'
            '    if mode == "404": sys.stderr.write("gh: Not Found (HTTP 404)\\n"); sys.exit(1)\n'
            '    if mode == "noauth": sys.stderr.write("To get started with GitHub CLI, please run:  gh auth login\\n"); sys.exit(4)\n'
            '    print(\'{"attestations": [{"bundle": {}}]}\'); sys.exit(0)\n'
            'if a[:2] == ["attestation", "verify"]: sys.exit(0 if mode == "exists-good" else 1)\n'
            'sys.exit(2)\n', encoding='utf-8')
        py = sys.executable
        if KIND == 'sh':
            w = d / 'gh'
            w.write_text(f'#!/bin/sh\nexec "{posix(py)}" "{posix(d / "gh.py")}" "$@"\n', encoding='utf-8', newline='\n')
            w.chmod(0o755)
            return posix(w)
        w = d / 'gh.cmd'
        w.write_text(f'@"{py}" "{d / "gh.py"}" %*\r\n', encoding='utf-8')
        return str(w)

    # -- tests -----------------------------------------------------------------------------------------------
    def test_01_fresh_install_touches_only_skill_folders(self):
        self.make_user_config()
        before = snapshot(self.home)
        rc, out = self.run_installer('install')
        self.assertEqual(rc, 0, out)
        after = snapshot(self.home)
        changed = diff(before, after)
        allowed_prefixes = ('.claude/skills/adm', '.agents')
        self.assertTrue(changed)
        for k in changed:
            self.assertTrue(k.startswith(allowed_prefixes), f'unexpected change: {k}\n{out}')
            self.assertNotIn(k, before, f'existing file modified: {k}')
        self.assert_pkg_installed(self.claude_t())
        self.assert_pkg_installed(self.codex_t())
        rc, out = self.run_installer('verify')
        self.assertEqual(rc, 0, out)
        self.assertIn('VERIFY: PASS', out)

    def test_02_reinstall_is_idempotent(self):
        self.make_user_config()
        self.run_installer('install')
        before = snapshot(self.home)
        rc, out = self.run_installer('install')
        self.assertEqual(rc, 0, out)
        self.assertIn('up to date', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    def test_03_local_changes_are_never_overwritten_silently(self):
        self.make_user_config()
        self.run_installer('install')
        skill = self.claude_t() / 'SKILL.md'
        skill.write_text(skill.read_text(encoding='utf-8') + '\nmy customization\n', encoding='utf-8')
        before = snapshot(self.home)
        # Each provider is handled on its own: an unmodified Codex copy may still be updated or removed, so the
        # refusal is checked for the modified Claude copy only.
        for action in ('install', 'update', 'uninstall'):
            rc, out = self.run_installer(action, '--claude')
            self.assertNotEqual(rc, 0, f'{action} should refuse\n{out}')
            self.assertIn('SKILL.md', out) if action != 'uninstall' else self.assertIn('local changes', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], 'refusal must not change anything')
        rc, out = self.run_installer('verify')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('FAIL  claude: no local changes since install', out)
        # --force keeps a backup of the customization, then installs the package.
        rc, out = self.run_installer('update', '--force')
        self.assertEqual(rc, 0, out)
        backups = list((self.home / '.adm-backups').rglob('SKILL.md'))
        self.assertTrue(any('my customization' in b.read_text(encoding='utf-8') for b in backups), out)
        self.assert_pkg_installed(self.claude_t())

    def test_04_foreign_adm_skill_is_left_untouched(self):
        self.make_user_config()
        foreign = self.claude_t() / 'SKILL.md'
        foreign.parent.mkdir(parents=True)
        foreign.write_text('---\nname: adm\ndescription: someone else\n---\n', encoding='utf-8')
        before = snapshot(self.home)
        rc, out = self.run_installer('install', '--claude')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('REFUSED', out)
        rc, out = self.run_installer('uninstall', '--claude')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('LEFT UNTOUCHED', out)
        rc, out = self.run_installer('uninstall', '--claude', '--force')
        self.assertIn('LEFT UNTOUCHED', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])
        rc, out = self.run_installer('install', '--claude', '--force')
        self.assertEqual(rc, 0, out)
        self.assertTrue(any('someone else' in b.read_text(encoding='utf-8')
                            for b in (self.home / '.adm-backups').rglob('SKILL.md')))
        self.assert_pkg_installed(self.claude_t())

    def test_05_uninstall_restores_the_original_tree(self):
        self.make_user_config()
        before = snapshot(self.home)
        self.run_installer('install')
        rc, out = self.run_installer('uninstall')
        self.assertEqual(rc, 0, out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)
        self.assertIn('were not touched', out)

    def test_06_update_from_older_version(self):
        self.make_user_config()
        old = self.tmp / 'old'
        shutil.copytree(self.pkg, old)
        (old / 'VERSION').write_text('0.9.0\n', encoding='utf-8')
        spec = old / 'skill/adm/references/ADM-SPEC.md'
        spec.write_text(spec.read_text(encoding='utf-8').replace('version: 1.0.0', 'version: 1.0.0-old', 1),
                        encoding='utf-8')
        rc, out = self.run_installer('install', pkg=old)
        self.assertEqual(rc, 0, out)
        rc, out = self.run_installer('verify')
        self.assertIn('INFO', out)
        rc, out = self.run_installer('update')
        self.assertEqual(rc, 0, out)
        self.assertIn(f'0.9.0 -> v{PKG_VERSION}', out)
        self.assert_pkg_installed(self.claude_t())
        self.assertIn(f'version={PKG_VERSION}', (self.claude_t() / '.adm-install').read_text(encoding='utf-8'))
        # The directories the first install created are still removed on uninstall.
        self.run_installer('uninstall')
        self.assertFalse((self.home / '.agents').exists())

    def test_07_dry_run_changes_nothing(self):
        self.make_user_config()
        before = snapshot(self.home)
        rc, out = self.run_installer('install', '--dry-run')
        self.assertEqual(rc, 0, out)
        self.assertIn('dry run', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    def test_08_no_provider_found(self):
        before = snapshot(self.home)
        rc, out = self.run_installer('install')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('No Claude Code or Codex configuration found', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    def test_09_custom_locations(self):
        cfg = self.tmp / 'custom-claude'
        cx = self.tmp / 'custom-codex'
        cfg.mkdir()
        cx.mkdir()
        env = dict(self.env, CLAUDE_CONFIG_DIR=str(cfg), CODEX_HOME=str(cx))
        if KIND == 'sh':
            env['CLAUDE_CONFIG_DIR'] = str(cfg).replace('\\', '/')
            env['CODEX_HOME'] = str(cx).replace('\\', '/')
        rc, out = self.run_installer('install', '--codex-legacy', env=env)
        self.assertEqual(rc, 0, out)
        self.assert_pkg_installed(cfg / 'skills/adm')
        self.assert_pkg_installed(cx / 'skills/adm')
        self.assertFalse((self.home / '.claude').exists())
        self.assertFalse((self.home / '.agents').exists())
        rc, out = self.run_installer('uninstall', '--codex-legacy', env=env)
        self.assertEqual(rc, 0, out)
        self.assertEqual(sorted(os.listdir(cfg)), [])
        self.assertEqual(sorted(os.listdir(cx)), [])

    def test_10_installed_skill_is_self_contained(self):
        """It keeps working with the package (and any repository access) gone."""
        self.make_user_config()
        self.run_installer('install')
        _rm(self.pkg)
        for t in (self.claude_t(), self.codex_t()):
            for f in PKG_FILES:
                self.assertTrue((t / f).is_file(), f)
            text = (t / 'SKILL.md').read_text(encoding='utf-8')
            self.assertIn('references/ADM-SPEC.md', text)
            for bad in ('http://', 'https://', 'github.com', ':\\', '~/', '/home/', '/Users/'):
                self.assertNotIn(bad, text, f'SKILL.md must not depend on outside locations ({bad})')

    def test_11_manual_only_flags(self):
        skill = (self.pkg / 'skill/adm/SKILL.md').read_text(encoding='utf-8')
        self.assertRegex(skill, r'(?m)^disable-model-invocation: true$')
        self.assertRegex(skill, r'(?m)^name: adm$')
        yaml = (self.pkg / 'skill/adm/agents/openai.yaml').read_text(encoding='utf-8')
        self.assertRegex(yaml, r'(?m)^\s+allow_implicit_invocation: false$')
        spec = (self.pkg / 'skill/adm/references/ADM-SPEC.md').read_text(encoding='utf-8')
        self.assertRegex(spec, r'(?m)^version: 1\.\d+\.\d+$')

    def test_12_altered_package_is_rejected(self):
        self.make_user_config()
        p = self.pkg / 'skill/adm/SKILL.md'
        p.write_text(p.read_text(encoding='utf-8').replace('disable-model-invocation: true', ''), encoding='utf-8')
        before = snapshot(self.home)
        rc, out = self.run_installer('install')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('incomplete or altered', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    # -- v1.0.1 regression tests (each failed against the v1.0.0 installers where the defect reproduced) ----------
    def test_13_failed_copy_never_writes_a_marker(self):
        """I8: in install.sh a failing copy could still print 'installed' and write a marker for an empty folder."""
        if KIND != 'sh':
            self.skipTest('install.sh only (PowerShell stops on a failed copy)')
        self.make_user_config()
        fake = self.tmp / 'fakebin'
        fake.mkdir()
        (fake / 'cp').write_text('#!/bin/sh\necho "simulated copy failure" >&2\nexit 1\n', encoding='utf-8', newline='\n')
        (fake / 'cp').chmod(0o755)
        before = snapshot(self.home)
        rc, out = self.run_installer('install', '--claude', path_prefix=fake)
        self.assertNotEqual(rc, 0, out)
        self.assertNotIn('installed claude', out)
        self.assertFalse((self.claude_t() / '.adm-install').exists(), out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)

    def test_14_backups_in_the_same_second_never_merge(self):
        """I5: two --force backups in the same second went into one folder and overwrote each other."""
        self.make_user_config()
        t = self.claude_t()
        t.mkdir(parents=True)
        (t / 'SKILL.md').write_text('---\nname: adm\ndescription: foreign A\n---\n', encoding='utf-8')
        (t / 'a-only.txt').write_text('a', encoding='utf-8')
        fake = None
        if KIND == 'sh':
            fake = self.tmp / 'fakebin'
            fake.mkdir()
            (fake / 'date').write_text('#!/bin/sh\necho 20260101-120000\n', encoding='utf-8', newline='\n')
            (fake / 'date').chmod(0o755)
        rc, out = self.run_installer('install', '--claude', '--force', path_prefix=fake)
        self.assertEqual(rc, 0, out)
        _rm(t)
        t.mkdir()
        (t / 'SKILL.md').write_text('---\nname: adm\ndescription: foreign B\n---\n', encoding='utf-8')
        if KIND != 'sh':
            # PowerShell: occupy every backup name the next 40 seconds could produce, in the old and new formats.
            import datetime
            now = datetime.datetime.now()
            for s in range(40):
                stamp = (now + datetime.timedelta(seconds=s)).strftime('%Y%m%d-%H%M%S')
                for name in (f'{stamp}-claude', f'{stamp}-01-claude'):
                    occ = self.home / '.adm-backups' / name / 'adm'
                    occ.mkdir(parents=True, exist_ok=True)
                    (occ / 'occupied.txt').write_text('occupied', encoding='utf-8')
        rc, out = self.run_installer('install', '--claude', '--force', path_prefix=fake)
        self.assertEqual(rc, 0, out)
        descs = []
        for p in (self.home / '.adm-backups').rglob('SKILL.md'):
            descs.append(re.search(r'description: (.*)', p.read_text(encoding='utf-8')).group(1).strip())
        self.assertEqual(sorted(descs), ['foreign A', 'foreign B'], out)
        a_dir = [p.parent for p in (self.home / '.adm-backups').rglob('SKILL.md') if 'foreign A' in p.read_text(encoding='utf-8')][0]
        self.assertTrue((a_dir / 'a-only.txt').is_file())
        self.assert_pkg_installed(t)

    def test_15_relative_home_folder(self):
        """I4: a relative home folder broke the parent-folder walk and recorded relative paths in the marker."""
        work = self.tmp / 'work'
        (work / 'home2' / '.claude').mkdir(parents=True)
        home_abs = work / 'home2'
        before = snapshot(home_abs)
        rc, out = self.run_installer('install', '--claude', home='home2', cwd=work)
        self.assertEqual(rc, 0, out)
        marker = (home_abs / '.claude/skills/adm/.adm-install').read_text(encoding='utf-8')
        for line in marker.splitlines():
            if line.startswith('created='):
                self.assertTrue(os.path.isabs(line[8:]) or line[8:].startswith('/'), line)
        # Uninstall from another folder, with an absolute home, restores the tree exactly.
        rc, out = self.run_installer('uninstall', '--claude', home=home_abs, cwd=self.tmp)
        self.assertEqual(rc, 0, out)
        self.assertEqual(diff(before, snapshot(home_abs)), [], out)
        # A relative home that does not exist yet must not crash with a raw error.
        rc, out = self.run_installer('install', '--claude', home='newhome', cwd=work)
        self.assertEqual(rc, 0, out)
        self.assertTrue((work / 'newhome/.claude/skills/adm/.adm-install').is_file(), out)
        if KIND != 'sh':
            # In a PowerShell session whose location differs from the process folder.
            h3 = work / 'h3'
            (h3 / 'home' / '.claude').mkdir(parents=True)
            exe = 'powershell' if KIND == 'ps1' else 'pwsh'
            script = f"Set-Location '{h3}'; & '{self.pkg / 'install.ps1'}' install -Claude -HomeDir 'home'; exit $LASTEXITCODE"
            r = subprocess.run([exe, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
                               capture_output=True, text=True, cwd=self.tmp, timeout=300)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertTrue((h3 / 'home/.claude/skills/adm/.adm-install').is_file(), r.stdout + r.stderr)

    def test_16_dangling_link_at_the_target(self):
        """I2: a dangling link where the skill folder belongs is refused cleanly, never written through."""
        self.make_user_config()
        gone = self.tmp / 'gone'
        gone.mkdir()
        (self.home / '.claude/skills').mkdir(parents=True, exist_ok=True)
        kind = make_dir_link(self.claude_t(), gone)
        if not kind:
            self.skipTest('cannot create directory links here')
        gone.rmdir()
        before = snapshot(self.home)
        for extra in ([], ['--force']):
            rc, out = self.run_installer('install', '--claude', *extra)
            self.assertNotEqual(rc, 0, out)
            self.assertIn('REFUSED', out)
            self.assertIn('link', out)
            self.assertFalse(gone.exists(), f'{kind} target was created through the link\n{out}')
            self.assertEqual(diff(before, snapshot(self.home)), [], out)

    def test_17_links_are_never_followed_for_deletion(self):
        """I6: a skill folder that is a link, or a link inside it, never causes deletion outside the skill folder."""
        self.make_user_config()
        rc, out = self.run_installer('install', '--claude')
        self.assertEqual(rc, 0, out)
        # (a) The installed folder is moved elsewhere and linked back: update and uninstall refuse.
        real = self.tmp / 'real-adm'
        shutil.move(str(self.claude_t()), str(real))
        kind = make_dir_link(self.claude_t(), real)
        if not kind:
            self.skipTest('cannot create directory links here')
        before_real = snapshot(real)
        newer = self.make_pkg('1.9.0', 'newer')
        for args in (('update', '--claude'), ('uninstall', '--claude'), ('install', '--claude', '--force')):
            rc, out = self.run_installer(*args, pkg=newer)
            self.assertNotEqual(rc, 0, f'{args}\n{out}')
            self.assertEqual(diff(before_real, snapshot(real)), [], f'{args} changed the link target\n{out}')
        try:
            os.unlink(self.claude_t())
        except OSError:
            os.rmdir(self.claude_t())
        # (b) A link inside the installed folder: uninstall --force removes the link, not what it points to.
        rc, out = self.run_installer('install', '--claude')
        self.assertEqual(rc, 0, out)
        outside = self.tmp / 'outside'
        outside.mkdir()
        (outside / 'precious.txt').write_text('precious', encoding='utf-8')
        if not make_dir_link(self.claude_t() / 'linked', outside):
            self.skipTest('cannot create directory links here')
        rc, out = self.run_installer('verify', '--claude')
        self.assertIn('FAIL  claude: no local changes since install', out)   # a link inside counts as a change
        rc, out = self.run_installer('uninstall', '--claude')
        self.assertNotEqual(rc, 0, out)
        rc, out = self.run_installer('uninstall', '--claude', '--force')
        self.assertEqual(rc, 0, out)
        self.assertEqual((outside / 'precious.txt').read_text(encoding='utf-8'), 'precious', out)
        self.assertFalse(self.claude_t().exists(), out)

    def test_18_no_eval_in_the_shell_installer(self):
        """I3: install.sh must not use eval."""
        text = (self.pkg / 'install.sh').read_text(encoding='utf-8')
        code = '\n'.join(l for l in text.splitlines() if not l.lstrip().startswith('#'))
        self.assertIsNone(re.search(r'\beval\b', code))

    def test_19_downgrade_warns(self):
        """I7: installing an older package over a newer one used to be silent."""
        self.make_user_config()
        rc, out = self.run_installer('install', pkg=self.make_pkg('1.9.0', 'newer'))
        self.assertEqual(rc, 0, out)
        rc, out = self.run_installer('install', pkg=self.make_pkg('1.0.0', 'older'))
        self.assertEqual(rc, 0, out)
        self.assertIn('DOWNGRADE', out)

    def test_20_interrupted_update_never_exposes_a_second_skill(self):
        """I1 / UP3: staging is outside every skills folder; an interrupted update keeps or restores the old copy."""
        self.make_user_config()
        old = self.make_pkg('1.0.0', 'old')
        rc, out = self.run_installer('install', pkg=old)
        self.assertEqual(rc, 0, out)
        old_tree = tree_hash(self.claude_t())
        new = self.make_pkg('1.9.0', 'new')
        # Killed after staging, before the swap: only the old copy is discoverable, unchanged.
        rc, out = self.run_installer('update', '--test-fault', 'stage:claude', pkg=new)
        self.assertEqual(rc, 9, out)
        self.assertEqual(self.adm_skills(), ['.agents/skills/adm', '.claude/skills/adm'], out)
        self.assertEqual(tree_hash(self.claude_t()), old_tree)
        self.assertTrue(list((self.home / '.claude').glob('.adm-staging-*')), 'staging must sit next to skills/')
        # Killed in the middle of the swap: the installed copy is aside; the next run puts it back.
        rc, out = self.run_installer('update', '--test-fault', 'after-move-old:claude', pkg=new)
        self.assertEqual(rc, 9, out)
        self.assertFalse(self.claude_t().exists())
        self.assertNotIn('.claude/skills/adm', self.adm_skills())
        rc, out = self.run_installer('rollback', '--claude')
        self.assertEqual(rc, 0, out)
        self.assertEqual(tree_hash(self.claude_t()), old_tree, out)
        rc, out = self.run_installer('verify', '--claude', pkg=old)
        self.assertIn('PASS  claude: no local changes since install', out)
        # A normal update afterwards completes and cleans up every staging folder.
        rc, out = self.run_installer('update', pkg=new)
        self.assertEqual(rc, 0, out)
        self.assert_pkg_installed(self.claude_t(), new)
        self.assertEqual(list(self.home.rglob('.adm-staging-*')), [])

    # -- update engine: scenarios UP1-UP7, UP13, UP15 against a local release source ----------------------------
    def test_21_update_from_release_and_rollback(self):
        """UP4: update --from-release, then rollback restores the previous version byte for byte."""
        self.make_user_config()
        old = self.make_pkg('1.0.0', 'old')
        self.run_installer('install', pkg=old)
        old_claude, old_codex = tree_hash(self.claude_t()), tree_hash(self.codex_t())
        new = self.make_pkg('1.9.0', 'new')
        self.publish(new, '1.9.0')
        rc, out = self.run_installer('check-update', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assertIn('An update is available', out)
        self.assertIn('v1.9.0', out)
        before_other = {k: v for k, v in snapshot(self.home).items() if '/skills/adm' not in k and 'adm-backups' not in k}
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertEqual(rc, 0, out)
        for t in (self.claude_t(), self.codex_t()):
            self.assert_pkg_installed(t, new)
        self.assertIn('claude: updated v1.0.0 -> v1.9.0', out)
        self.assertIn('codex: updated v1.0.0 -> v1.9.0', out)
        self.assertIn('Test notes for 1.9.0', out)            # what changed, from the release CHANGELOG
        self.assertIn('attestation NOT CHECKED', out)          # unavailable attestation is disclosed
        self.assertIn('start a NEW', out)
        after_other = {k: v for k, v in snapshot(self.home).items() if '/skills/adm' not in k and 'adm-backups' not in k}
        self.assertEqual(diff(before_other, after_other), [])
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assertIn('Already up to date', out)
        rc, out = self.run_installer('rollback')
        self.assertEqual(rc, 0, out)
        self.assertEqual(tree_hash(self.claude_t()), old_claude)
        self.assertEqual(tree_hash(self.codex_t()), old_codex)
        self.assertIn('version=1.0.0', (self.claude_t() / '.adm-install').read_text(encoding='utf-8'))
        rc, out = self.run_installer('verify', pkg=old)
        self.assertEqual(rc, 0, out)
        # Uninstall still removes everything the first install created.
        rc, out = self.run_installer('uninstall')
        self.assertEqual(rc, 0, out)
        self.assertFalse((self.home / '.agents').exists())

    def test_22_tampered_archive_is_refused(self):
        """UP2: a checksum mismatch is refused before anything is staged."""
        self.make_user_config()
        self.run_installer('install')
        new = self.make_pkg('1.9.0', 'new')
        zpath, tpath = self.publish(new, '1.9.0')
        for p in (zpath, tpath):
            data = bytearray(p.read_bytes())
            data[len(data) // 2] ^= 0xFF
            p.write_bytes(bytes(data))
        before = snapshot(self.home)
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('checksum mismatch', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)

    def test_23_customized_install_is_not_updated(self):
        """UP5: local edits make the update refuse; --force keeps a backup first."""
        self.make_user_config()
        self.run_installer('install')
        skill = self.claude_t() / 'SKILL.md'
        skill.write_text(skill.read_text(encoding='utf-8') + '\nmy customization\n', encoding='utf-8')
        new = self.make_pkg('1.9.0', 'new')
        self.publish(new, '1.9.0')
        before_claude = snapshot(self.claude_t())
        rc, out = self.run_installer('update', '--from-release', '--claude', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('local changes', out)
        self.assertIn('SKILL.md', out)
        self.assertEqual(diff(before_claude, snapshot(self.claude_t())), [], out)
        rc, out = self.run_installer('update', '--from-release', '--force', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assert_pkg_installed(self.claude_t(), new)
        backups = [p for p in (self.home / '.adm-backups').rglob('SKILL.md') if 'previous' not in p.parts]
        self.assertTrue(any('my customization' in b.read_text(encoding='utf-8') for b in backups), out)

    def test_24_one_provider_fails_and_only_it_is_rolled_back(self):
        """UP6: both providers installed; the Codex swap fails; Claude Code is updated, Codex keeps its version."""
        self.make_user_config()
        old = self.make_pkg('1.0.0', 'old')
        self.run_installer('install', pkg=old)
        old_codex = tree_hash(self.codex_t())
        new = self.make_pkg('1.9.0', 'new')
        self.publish(new, '1.9.0')
        rc, out = self.run_installer('update', '--from-release', '--test-fault', 'swap:codex', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assert_pkg_installed(self.claude_t(), new)
        self.assertEqual(tree_hash(self.codex_t()), old_codex, out)
        self.assertIn('claude: updated v1.0.0 -> v1.9.0', out)
        self.assertIn('codex: FAILED; previous version restored', out)
        self.assertEqual(self.adm_skills(), ['.agents/skills/adm', '.claude/skills/adm'])

    def test_25_major_version_needs_explicit_flag(self):
        """UP7: a new major version is not installed without --allow-major; its compatibility notes are shown."""
        self.make_user_config()
        self.run_installer('install', pkg=self.make_pkg('1.0.0', 'old'))
        major = self.make_pkg('2.0.0', 'major', spec_version='2.0.0')
        self.publish(major, '2.0.0')
        rc, out = self.run_installer('check-update', *self.rel_args())
        self.assertIn('MAJOR', out)
        before = snapshot(self.home)
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('MAJOR', out)
        self.assertIn('Test notes for 2.0.0', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)
        rc, out = self.run_installer('update', '--from-release', '--allow-major', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assert_pkg_installed(self.claude_t(), major)

    def test_26_offline_and_rate_limited(self):
        """UP1 and UP13: clear messages, the offline path, and no change."""
        self.make_user_config()
        self.run_installer('install')
        before = snapshot(self.home)
        dead = f'http://127.0.0.1:{free_port()}'
        for action in (['check-update'], ['update', '--from-release']):
            rc, out = self.run_installer(*action, '--test-release-source', dead, '--test-gh', 'none')
            self.assertNotEqual(rc, 0, out)
            self.assertIn('could not reach GitHub', out)
            self.assertIn('--from-zip' if KIND == 'sh' else '-FromZip', out)
        srv = self.serve()
        srv.mode = 'ratelimit'
        for action in (['check-update'], ['update', '--from-release']):
            rc, out = self.run_installer(*action, *self.rel_args())
            self.assertNotEqual(rc, 0, out)
            self.assertIn('rate limit', out)
        srv.mode = 'prerelease'
        srv.latest = 'v1.9.0'
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('pre-release', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    def test_27_release_source_cannot_be_redirected(self):
        """UP15: environment variables and project files cannot redirect the updater; the test hook is loopback-only."""
        self.make_user_config()
        self.run_installer('install')
        evil = self.make_pkg('9.9.9', 'evil')
        self.publish(evil, '9.9.9')
        srv = self.serve()
        project = self.home / 'projects/game-mod'
        (project / '.adm-release-source').write_text(srv.url + '\n', encoding='utf-8')
        (project / '.adm' / 'update-source').write_text(srv.url + '\n', encoding='utf-8')
        env = dict(self.env)
        for k in ('ADM_RELEASE_SOURCE', 'ADM_TEST_RELEASE_SOURCE', 'ADM_UPDATE_URL', 'ADM_REPO', 'GITHUB_API_URL',
                  'GITHUB_SERVER_URL', 'GH_HOST', 'GITHUB_REPOSITORY'):
            env[k] = srv.url
        before = snapshot(self.home)
        # The real network is blocked (test hook); the updater reports the request it would have made.
        for action in (['check-update'], ['update', '--from-release', '--test-gh', 'none']):
            rc, out = self.run_installer(*action, '--test-block-network', env=env, cwd=project)
            self.assertNotEqual(rc, 0, out)
            self.assertIn('official release of Darjjj/autonomous-delivery-mode', out)
            self.assertIn('blocked network request to https://api.github.com/repos/Darjjj/autonomous-delivery-mode/releases/latest', out)
            self.assertNotIn('9.9.9', out)
        self.assertEqual(srv.requests, [], 'the updater contacted a redirected source')
        self.assertEqual(diff(before, snapshot(self.home)), [])
        rc, out = self.run_installer('check-update', '--test-release-source', 'http://example.com:80')
        self.assertEqual(rc, 2, out)
        self.assertIn('127.0.0.1', out)
        engine = self.pkg / 'skill/adm/tools' / ('adm-update.sh' if KIND == 'sh' else 'adm-update.ps1')
        if not engine.is_file():
            engine = self.pkg / ('install.sh' if KIND == 'sh' else 'install.ps1')   # 1.0.x layout
        self.assertRegex(engine.read_text(encoding='utf-8'), r'https://api\.github\.com/repos/\$(REPO_SLUG|RepoSlug)/releases/latest')

    def test_28_attestation_failure_aborts(self):
        """Owner condition: a failed attestation verification aborts; an unavailable one is disclosed."""
        self.make_user_config()
        old = self.make_pkg('1.0.0', 'old')
        self.run_installer('install', pkg=old)
        new = self.make_pkg('1.9.0', 'new')
        self.publish(new, '1.9.0')
        src = ['--test-release-source', self.serve().url]
        before = snapshot(self.home)
        rc, out = self.run_installer('update', '--from-release', *src, '--test-gh', self.fake_gh('exists-bad'))
        self.assertNotEqual(rc, 0, out)
        self.assertIn('ABORTED', out)
        self.assertIn('did NOT verify', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)
        # A release that should be attested but has no attestation for this file (a substituted archive) aborts.
        rc, out = self.run_installer('update', '--from-release', *src, '--test-gh', self.fake_gh('404'))
        self.assertNotEqual(rc, 0, out)
        self.assertIn('should have a GitHub artifact attestation', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)
        # gh present but unable to query: disclosed, not silently passed.
        rc, out = self.run_installer('update', '--from-release', *src, '--test-gh', self.fake_gh('noauth'))
        self.assertEqual(rc, 0, out)
        self.assertIn('attestation NOT CHECKED (gh could not query GitHub)', out)
        self.run_installer('rollback')
        rc, out = self.run_installer('update', '--from-release', *src, '--test-gh', self.fake_gh('exists-good'))
        self.assertEqual(rc, 0, out)
        self.assertIn('attestation stand-in passed (TEST MODE, not a verification)', out)
        self.assertIn('TEST MODE', out)
        self.assertNotIn('attestation: verified', out)
        self.assertNotIn('attestation verified', out)
        # An archive that calls itself a pre-attestation version must be the official archive of that version
        # (only the real v1.0.0 asset qualifies), with or without gh.
        self.run_installer('uninstall')
        self.run_installer('install', pkg=self.make_pkg('0.9.0', 'pre'))
        zpath, tpath = self.publish(self.make_pkg('1.0.0', 'doctored'), '1.0.0')
        before = snapshot(self.home)
        for gh in (self.fake_gh('404'), 'none'):
            rc, out = self.run_installer('update', '--from-release', *src, '--test-gh', gh)
            self.assertNotEqual(rc, 0, out)
            self.assertIn('not the official v1.0.0 archive', out)
            rc, out = self.run_installer('update', '--from-zip', tpath if KIND == 'sh' else zpath, '--test-gh', gh)
            self.assertNotEqual(rc, 0, out)
            self.assertIn('not the official v1.0.0 archive', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    def test_29_update_from_zip_offline(self):
        """The offline path: update --from-zip needs SHA256SUMS next to the archive (or --sha256)."""
        self.make_user_config()
        self.run_installer('install', pkg=self.make_pkg('1.0.0', 'old'))
        new = self.make_pkg('1.9.0', 'new')
        zpath, tpath = build_archives(new, '1.9.0', self.tmp / 'dl')
        archive = tpath if KIND == 'sh' else zpath
        lone = self.tmp / 'lone'
        lone.mkdir()
        shutil.copy2(archive, lone / archive.name)
        before = snapshot(self.home)
        rc, out = self.run_installer('update', '--from-zip', lone / archive.name, '--test-gh', 'none')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('SHA256SUMS', out)
        rc, out = self.run_installer('update', '--from-zip', lone / archive.name, '--sha256', '0' * 64, '--test-gh', 'none')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('checksum mismatch', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])
        rc, out = self.run_installer('update', '--from-zip', archive, '--test-gh', 'none')
        self.assertEqual(rc, 0, out)
        self.assert_pkg_installed(self.claude_t(), new)
        self.assert_pkg_installed(self.codex_t(), new)

    def test_30_migration_from_the_v1_0_0_installer(self):
        """A copy installed by the real v1.0.0 installer is recognized and updated with one command."""
        old_pkg = self.tmp / 'pkg-v1.0.0'
        shutil.copytree(self.pkg, old_pkg)
        for f in ('install.sh', 'install.ps1'):
            r = subprocess.run(['git', '-C', str(REPO), 'show', f'v1.0.0:{f}'], capture_output=True)
            if r.returncode != 0:
                self.skipTest('the v1.0.0 tag is not available in this checkout')
            (old_pkg / f).write_bytes(r.stdout)
        (old_pkg / 'VERSION').write_text('1.0.0\n', encoding='utf-8', newline='\n')
        self.make_user_config()
        before = snapshot(self.home)
        rc, out = self.run_installer('install', pkg=old_pkg)
        self.assertEqual(rc, 0, out)
        self.assertIn('version=1.0.0', (self.claude_t() / '.adm-install').read_text(encoding='utf-8'))
        new = self.make_pkg('1.9.0', 'new')
        self.publish(new, '1.9.0')
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assertIn('updated v1.0.0 -> v1.9.0', out)
        rc, out = self.run_installer('rollback')
        self.assertEqual(rc, 0, out)
        rc, out = self.run_installer('verify', pkg=old_pkg)       # the v1.0.0 installer still recognizes it
        self.assertEqual(rc, 0, out)
        rc, out = self.run_installer('uninstall')
        self.assertEqual(rc, 0, out)
        self.assertEqual([k for k in diff(before, snapshot(self.home)) if not k.startswith('.adm-backups')], [])

    def test_31_doctor_and_retention(self):
        """doctor = verify plus hints; updates keep at most two previous versions per provider."""
        self.make_user_config()
        self.run_installer('install', pkg=self.make_pkg('1.0.0', 'v0'))
        for i, v in enumerate(('1.1.0', '1.2.0', '1.3.0')):
            last = self.make_pkg(v, f'v{i + 1}')
            rc, out = self.run_installer('update', pkg=last)
            self.assertEqual(rc, 0, out)
        kept = sorted(p.name for p in (self.home / '.adm-backups/previous/claude').iterdir())
        self.assertEqual(len(kept), 2, kept)
        rc, out = self.run_installer('doctor', pkg=last)
        self.assertEqual(rc, 0, out)
        self.assertIn('VERIFY: PASS', out)
        self.assertIn('Environment hints', out)
        self.assertIn('kept for', out)
        self.assertIn('NEW session', out)


    def test_32_archive_with_links_is_refused(self):
        """Review finding: some tar/unzip builds turn link entries into real copies of what they point to."""
        self.make_user_config()
        self.run_installer('install', pkg=self.make_pkg('1.0.0', 'old'))
        secret = self.tmp / 'secret'
        secret.mkdir()
        (secret / 's.txt').write_text('private', encoding='utf-8')
        new = self.make_pkg('1.9.0', 'new')
        top = f'{DIST}-v1.9.0'
        out_dir = self.tmp / 'evil'
        out_dir.mkdir()
        files = sorted(p for p in new.rglob('*') if p.is_file())
        tpath = out_dir / f'{top}.tar.gz'
        with tarfile.open(tpath, 'w:gz') as t:
            for p in files:
                t.add(p, f'{top}/{p.relative_to(new).as_posix()}')
            for name, target in (('skill/adm/references/link', str(secret)), ('skill/adm/rel', '../../secret')):
                info = tarfile.TarInfo(f'{top}/{name}')
                info.type = tarfile.SYMTYPE
                info.linkname = target
                t.addfile(info)
        zpath = out_dir / f'{top}.zip'
        with zipfile.ZipFile(zpath, 'w') as z:
            for p in files:
                z.write(p, f'{top}/{p.relative_to(new).as_posix()}')
            info = zipfile.ZipInfo(f'{top}/skill/adm/references/link')
            info.create_system = 3
            info.external_attr = (0o120777 << 16)
            z.writestr(info, str(secret))
        (out_dir / 'SHA256SUMS').write_text(''.join(
            f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n' for p in (tpath, zpath)), encoding='utf-8')
        before = snapshot(self.home)
        archives = [tpath, zpath] if KIND != 'sh' or shutil.which('unzip') else [tpath]
        for a in archives:
            rc, out = self.run_installer('update', '--from-zip', a, '--test-gh', 'none')
            self.assertNotEqual(rc, 0, f'{a.name}\n{out}')
            self.assertIn('REFUSED', out)
            self.assertEqual(diff(before, snapshot(self.home)), [], out)
        self.assertNotIn('private', ''.join(p.read_text(encoding='utf-8', errors='replace')
                                            for p in self.home.rglob('*') if p.is_file()))

    def test_33_updater_usable_after_an_interruption(self):
        """Review findings: after an interrupted swap, check-update and update --from-release still work, and the
        moved-aside copy is never deleted unless the installed copy is intact."""
        self.make_user_config()
        old = self.make_pkg('1.0.0', 'old')
        self.run_installer('install', pkg=old)
        old_tree = tree_hash(self.claude_t())
        new = self.make_pkg('1.9.0', 'new')
        self.publish(new, '1.9.0')
        rc, out = self.run_installer('update', '--claude', '--test-fault', 'after-move-old:claude', pkg=new)
        self.assertEqual(rc, 9, out)
        rc, out = self.run_installer('check-update', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assertIn('moved aside by an interrupted update', out)
        rc, out = self.run_installer('update', '--from-release', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assertIn('recovered claude', out)
        self.assert_pkg_installed(self.claude_t(), new)
        # Interrupt again, then put something that is not an intact copy where the skill belongs.
        rc, out = self.run_installer('update', '--claude', '--test-fault', 'after-move-old:claude', pkg=old)
        self.assertEqual(rc, 9, out)
        self.claude_t().mkdir()
        (self.claude_t() / 'junk.txt').write_text('junk', encoding='utf-8')
        rc, out = self.run_installer('install', '--claude', pkg=old)
        self.assertNotEqual(rc, 0, out)
        kept = [p for p in (self.home / '.claude').glob('.adm-staging-*') if (p / 'old/.adm-install').is_file()]
        self.assertEqual(len(kept), 1, out)
        self.assertIn('both were kept', out)

    def test_34_markers_work_across_installers(self):
        """The two 1.0.0 installers wrote marker lines in different orders; 1.0.1 accepts both orders."""
        if not WINDOWS or not shutil.which('sh'):
            self.skipTest('needs both installers (Windows with Git Bash)')
        self.make_user_config()
        e = dict(self.env)
        sh = ['sh', str(self.pkg / 'install.sh').replace('\\', '/')]
        ps = ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(self.pkg / 'install.ps1')]
        homeenv = dict(e, HOME=str(self.home).replace('\\', '/'))
        for first, second in ((sh, ps), (ps, sh)):
            run = lambda cmd, *a: subprocess.run(cmd + list(a) + (['-HomeDir', str(self.home)] if cmd is ps else []),
                                                 capture_output=True, text=True, env=homeenv, timeout=300)
            r = run(first, 'install', '--claude' if first is sh else '-Claude')
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            r = run(second, 'verify', '--claude' if second is sh else '-Claude')
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            r = run(second, 'uninstall', '--claude' if second is sh else '-Claude')
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    # -- v1.1.0: resident updater (skill/adm/tools) -----------------------------------------------------------
    def test_35_resident_updater_is_installed_and_covered(self):
        """The updater ships inside the skill folder, is covered by the marker, and refuses install/uninstall."""
        self.make_user_config()
        rc, out = self.run_installer('install')
        self.assertEqual(rc, 0, out)
        for t in (self.claude_t(), self.codex_t()):
            marker = (t / '.adm-install').read_text(encoding='utf-8')
            self.assertIn(' tools/adm-update.sh', marker)
            self.assertIn(' tools/adm-update.ps1', marker)
        rc, out = self.run_resident('version')
        self.assertEqual(rc, 0, out)
        self.assertIn('spec 1.', out)
        self.assertIn('Nothing was changed', out)
        for action in ('install', 'uninstall'):
            rc, out = self.run_resident(action)
            self.assertEqual(rc, 2, out)
            self.assertIn('only checks, updates and rolls back', out)
        tools = self.claude_t() / 'tools' / ('adm-update.sh' if KIND == 'sh' else 'adm-update.ps1')
        tools.write_text(tools.read_text(encoding='utf-8') + '\n# edited\n', encoding='utf-8')
        rc, out = self.run_installer('verify', '--claude')
        self.assertIn('FAIL  claude: no local changes since install', out)    # the updater is integrity-checked too

    def test_36_resident_update_rollback_and_survival(self):
        """UP4 with the resident updater: update replaces its own folder; the new updater works and rolls back."""
        self.make_user_config()
        old = self.make_pkg('1.1.0', 'old')
        self.run_installer('install', pkg=old)
        old_claude, old_codex = tree_hash(self.claude_t()), tree_hash(self.codex_t())
        new = self.make_pkg('1.2.0', 'new')
        self.publish(new, '1.2.0')
        rc, out = self.run_resident('check-update', *self.rel_args())
        self.assertEqual(rc, 0, out)
        self.assertIn('An update is available', out)
        rc, out = self.run_resident('update', *self.rel_args())          # 'update' means the latest release
        self.assertEqual(rc, 0, out)
        self.assertIn('claude: updated v1.1.0 -> v1.2.0', out)
        self.assertIn('codex: updated v1.1.0 -> v1.2.0', out)
        self.assertIn('start a NEW', out)
        for t in (self.claude_t(), self.codex_t()):
            self.assert_pkg_installed(t, new)
        self.assertEqual(self.adm_skills(), ['.agents/skills/adm', '.claude/skills/adm'])
        rc, out = self.run_resident('version')                             # the replaced updater works
        self.assertIn('script install v1.2.0', out)
        rc, out = self.run_resident('rollback', '--dry-run')
        self.assertEqual(rc, 0, out)
        self.assertIn('dry run', out)
        self.assert_pkg_installed(self.claude_t(), new)
        rc, out = self.run_resident('rollback')
        self.assertEqual(rc, 0, out)
        self.assertEqual(tree_hash(self.claude_t()), old_claude)
        self.assertEqual(tree_hash(self.codex_t()), old_codex)
        rc, out = self.run_resident('verify')
        self.assertEqual(rc, 0, out)
        self.assertEqual(list(self.home.rglob('.adm-staging-*')), [])

    def test_37_resident_refusals_up2_up5_up6_up7(self):
        """UP2 tampered archive, UP5 edited copy, UP6 one provider fails, UP7 major version: resident updater."""
        self.make_user_config()
        old = self.make_pkg('1.1.0', 'old')
        self.run_installer('install', pkg=old)
        new = self.make_pkg('1.2.0', 'new')
        zpath, tpath = self.publish(new, '1.2.0')
        good = {p: p.read_bytes() for p in (zpath, tpath)}
        for p in (zpath, tpath):
            data = bytearray(p.read_bytes())
            data[len(data) // 2] ^= 0xFF
            p.write_bytes(bytes(data))
        before = snapshot(self.home)
        rc, out = self.run_resident('update', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('checksum mismatch', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)
        for p, b in good.items():
            p.write_bytes(b)
        skill = self.codex_t() / 'SKILL.md'
        orig = skill.read_bytes()
        skill.write_bytes(orig + b'\nmy edit\n')
        rc, out = self.run_resident('update', '--codex', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('local changes', out)
        skill.write_bytes(orig)
        old_codex = tree_hash(self.codex_t())
        rc, out = self.run_resident('update', '--test-fault', 'swap:codex', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('codex: FAILED; previous version restored', out)
        self.assert_pkg_installed(self.claude_t(), new)
        self.assertEqual(tree_hash(self.codex_t()), old_codex)
        self.publish(self.make_pkg('2.0.0', 'major', spec_version='2.0.0'), '2.0.0')
        before = snapshot(self.home)
        rc, out = self.run_resident('update', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('MAJOR', out)
        self.assertIn('Test notes for 2.0.0', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)

    def test_38_resident_offline_ratelimit_redirect(self):
        """UP1, UP13 and UP15 with the resident updater."""
        self.make_user_config()
        self.run_installer('install')
        before = snapshot(self.home)
        dead = f'http://127.0.0.1:{free_port()}'
        rc, out = self.run_resident('update', '--test-release-source', dead, '--test-gh', 'none')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('could not reach GitHub', out)
        self.assertIn('--from-zip' if KIND == 'sh' else '-FromZip', out)
        srv = self.serve()
        srv.mode = 'ratelimit'
        rc, out = self.run_resident('check-update', *self.rel_args())
        self.assertNotEqual(rc, 0, out)
        self.assertIn('rate limit', out)
        srv.mode = 'ok'
        self.publish(self.make_pkg('9.9.9', 'evil'), '9.9.9')
        srv.requests.clear()
        env = dict(self.env)
        for k in ('ADM_RELEASE_SOURCE', 'ADM_TEST_RELEASE_SOURCE', 'GITHUB_API_URL', 'GH_HOST'):
            env[k] = srv.url
        project = self.home / 'projects/game-mod'
        (project / '.adm-release-source').write_text(srv.url + '\n', encoding='utf-8')
        rc, out = self.run_resident('update', '--test-gh', 'none', '--test-block-network', env=env, cwd=project)
        self.assertNotEqual(rc, 0, out)
        self.assertIn('official release of Darjjj/autonomous-delivery-mode', out)
        self.assertIn('blocked network request to https://api.github.com/repos/Darjjj/autonomous-delivery-mode/releases/latest', out)
        self.assertNotIn('9.9.9', out)
        self.assertEqual(srv.requests, [])
        self.assertEqual([k for k in diff(before, snapshot(self.home)) if 'game-mod' not in k], [])

    def test_39_interrupted_resident_update_recovers_with_a_kept_updater(self):
        """UP3: killed mid-swap, the skill folder (and its updater) is gone; the updater in the kept previous copy
        restores it. A failed attestation aborts with the resident updater too."""
        self.make_user_config()
        old = self.make_pkg('1.1.0', 'old')
        self.run_installer('install', '--claude', pkg=old)
        old_tree = tree_hash(self.claude_t())
        new = self.make_pkg('1.2.0', 'new')
        self.publish(new, '1.2.0')
        rc, out = self.run_resident('update', '--test-fault', 'after-move-old:claude', *self.rel_args())
        self.assertEqual(rc, 9, out)
        self.assertFalse(self.claude_t().exists())
        kept = sorted((self.home / '.adm-backups/previous/claude').iterdir())[-1] / 'adm'
        self.assertTrue((kept / 'tools').is_dir())
        rc, out = self.run_resident('rollback', updater=kept)
        self.assertEqual(rc, 0, out)
        self.assertEqual(tree_hash(self.claude_t()), old_tree, out)
        rc, out = self.run_resident('verify', '--claude')
        self.assertEqual(rc, 0, out)
        before = snapshot(self.home)
        rc, out = self.run_resident('update', '--test-release-source', self.serve().url, '--test-gh', self.fake_gh('exists-bad'))
        self.assertNotEqual(rc, 0, out)
        self.assertIn('did NOT verify', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)

    def test_40_migration_from_v1_0_1(self):
        """A copy installed by the real v1.0.1 installer updates to a release with the resident updater."""
        old_pkg = self.tmp / 'pkg-v1.0.1'
        shutil.copytree(self.pkg, old_pkg)
        for f in ('install.sh', 'install.ps1'):
            r = subprocess.run(['git', '-C', str(REPO), 'show', f'v1.0.1:{f}'], capture_output=True)
            if r.returncode != 0:
                self.skipTest('the v1.0.1 tag is not available in this checkout')
            (old_pkg / f).write_bytes(r.stdout)
        shutil.rmtree(old_pkg / 'skill/adm/tools')
        (old_pkg / 'VERSION').write_text('1.0.1\n', encoding='utf-8', newline='\n')
        self.make_user_config()
        rc, out = self.run_installer('install', pkg=old_pkg)
        self.assertEqual(rc, 0, out)
        self.assertFalse((self.claude_t() / 'tools').exists())
        new = self.make_pkg('1.2.0', 'new')
        self.publish(new, '1.2.0')
        rc, out = self.run_installer('update', '--from-release', *self.rel_args(), pkg=old_pkg)   # the v1.0.1 updater
        self.assertEqual(rc, 0, out)
        self.assertIn('updated v1.0.1 -> v1.2.0', out)
        self.assertTrue((self.claude_t() / 'tools/adm-update.sh').is_file())
        rc, out = self.run_resident('verify')
        self.assertEqual(rc, 0, out)
        rc, out = self.run_resident('rollback')
        self.assertEqual(rc, 0, out)
        self.assertIn('has no resident updater', out)                 # and how to update again
        self.assertFalse((self.claude_t() / 'tools').exists())       # back to the v1.0.1 copy, without an updater
        rc, out = self.run_installer('verify', pkg=old_pkg)
        self.assertEqual(rc, 0, out)

    # -- v1.1.0: plugin coexistence and version mismatches -----------------------------------------------------
    def test_41_plugin_and_script_coexistence(self):
        """verify/doctor/install warn when ADM is also a Claude Code plugin; nothing of the plugin is touched."""
        self.make_user_config()
        self.fake_plugin(version='1.0.9', auto=True)
        plugin_files = snapshot(self.home / '.claude/plugins')
        settings = (self.home / '.claude/settings.json').read_bytes()
        rc, out = self.run_installer('install', '--claude')
        self.assertEqual(rc, 0, out)
        self.assertIn('also installed as a Claude Code plugin', out)
        rc, out = self.run_installer('verify')
        self.assertEqual(rc, 0, out)
        self.assertIn('ADM is also installed as a Claude Code plugin (adm@autonomous-delivery-mode v1.0.9', out)
        self.assertIn('/adm:adm runs the plugin copy', out)
        self.assertIn('version mismatch: plugin copy v1.0.9', out)
        self.assertIn('auto-update is on', out)
        self.assertEqual(diff(plugin_files, snapshot(self.home / '.claude/plugins')), [])
        self.assertEqual(settings, (self.home / '.claude/settings.json').read_bytes())
        rc, out = self.run_resident('version')
        self.assertIn('claude plugin: adm@autonomous-delivery-mode v1.0.9', out)
        # Plugin only: reported as installed, with the user's own update commands.
        self.run_installer('uninstall', '--claude')
        self.fake_plugin(version='1.1.0', disabled=True)
        rc, out = self.run_installer('verify', '--claude')
        self.assertEqual(rc, 0, out)
        self.assertIn('installed as a Claude Code plugin', out)
        self.assertIn('claude plugin update adm@autonomous-delivery-mode', out)
        self.assertIn('installed but disabled', out)
        # Another plugin named adm competes for the bare name.
        self.fake_plugin(adm=False)
        rc, out = self.run_installer('verify', '--claude')
        self.assertIn('another Claude Code plugin named adm', out)

    def test_42_version_mismatch_between_providers(self):
        """verify warns when Claude Code and Codex have different versions."""
        self.make_user_config()
        self.run_installer('install', '--claude', pkg=self.make_pkg('1.1.0', 'a'))
        self.run_installer('install', '--codex', pkg=self.make_pkg('1.2.0', 'b'))
        rc, out = self.run_installer('verify', pkg=self.make_pkg('1.2.0', 'c'))
        self.assertIn('version mismatch: Claude Code has v1.1.0, Codex has v1.2.0', out)

    # -- review fixes ----------------------------------------------------------------------------------------
    def test_43_stale_temp_cleanup_never_fails_the_run(self):
        """H1: an old adm-update.* folder without the marker made every resident action exit 1 without output."""
        if KIND != 'sh':
            self.skipTest('the temporary copy exists only in the shell updater')
        self.make_user_config()
        self.run_installer('install', '--claude')
        tmpdir = self.tmp / 'tmpdir'
        old = tmpdir / 'adm-update.zzzzzz'
        old.mkdir(parents=True)
        (old / 'something').write_text('not ours', encoding='utf-8')
        os.utime(old, (0, 86400 * 365))                          # far older than a day
        env = dict(self.env, TMPDIR=str(tmpdir).replace('\\', '/'))
        for action in ('version', 'verify'):
            rc, out = self.run_resident(action, env=env)
            self.assertEqual(rc, 0, f'{action}\n{out}')
            self.assertTrue(out.strip(), action)
        self.assertTrue(old.is_dir(), 'a folder without the marker must be left alone')

    def test_44_test_options_are_refused_outside_the_test_suite(self):
        """M5: --test-* options (a fake gh, a test source, faults) don't work in normal use."""
        self.make_user_config()
        self.run_installer('install', '--claude')
        env = {k: v for k, v in self.env.items() if k != 'ADM_UPDATER_TEST'}
        before = snapshot(self.home)
        for args in (['update', '--from-release', '--test-gh', self.fake_gh('exists-good')],
                     ['check-update', '--test-release-source', self.serve().url],
                     ['update', '--test-fault', 'swap:claude'], ['check-update', '--test-block-network']):
            rc, out = self.run_installer(*args, env=env)
            self.assertEqual(rc, 2, f'{args}\n{out}')
            self.assertIn('refused outside the test suite', out)
            rc, out = self.run_resident(*args, env=env)
            self.assertEqual(rc, 2, f'{args}\n{out}')
            self.assertIn('refused outside the test suite', out)
            self.assertNotIn('verified', out)
        self.assertEqual(diff(before, snapshot(self.home)), [])

    def test_45_rollback_across_a_major_version_needs_the_flag(self):
        """M4: rollback honors the major-version guard too."""
        self.make_user_config()
        old = self.make_pkg('1.1.0', 'old')
        self.run_installer('install', '--claude', pkg=old)
        old_tree = tree_hash(self.claude_t())
        major = self.make_pkg('2.0.0', 'major', spec_version='2.0.0')
        rc, out = self.run_installer('update', '--claude', '--allow-major', pkg=major)
        self.assertEqual(rc, 0, out)
        before = snapshot(self.home)
        rc, out = self.run_resident('rollback')
        self.assertNotEqual(rc, 0, out)
        self.assertIn('crosses a major version', out)
        self.assertEqual(diff(before, snapshot(self.home)), [], out)
        rc, out = self.run_resident('rollback', '--allow-major')
        self.assertEqual(rc, 0, out)
        self.assertEqual(tree_hash(self.claude_t()), old_tree)

    def test_46_concurrent_runs_are_locked_out(self):
        """L6: a run refuses while another holds the target's lock; a lock older than an hour is taken over."""
        self.make_user_config()
        old = self.make_pkg('1.1.0', 'old')
        self.run_installer('install', '--claude', pkg=old)
        lock = self.home / '.claude' / '.adm-lock-claude'
        lock.mkdir()
        new = self.make_pkg('1.2.0', 'new')
        before = snapshot(self.claude_t())
        for args in (('update', '--claude'), ('uninstall', '--claude')):
            rc, out = self.run_installer(*args, pkg=new)
            self.assertNotEqual(rc, 0, out)
            self.assertIn('another installer or updater run', out)
        self.assertEqual(diff(before, snapshot(self.claude_t())), [])
        os.utime(lock, (0, 3600))
        rc, out = self.run_installer('update', '--claude', pkg=new)
        self.assertEqual(rc, 0, out)
        self.assertIn('removed a lock older than an hour', out)
        self.assert_pkg_installed(self.claude_t(), new)
        self.assertFalse(lock.exists(), 'the lock is released after the run')

    def test_47_test_release_source_from_the_environment(self):
        """ADM_UPDATER_TEST_RELEASE_SOURCE counts only with ADM_UPDATER_TEST=1, under the --test-release-source rules."""
        self.make_user_config()
        old = self.make_pkg('1.1.0', 'old')
        self.run_installer('install', pkg=old)
        new = self.make_pkg('1.2.0', 'new')
        self.publish(new, '1.2.0')
        srv = self.serve()
        # Without the test switch the variable is ignored: no TEST MODE, no request to the local source (offline action).
        plain = {k: v for k, v in self.env.items() if k != 'ADM_UPDATER_TEST'}
        plain['ADM_UPDATER_TEST_RELEASE_SOURCE'] = srv.url
        before = snapshot(self.home)
        for run in (self.run_resident, self.run_installer):
            rc, out = run('version', env=plain)
            self.assertEqual(rc, 0, out)
            self.assertIn('ADM_UPDATER_TEST_RELEASE_SOURCE is ignored outside the test suite', out)
            self.assertNotIn('TEST MODE', out)
        self.assertEqual(srv.requests, [])
        self.assertEqual(diff(before, snapshot(self.home)), [])
        # With the test switch it is the release source, labelled TEST MODE, and nothing is reported as verified.
        test_env = dict(self.env, ADM_UPDATER_TEST_RELEASE_SOURCE=srv.url)
        rc, out = self.run_resident('check-update', env=test_env)
        self.assertEqual(rc, 0, out)
        self.assertIn('TEST MODE', out)
        self.assertIn(f'TEST release source {srv.url}', out)
        self.assertIn('An update is available', out)
        rc, out = self.run_resident('update', '--test-gh', self.fake_gh('exists-good'), env=test_env)
        self.assertEqual(rc, 0, out)
        self.assertIn('attestation stand-in passed (TEST MODE, not a verification)', out)
        self.assertNotIn('attestation: verified', out)
        self.assertNotIn('attestation verified', out)
        self.assert_pkg_installed(self.claude_t(), new)
        # The loopback-only rule applies to the variable too.
        rc, out = self.run_resident('check-update', env=dict(self.env, ADM_UPDATER_TEST_RELEASE_SOURCE='http://example.com:80'))
        self.assertEqual(rc, 2, out)
        self.assertIn('127.0.0.1', out)


if __name__ == '__main__':
    print(f'installer under test: {KIND}')
    unittest.main(verbosity=2)
