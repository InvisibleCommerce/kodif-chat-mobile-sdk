"""Exercise the real merge script against synthetic GitHub responses, never GitHub."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "scripts/merge-dependabot.sh"
HEAD = "a" * 40
REPO = "InvisibleCommerce/kodif-chat-mobile-sdk"
FAKE_GH = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
d = json.loads(Path(os.environ['FIXTURE']).read_text())
a = sys.argv[1:]
if d.get('second_pull') and any('/pulls/18' in x or 'dependabot%2Fsecond' in x for x in a):
    d['pull']['number'] = 18
    d['pull']['head']['ref'] = 'dependabot/second'
    d['activity_denied'] = False
    d['reject_merge'] = False
if '--method' in a:
    with open(os.environ['WRITES'], 'a') as f:
        f.write(json.dumps(a) + '\n')
    if d.get('reject_merge'):
        sys.exit(1)
    print(json.dumps({'merged': True}))
elif a[0] == 'pr':
    print(json.dumps(d['snapshot']))
elif any('state=open' in x for x in a):
    print(json.dumps([d['listing']]))
elif any('/commits?' in x for x in a):
    print(json.dumps([d['commits']]))
elif any('/activity?' in x for x in a):
    if d.get('activity_denied'):
        sys.exit(1)
    print(json.dumps([d['activity']]))
else:
    print(json.dumps(d['pull']))
'''


class DependabotMergeTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        gh = self.root / "gh"
        gh.write_text(FAKE_GH)
        gh.chmod(0o755)
        self.pull = {
            "number": 17, "state": "open", "draft": False,
            "user": {"login": "dependabot[bot]"}, "base": {"ref": "main"},
            "head": {"sha": HEAD, "ref": "dependabot/gradle/android/group",
                     "repo": {"full_name": REPO}},
        }
        self.data = {
            "listing": [self.pull], "pull": self.pull,
            "snapshot": {
                "headRefOid": HEAD, "reviewDecision": "APPROVED",
                "statusCheckRollup": [
                    {"__typename": "CheckRun", "name": "Merge Dependabot updates", "status": "IN_PROGRESS"},
                    {"__typename": "CheckRun", "name": "approved", "status": "COMPLETED", "conclusion": "SUCCESS"},
                    {"__typename": "CheckRun", "status": "COMPLETED", "conclusion": "SUCCESS"},
                    {"__typename": "StatusContext", "state": "SUCCESS"},
                ],
            },
            "commits": [{"sha": HEAD, "author": {"login": "dependabot[bot]"},
                         "commit": {"verification": {"verified": True}}}],
            "activity": [{"after": HEAD, "actor": {"login": "dependabot[bot]"}}],
        }

    def run_script(self):
        fixture = self.root / "fixture.json"
        fixture.write_text(json.dumps(self.data))
        writes = self.root / "writes.jsonl"
        env = {**os.environ, "PATH": str(self.root) + os.pathsep + os.environ["PATH"],
               "GITHUB_REPOSITORY": REPO, "FIXTURE": str(fixture), "WRITES": str(writes),
               "GH_TOKEN": "synthetic-unused-token"}
        result = subprocess.run(["bash", str(SCRIPT)], env=env, capture_output=True, text=True)
        mutations = [json.loads(x) for x in writes.read_text().splitlines()] if writes.exists() else []
        return result, mutations

    def test_approved_green_existing_pull_merges_exact_head_without_approving(self):
        result, mutations = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(mutations), 1)
        self.assertIn(f"repos/{REPO}/pulls/17/merge", mutations[0])
        self.assertIn("sha=" + HEAD, mutations[0])
        self.assertIn("PUT", mutations[0])

    def test_incomplete_or_failed_checks_and_missing_approval_wait(self):
        cases = [("reviewDecision", "REVIEW_REQUIRED"), ("statusCheckRollup", []),
                 ("statusCheckRollup", [{"__typename": "CheckRun", "status": "IN_PROGRESS"}]),
                 ("statusCheckRollup", [{"__typename": "CheckRun", "status": "COMPLETED", "conclusion": "FAILURE"}]),
                 ("statusCheckRollup", [{"__typename": "CheckRun", "status": "COMPLETED", "conclusion": "SKIPPED"}])]
        for key, value in cases:
            with self.subTest(value=value):
                original = self.data['snapshot'][key]
                self.data['snapshot'][key] = value
                result, mutations = self.run_script()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(mutations, [])
                self.data['snapshot'][key] = original

    def test_human_push_unsigned_commit_or_moving_head_is_left_open(self):
        for change in ["human_push", "unsigned", "moved"]:
            with self.subTest(change=change):
                original = json.loads(json.dumps(self.data))
                if change == "human_push":
                    self.data['activity'][0]['actor']['login'] = 'person'
                elif change == "unsigned":
                    self.data['commits'][0]['commit']['verification']['verified'] = False
                else:
                    self.data['pull']['head']['sha'] = 'b' * 40
                result, mutations = self.run_script()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(mutations, [])
                self.data = original

    def test_draft_human_and_fork_pulls_are_excluded(self):
        for change in ["draft", "human", "fork"]:
            with self.subTest(change=change):
                original = json.loads(json.dumps(self.data))
                if change == "draft":
                    self.data['listing'][0]['draft'] = True
                elif change == "human":
                    self.data['listing'][0]['user']['login'] = 'person'
                else:
                    self.data['listing'][0]['head']['repo']['full_name'] = 'outsider/fork'
                result, mutations = self.run_script()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(mutations, [])
                self.data = original

    def test_denied_activity_read_fails_without_merging(self):
        self.data['activity_denied'] = True
        result, mutations = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(mutations, [])

    def test_merge_api_rejection_is_not_reported_as_success(self):
        self.data['reject_merge'] = True
        result, mutations = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(mutations), 1)
        self.assertNotIn("Merged Dependabot", result.stdout)

    def test_one_rejected_pull_does_not_block_the_next_green_pull(self):
        for failure in ['reject_merge', 'activity_denied']:
            with self.subTest(failure=failure):
                second = json.loads(json.dumps(self.pull))
                second['number'] = 18
                second['head']['ref'] = 'dependabot/second'
                self.data['listing'] = [self.pull, second]
                self.data['second_pull'] = True
                self.data[failure] = True
                result, mutations = self.run_script()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"repos/{REPO}/pulls/18/merge", mutations[-1])
                self.assertIn('Merged Dependabot PR 18', result.stdout)
                self.data[failure] = False
                (self.root / 'writes.jsonl').unlink()


if __name__ == "__main__":
    unittest.main()
