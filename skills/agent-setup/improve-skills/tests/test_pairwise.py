"""Run: python3 -m unittest discover skills/agent-setup/improve-skills/tests"""
import subprocess, sys, tempfile, unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import pairwise


def pairs(**cases):
    names = {"n": "new", "o": "old", "t": "tie", "f": "failed"}
    return [{"case": c, "outcome": names[x]} for c, xs in cases.items() for x in xs]


class Verdict(unittest.TestCase):
    def word(self, **cases):
        return pairwise.verdict(pairs(**cases))[0]

    def test_better_needs_a_clear_majority(self):
        self.assertEqual(self.word(a="nnn", b="nnt"), "BETTER")
        self.assertEqual(self.word(a="nnn", b="ntt"), "NOT PROVEN")

    def test_one_lost_case_blocks_better(self):
        self.assertEqual(self.word(a="nnnnn", b="nnnnn", c="oot"), "NOT PROVEN")

    def test_worse_needs_the_same_margin_as_better(self):
        self.assertEqual(self.word(a="ooo", b="oot"), "WORSE")
        self.assertEqual(self.word(a="ooo", b="nnn"), "NOT PROVEN")

    def test_all_ties_prove_nothing(self):
        self.assertEqual(self.word(a="ttt", b="ttt"), "NOT PROVEN")

    def test_a_failed_pair_blocks_better(self):
        self.assertEqual(self.word(a="nnn", b="nnf"), "NOT PROVEN")


class Compare(unittest.TestCase):
    def outcome(self, pick):
        """pick(a, b) plays the judge."""
        opts = SimpleNamespace(out=Path(tempfile.mkdtemp()))
        run = lambda version, *_: {"text": version}
        with mock.patch.object(pairwise, "run_skill", run), \
             mock.patch.object(pairwise, "judge", lambda case, a, b, *_: pick(a, b)):
            return pairwise.compare(Path("case"), 1, {"old": "OLD", "new": "NEW"}, "s", opts)["outcome"]

    def test_a_judge_that_always_picks_a_position_scores_a_tie(self):
        for side in "AB":
            self.assertEqual(self.outcome(lambda a, b: {"winner": side}), "tie")

    def test_a_steady_judge_is_credited_to_the_right_version(self):
        for _ in range(8):  # the starting order is random
            self.assertEqual(self.outcome(lambda a, b: {"winner": "A" if a == "NEW" else "B"}), "new")
            self.assertEqual(self.outcome(lambda a, b: {"winner": "A" if a == "OLD" else "B"}), "old")

    def test_a_judge_error_is_a_failure_not_a_tie(self):
        self.assertEqual(self.outcome(lambda a, b: {"error": "x"}), "failed")


class MainCheckout(unittest.TestCase):
    def test_a_linked_worktree_points_back_to_the_checkout_that_holds_the_cases(self):
        top = Path(tempfile.mkdtemp()).resolve()
        git = lambda *args: subprocess.run(["git", "-C", str(top / "repo"), "-c", "user.name=x", "-c", "user.email=x@localhost",
                                            "-c", "commit.gpgsign=false", *args], check=True, capture_output=True)
        (top / "repo").mkdir()
        git("init", "-q")
        git("commit", "-qm", "start", "--allow-empty")
        git("worktree", "add", "-q", str(top / "linked"))
        for checkout in ("repo", "linked"):
            self.assertEqual(pairwise.main_checkout(top / checkout), top / "repo")


if __name__ == "__main__":
    unittest.main()
