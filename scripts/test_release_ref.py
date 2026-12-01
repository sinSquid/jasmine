"""Release-ref checks against local temporary Git repositories; no remote calls."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from check_release_ref import check_release_ref

ROOT = Path(__file__).resolve().parent.parent


class ReleaseRefTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='jasmine-release-ref-')
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name) / 'checkout'
        self.root.mkdir()
        environment = {key: value for key, value in os.environ.items()
                       if not key.startswith('GIT_')}
        self.environment = patch.dict(os.environ, environment, clear=True)
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.git('init', '--quiet')
        self.git('config', 'user.name', 'Release fixture')
        self.git('config', 'user.email', 'fixture@example.invalid')
        self.git('config', 'commit.gpgsign', 'false')
        self.git('config', 'tag.gpgsign', 'false')
        (self.root / 'ci').mkdir()
        self.version = 'v9.8.7'
        (self.root / 'ci/version.code.txt').write_text(self.version + '\n')
        self.git('add', 'ci/version.code.txt')
        self.git('commit', '--quiet', '-m', 'fixture initial version')
        self.commit = self.git('rev-parse', 'HEAD')

    def git(self, *arguments, data=None):
        result = subprocess.run(['git', *arguments], cwd=self.root,
                                input=data, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def add_origin(self):
        origin = self.root.parent / 'origin.git'
        self.git('clone', '--bare', '--quiet', str(self.root), str(origin))
        self.git('remote', 'add', 'origin', str(origin))
        return origin

    def test_missing_tag_is_allowed_without_creating_one(self):
        self.assertEqual(check_release_ref(self.root, self.commit),
                         (self.version, self.commit, False))
        self.assertEqual(self.git('tag', '--list'), '')

    def test_upload_only_workflow_rejects_missing_tag_before_any_build(self):
        with self.assertRaisesRegex(ValueError, 'must already exist'):
            check_release_ref(self.root, self.commit, require_tag=True)
        self.assertEqual(self.git('tag', '--list'), '')

    def test_matching_lightweight_and_annotated_tags_are_allowed(self):
        for annotated in (False, True):
            with self.subTest(annotated=annotated):
                arguments = ('-a', self.version, '-m', 'fixture tag') if annotated else (self.version,)
                self.git('tag', *arguments)
                self.assertEqual(check_release_ref(self.root, self.commit),
                                 (self.version, self.commit, True))
                self.assertEqual(check_release_ref(self.root, self.commit, require_tag=True),
                                 (self.version, self.commit, True))
                self.git('tag', '-d', self.version)

    def test_old_tag_cannot_receive_assets_built_from_new_commit(self):
        self.git('tag', self.version)
        (self.root / 'change.txt').write_text('new source for the same version')
        self.git('add', 'change.txt')
        self.git('commit', '--quiet', '-m', 'fixture later source')
        newer = self.git('rev-parse', 'HEAD')
        with self.assertRaisesRegex(ValueError, 'different commit'):
            check_release_ref(self.root, newer)
        self.assertEqual(self.git('rev-parse', 'HEAD'), newer)
        self.assertEqual(self.git('rev-parse', f'refs/tags/{self.version}'), self.commit)
        self.assertEqual(self.git('status', '--porcelain'), '')

    def test_wrong_workflow_commit_is_rejected_even_without_tag(self):
        with self.assertRaisesRegex(ValueError, 'workflow commit'):
            check_release_ref(self.root, '0' * 40)
        with self.assertRaisesRegex(ValueError, 'workflow commit'):
            check_release_ref(self.root, 'HEAD')
        self.assertEqual(self.git('tag', '--list'), '')

    def test_invalid_tag_and_non_commit_tag_are_rejected(self):
        version = self.root / 'ci/version.code.txt'
        version.write_text('../invalid\n')
        with self.assertRaisesRegex(ValueError, 'tag name'):
            check_release_ref(self.root)
        version.write_text(self.version + '\n')
        blob = self.git('hash-object', '-w', '--stdin', data='fixture blob')
        self.git('tag', self.version, blob)
        with self.assertRaisesRegex(ValueError, 'does not identify a commit'):
            check_release_ref(self.root)

    def test_workflow_checks_fetched_tags_before_any_release_write(self):
        workflow = (ROOT / '.github/workflows/Release.yml').read_text()
        section = workflow.split('\n  check_release:\n', 1)[1]
        section = section.split('\n  build_release_assets:\n', 1)[0]
        self.assertIn('fetch-depth: 0', section)
        create = section.index('gh release create')
        confirm = section.index('python3 scripts/check_release_ref.py --remote --require-tag')
        self.assertNotIn('--require-tag', section[:create])
        self.assertLess(section.index('python3 scripts/check_release_ref.py'), create)
        self.assertLess(create, confirm)
        self.assertLess(confirm,
                        section.index('gh release view $VERSION --json assets'))

    def test_remote_verification_notices_tag_created_after_checkout(self):
        self.git('commit', '--allow-empty', '--quiet', '-m', 'other release source')
        newer = self.git('rev-parse', 'HEAD')
        self.git('checkout', '--detach', '--quiet', self.commit)
        origin = self.add_origin()
        self.assertFalse(check_release_ref(self.root, self.commit)[2])
        with self.assertRaisesRegex(ValueError, 'must already exist'):
            check_release_ref(self.root, self.commit, require_tag=True, remote=True)
        self.git('--git-dir', str(origin), 'update-ref', f'refs/tags/{self.version}', newer)
        with self.assertRaisesRegex(ValueError, 'different commit'):
            check_release_ref(self.root, self.commit, require_tag=True, remote=True)
        self.assertEqual(self.git('tag', '--list'), '')

    def test_upload_checks_fresh_remote_refs_instead_of_checkout_tags(self):
        self.git('tag', '-a', self.version, '-m', 'fixture annotated release')
        old_tag = self.git('rev-parse', f'refs/tags/{self.version}')
        self.git('commit', '--allow-empty', '--quiet', '-m', 'other release source')
        newer = self.git('rev-parse', 'HEAD')
        self.git('checkout', '--detach', '--quiet', self.commit)
        origin = self.add_origin()
        reference = f'refs/tags/{self.version}'
        self.assertEqual(check_release_ref(self.root, self.commit, remote=True),
                         (self.version, self.commit, True))
        env = dict(os.environ, VERSION=self.version, GITHUB_SHA=self.commit)
        for workflow, uploads in [('Release.yml', 3), ('ReleaseForOhos.yml', 1)]:
            lines = (ROOT / '.github/workflows' / workflow).read_text().splitlines()
            upload_lines = [i for i, line in enumerate(lines)
                            if line.strip().startswith('gh release upload ')]
            self.assertEqual(len(upload_lines), uploads)
            for upload in upload_lines:
                with self.subTest(workflow=workflow, line=upload + 1):
                    if '$env:GITHUB_SHA' in lines[upload - 1]:
                        self.assertIn('git fetch --no-tags --depth=1', lines[upload - 5])
                        self.assertIn('if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }',
                                      lines[upload - 4])
                        self.assertIn("'FETCH_HEAD^{commit}'", lines[upload - 3])
                        self.assertIn('if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }',
                                      lines[upload - 2])
                        self.assertIn('throw ', lines[upload - 1])
                        continue
                    guard = '\n'.join(line.strip() for line in lines[upload - 3:upload + 1])
                    fake_upload = 'gh() { echo "fixture upload"; }\n'
                    for tag, succeeds in [(old_tag, True), (newer, False), (None, False)]:
                        if tag is None:
                            self.git('--git-dir', str(origin), 'update-ref', '-d', reference)
                        else:
                            self.git('--git-dir', str(origin), 'update-ref', reference, tag)
                        result = subprocess.run(['bash', '-c', fake_upload + guard],
                                                cwd=self.root, env=env, capture_output=True,
                                                text=True, timeout=10)
                        self.assertEqual(result.returncode == 0, succeeds, result.stderr)
                        self.assertEqual('fixture upload' in result.stdout, succeeds)
                    self.assertEqual(self.git('rev-parse', reference), old_tag)

    def test_ohos_uses_host_preflight_and_build_waits_for_it(self):
        workflow = (ROOT / '.github/workflows/ReleaseForOhos.yml').read_text()
        preflight = workflow.split('\n  verify-release-source:\n', 1)[1]
        preflight, build = preflight.split('\n  build-core:', 1)
        self.assertIn('runs-on: ubuntu-latest', preflight)
        self.assertIn('fetch-depth: 0', preflight)
        self.assertIn('python-version:', preflight)
        self.assertIn('python3 scripts/check_release_ref.py --require-tag', preflight)
        self.assertNotIn('container:', preflight)
        self.assertNotIn('gh release', preflight)
        self.assertRegex(build, r'\n    needs: verify-release-source\s')


if __name__ == '__main__':
    unittest.main()
