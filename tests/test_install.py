"""Installer tests for Autonomous Delivery Mode (ADM).

Runs the real installer against throwaway home folders and checks, by hashing every file before and after, that
it only ever touches the adm skill folders. No network, no model calls, no real configuration is used.

    python tests/test_install.py                      # shell installer (sh install.sh)
    ADM_INSTALLER=ps1  python tests/test_install.py   # Windows PowerShell 5.1 (install.ps1)
    ADM_INSTALLER=pwsh python tests/test_install.py   # PowerShell 7 (install.ps1)
"""
import hashlib
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
KIND = os.environ.get('ADM_INSTALLER', 'sh')
PKG_FILES = ['SKILL.md', 'agents/openai.yaml', 'references/ADM-RECORD-FORMAT.md', 'references/ADM-SPEC.md']


def _rm(path):
    def onerr(func, p, _exc):
        os.chmod(p, stat.S_IWRITE)
        func(p)
    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=onerr)
    else:
        shutil.rmtree(path, onerror=onerr)


def snapshot(root):
    """{relative path: sha256 or '<dir>'} for everything below root."""
    out = {}
    for dirpath, dirnames, filenames in os.walk(root):
        for d in dirnames:
            out[os.path.relpath(os.path.join(dirpath, d), root).replace('\\', '/')] = '<dir>'
        for f in filenames:
            p = os.path.join(dirpath, f)
            out[os.path.relpath(p, root).replace('\\', '/')] = hashlib.sha256(Path(p).read_bytes()).hexdigest()
    return out


def diff(a, b):
    return sorted(k for k in set(a) | set(b) if a.get(k) != b.get(k))


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='adm-test-'))
        self.home = self.tmp / 'home'
        self.home.mkdir()
        self.pkg = self.tmp / 'pkg'
        shutil.copytree(REPO / 'skill', self.pkg / 'skill')
        for f in ('install.sh', 'install.ps1', 'VERSION'):
            shutil.copy2(REPO / f, self.pkg / f)
        self.env = {k: v for k, v in os.environ.items() if k not in ('CLAUDE_CONFIG_DIR', 'CODEX_HOME')}

    def tearDown(self):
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

    def run_installer(self, *args, env=None, pkg=None):
        pkg = pkg or self.pkg
        e = dict(self.env if env is None else env)
        if KIND == 'sh':
            e['HOME'] = str(self.home).replace('\\', '/')
            cmd = ['sh', str(pkg / 'install.sh').replace('\\', '/')] + list(args)
        else:
            exe = 'powershell' if KIND == 'ps1' else 'pwsh'
            mapped = []
            for a in args:
                mapped.append({'--claude': '-Claude', '--codex': '-Codex', '--codex-legacy': '-CodexLegacy',
                               '--force': '-Force', '--dry-run': '-DryRun'}.get(a, a))
            cmd = [exe, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(pkg / 'install.ps1')] + mapped + \
                  ['-HomeDir', str(self.home)]
        r = subprocess.run(cmd, capture_output=True, text=True, env=e, timeout=180)
        return r.returncode, r.stdout + r.stderr

    def claude_t(self):
        return self.home / '.claude/skills/adm'

    def codex_t(self):
        return self.home / '.agents/skills/adm'

    def assert_pkg_installed(self, t):
        for f in PKG_FILES:
            self.assertEqual((t / f).read_bytes(), (self.pkg / 'skill/adm' / f).read_bytes(), f)
        self.assertTrue((t / '.adm-install').is_file())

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
        self.assertIn('0.9.0 -> v1.0.0', out)
        self.assert_pkg_installed(self.claude_t())
        self.assertIn('version=1.0.0', (self.claude_t() / '.adm-install').read_text(encoding='utf-8'))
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


if __name__ == '__main__':
    print(f'installer under test: {KIND}')
    unittest.main(verbosity=2)
