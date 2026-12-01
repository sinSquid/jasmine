#!/usr/bin/env python3
"""Read-only check that an existing release tag identifies this build's commit."""
import argparse
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parent.parent


def git(root, *arguments):
    return subprocess.run(['git', *arguments], cwd=root, capture_output=True,
                          text=True, timeout=15)


def tag_commit(root, reference, *, remote):
    if remote:
        peeled = reference + '^{}'
        found = git(root, 'ls-remote', '--exit-code', 'origin', reference, peeled)
        if found.returncode == 2:
            return None
        if found.returncode:
            raise ValueError('Unable to inspect the remote release tag')
        refs = {}
        for line in found.stdout.splitlines():
            commit, _, name = line.partition('\t')
            refs[name] = commit
        if reference not in refs:
            raise ValueError('Unable to resolve the remote release tag')
        return refs.get(peeled, refs[reference])

    found = git(root, 'show-ref', '--verify', '--quiet', reference)
    if found.returncode == 1:
        return None
    if found.returncode:
        raise ValueError('Unable to inspect the release tag')
    tagged = git(root, 'rev-parse', '--verify', reference + '^{commit}')
    if tagged.returncode:
        raise ValueError('The release tag does not identify a commit')
    return tagged.stdout.strip()


def check_release_ref(root, expected_commit=None, *, require_tag=False, remote=False):
    root = Path(root)
    version = (root / 'ci/version.code.txt').read_text().strip()
    reference = 'refs/tags/' + version
    if not version or git(root, 'check-ref-format', reference).returncode:
        raise ValueError('Invalid release version/tag name')
    head = git(root, 'rev-parse', '--verify', 'HEAD^{commit}')
    if head.returncode:
        raise ValueError('Unable to resolve the checked-out commit')
    commit = head.stdout.strip().lower()
    if expected_commit is not None:
        if (not re.fullmatch(r'(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})', expected_commit)
                or commit != expected_commit.lower()):
            raise ValueError('Checkout does not match the requested workflow commit')
    tagged = tag_commit(root, reference, remote=remote)
    if tagged is None:
        if require_tag:
            raise ValueError('The release tag must already exist for this workflow')
        # Preserve the existing workflow's first-release path. This check never
        # creates, moves, or pushes a tag, even when the tag is absent.
        return version, commit, False
    if tagged.lower() != commit:
        raise ValueError(
            f'Release tag {version} identifies a different commit; '
            'check out that tag or use a new release version')
    return version, commit, True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--commit', default=os.environ.get('GITHUB_SHA'))
    parser.add_argument('--require-tag', action='store_true',
                        help='Reject a missing tag for upload-only workflows')
    parser.add_argument('--remote', action='store_true',
                        help='Check the current tag on origin rather than the checkout snapshot')
    args = parser.parse_args()
    version, commit, exists = check_release_ref(
        ROOT, args.commit, require_tag=args.require_tag, remote=args.remote,
    )
    state = 'matches checkout' if exists else 'does not exist yet'
    print(f'Release tag {version} {state}; build commit {commit}')


if __name__ == '__main__':
    main()
