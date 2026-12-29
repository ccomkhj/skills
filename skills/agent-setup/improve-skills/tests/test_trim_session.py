"""Run: python3 -m unittest discover skills/agent-setup/improve-skills/tests"""
import json, subprocess, sys, tempfile, unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "trim_session.py"


def event(at, blocks, uid):
    return json.dumps({"type": "user", "uuid": uid, "timestamp": at, "message": {"role": "user", "content": blocks}})


class Trim(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        call = {"type": "tool_use", "id": "1", "name": "Bash", "input": {"command": "ls Acme-Shop"}}
        result = {"type": "tool_result", "tool_use_id": "1", "content": "ann@acme.io ghp_abcdefgh12345678 acme"}
        (self.dir / "in.jsonl").write_text("\n".join([
            event("2026-01-01T10:00", "hello ACME", "a"), event("2026-01-01T10:01", [call, result], "b"),
            event("2026-01-01T11:00", "the answer", "c"), '{"half a li']))

    def run_script(self, *args):
        return subprocess.run([sys.executable, str(SCRIPT), str(self.dir / "in.jsonl"),
                               str(self.dir / "out.jsonl"), *args], capture_output=True, text=True)

    def list_names(self, *names):
        (self.dir / ".inspect").mkdir()
        (self.dir / ".inspect" / "redact.txt").write_text("\n".join(names))

    def test_names_emails_and_tokens_are_gone_everywhere(self):
        self.list_names("someone else")
        self.assertEqual(self.run_script("--redact", "acme").returncode, 0)
        out = (self.dir / "out.jsonl").read_text().lower()
        for private in ("acme", "ann@", "ghp_"):
            self.assertNotIn(private, out)

    def test_the_slice_leaves_out_what_came_later(self):
        self.list_names("acme")
        self.run_script("--to", "2026-01-01T10:30")
        self.assertNotIn("the answer", (self.dir / "out.jsonl").read_text())

    def test_without_a_list_it_writes_nothing(self):
        for args in ([], ["--redact", "acme"]):  # --redact alone would leave the listed names readable
            self.assertNotEqual(self.run_script(*args).returncode, 0)
            self.assertFalse((self.dir / "out.jsonl").exists())

    def test_the_list_is_found_above_the_case(self):
        self.list_names("acme")
        case = self.dir / ".inspect" / "evals" / "s" / "case" / "files"
        case.mkdir(parents=True)
        subprocess.run([sys.executable, str(SCRIPT), str(self.dir / "in.jsonl"), str(case / "out.jsonl")],
                       capture_output=True, check=True)
        self.assertNotIn("acme", (case / "out.jsonl").read_text().lower())


if __name__ == "__main__":
    unittest.main()
