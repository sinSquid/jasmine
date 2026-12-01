"""Run workflow signing steps with a fake APK, key and signer in a temp repo."""
import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent


def signing_command(workflow):
    section = workflow.split('- name: Sign APK (Android)', 1)[1]
    section = section.split('\n      -', 1)[0]
    lines = section.splitlines()
    for index, line in enumerate(lines):
        if line.strip().startswith('run:'):
            value = line.strip().partition(':')[2].strip()
            if value == '|':
                return '\n'.join(row[10:] for row in lines[index + 1:] if row.strip())
            return value
    raise AssertionError('No signing step')


class SigningWorkflowTest(unittest.TestCase):
    def run_signing(self, workflow, exit_code):
        with tempfile.TemporaryDirectory(prefix='jasmine-signing-unit-') as temporary:
            root = Path(temporary)
            (root / 'scripts').mkdir()
            shutil.copyfile(ROOT / 'scripts/sign-apk-github-actions.sh',
                            root / 'scripts/sign-apk-github-actions.sh')
            apk = root / 'build/app/outputs/flutter-apk/app-release.apk'
            apk.parent.mkdir(parents=True)
            apk.write_bytes(b'synthetic APK')
            signer = root / 'sdk/build-tools/30.0.2/apksigner'
            signer.parent.mkdir(parents=True)
            report = root / 'report.json'
            signer.write_text('#!' + sys.executable + '\n' + '''
import json, os, pathlib, sys
args = sys.argv[1:]
assert args[0] == 'sign'
key = pathlib.Path(args[args.index('--ks') + 1])
assert key.read_bytes() == b'synthetic key'
assert (key.stat().st_mode & 0o777) == 0o600
assert args[args.index('--ks-pass') + 1] == 'env:KEY_PASSWORD'
assert os.environ['KEY_PASSWORD'] == '  fixture password * with  spaces  '
assert os.environ['KEY_PASSWORD'] not in args
pathlib.Path(os.environ['SIGN_REPORT']).write_text(json.dumps({'key': str(key)}))
sys.exit(int(os.environ['SIGN_EXIT']))
''')
            signer.chmod(0o755)
            private = root / 'private'
            private.mkdir()
            environment = dict(os.environ, ANDROID_HOME=str(root / 'sdk'),
                               KEY_FILE_BASE64=base64.b64encode(b'synthetic key').decode(),
                               KEY_PASSWORD='  fixture password * with  spaces  ',
                               SIGN_REPORT=str(report), SIGN_EXIT=str(exit_code), TMPDIR=str(private))
            environment.pop('APKSIGNER', None)
            result = subprocess.run(
                ['sh', '-eu', '-c', signing_command(workflow)], cwd=root, env=environment,
                capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, exit_code, result.stdout + result.stderr)
            key = Path(json.loads(report.read_text())['key'])
            self.assertFalse(key.exists())
            self.assertFalse(key.parent.exists())
            self.assertFalse((root / 'key.jks').exists())
            self.assertFalse((root / 'key.jks.base64').exists())

    def test_workflows_preserve_password_and_clean_successful_signing_key(self):
        for path in ('Build.yml', 'Release.yml'):
            with self.subTest(workflow=path):
                self.run_signing((ROOT / '.github/workflows' / path).read_text(), 0)

    def test_workflows_clean_signing_key_when_signer_fails(self):
        for path in ('Build.yml', 'Release.yml'):
            with self.subTest(workflow=path):
                self.run_signing((ROOT / '.github/workflows' / path).read_text(), 7)


class ReleaseAssetTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('jq'), 'jq is required for the release matrix filter')
    def test_asset_check_uses_filename_even_when_release_label_is_blank(self):
        workflow = (ROOT / '.github/workflows/Release.yml').read_text()
        guard = next(line.strip() for line in workflow.splitlines()
                     if line.strip().startswith('if ! jq ') and 'release_assets.json' in line)
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            filename = 'jasmine-arm64-v1.7.27.apk'
            (directory / 'release_assets.json').write_text(
                json.dumps({'assets': [{'name': filename, 'label': None}]})
            )
            for name, expected in ((filename, 'existing'), ('missing.apk', 'missing')):
                with self.subTest(asset=name):
                    result = subprocess.run(
                        ['sh', '-eu', '-c', guard + ' echo missing; else echo existing; fi'],
                        env=dict(os.environ, asset_name=name), cwd=directory, check=True,
                        capture_output=True, text=True, timeout=5,
                    )
                    self.assertEqual(result.stdout.strip(), expected)

    def test_existing_asset_is_preserved_on_all_upload_paths(self):
        for workflow in ('Release.yml', 'ReleaseForOhos.yml'):
            text = (ROOT / '.github/workflows' / workflow).read_text()
            uploads = [line.strip() for line in text.splitlines()
                       if line.lstrip().startswith('gh release upload ')]
            self.assertTrue(uploads, workflow)
            for command in uploads:
                with self.subTest(workflow=workflow, command=command), tempfile.TemporaryDirectory() as temporary:
                    directory = Path(temporary)
                    asset = directory / 'existing.apk'
                    asset.write_bytes(b'published build')
                    fake_gh = directory / 'gh'
                    fake_gh.write_text('#!/bin/sh\n'
                                       'test "$1 $2" = "release upload" || exit 3\n'
                                       'for value do\n'
                                       '  if [ "$value" = --clobber ]; then\n'
                                       '    printf replacement > "$PUBLISHED_ASSET"\n'
                                       '    exit 0\n'
                                       '  fi\n'
                                       'done\n'
                                       'exit 1\n')
                    fake_gh.chmod(0o755)
                    result = subprocess.run(
                        ['sh', '-eu', '-c', command], cwd=directory,
                        env=dict(os.environ, PATH=f'{directory}{os.pathsep}{os.environ["PATH"]}',
                                 VERSION='v1.7.27', asset_name=asset.name, PUBLISHED_ASSET=str(asset)),
                        capture_output=True, text=True, timeout=5,
                    )
                    self.assertEqual(asset.read_bytes(), b'published build')
                    self.assertEqual(result.returncode, 1)


if __name__ == '__main__':
    unittest.main()
