"""Behavior of sync.sh and the installs/remove/dry-run commands, each in a temporary HOME.

    python3 -m unittest discover -s skills/agent-setup/manage-context/tests
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SKILL_DIR = Path(__file__).resolve().parents[1]
SCRIPTS = SKILL_DIR / "scripts"
SYNC = next(p / "sync.sh" for p in SKILL_DIR.parents if (p / "sync.sh").is_file())  # survives a folder move
BODY = "\n".join(f"Step {i}: do the useful thing number {i}, then check it." for i in range(20))


def write_skill(folder: Path, body: str = "", front: str = "") -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    text = f"---\nname: {folder.name}\ndescription: What {folder.name} is for.\n{front}---\n{body or folder.name + BODY}\n"
    (folder / "SKILL.md").write_text(text)
    return folder


def tree(*roots: Path) -> dict:
    """Every path under the roots: link target, file text, or None for a folder."""
    out = {}
    for root in roots:
        for p in [root, *root.rglob("*")]:
            if os.path.lexists(p):
                out[str(p)] = os.readlink(p) if p.is_symlink() else p.read_text() if p.is_file() else None
    return out


class Case(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name).resolve()
        self.home = base / "home"
        self.claude, self.agents = self.home / ".claude/skills", self.home / ".agents/skills"
        self.claude.mkdir(parents=True)
        self.agents.mkdir(parents=True)
        self.project = base / "project"
        self.project.mkdir()
        self.repo = self.home / "repo"
        self.repo.mkdir()
        shutil.copy(SYNC, self.repo / "sync.sh")

    def cmd(self, *args, ok=True) -> str:
        env = {**os.environ, "HOME": str(self.home), "PYTHONDONTWRITEBYTECODE": "1"}
        p = subprocess.run([str(a) for a in args], env=env, cwd=self.project, capture_output=True, text=True)
        self.assertEqual(p.returncode == 0, ok, p.stdout + p.stderr)
        return p.stdout + p.stderr

    def sync(self, *args, **kw) -> str:
        return self.cmd("/bin/bash", self.repo / "sync.sh", *args, **kw)

    def skills(self, *args, **kw) -> str:
        return self.cmd(sys.executable, SCRIPTS / "skills.py", *args, **kw)

    def plan(self, actions: list, *args, **kw) -> str:
        f = self.home / "plan.json"
        f.write_text(json.dumps({"manage_context_plan": 1, "actions": actions}))
        return self.cmd(sys.executable, SCRIPTS / "apply_plan.py", f, *args, **kw)

    def undo(self, *args, **kw) -> str:
        last = max((self.home / ".claude/manage-context/undo").glob("*.json"))
        return self.cmd(sys.executable, SCRIPTS / "apply_plan.py", "--undo", last, *args, **kw)

    def settings(self, doc: dict, path: Path | None = None):
        path = path or self.home / ".claude/settings.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(doc))

    def state(self) -> dict:
        return tree(self.claude, self.agents, self.repo)

    def link_both(self, name: str, source: Path):
        for root in (self.claude, self.agents):
            (root / name).symlink_to(source)

    def lock(self, *names):
        (self.home / ".agents/.skill-lock.json").write_text(json.dumps({"skills": {n: {} for n in names}}))

    def paradev(self) -> Path:
        """A skills-dir plugin and the app's own copy of its skill in the other root."""
        plugin = self.claude / "paradev"
        (plugin / ".claude-plugin").mkdir(parents=True)
        (plugin / ".claude-plugin/plugin.json").write_text('{"name": "paradev"}')
        write_skill(plugin / "skills/browser", BODY)
        return write_skill(self.agents / "paradev-browser", "<!-- paradev-managed-skill v1 -->\n" + BODY)


class Sync(Case):
    def links(self, root: Path) -> dict:
        return {p.name: os.readlink(p) for p in root.iterdir() if p.is_symlink()}

    def test_links_every_skill_and_leaves_out_hidden_skipped_and_outside(self):
        write_skill(self.repo / "skills/cat/alpha")
        write_skill(self.repo / "skills/in-progress/cat/beta")
        write_skill(self.repo / "skills/cat/gamma")
        write_skill(self.repo / "skills/cat/.scratch/probe")
        write_skill(self.repo / "demos/outside")
        (self.repo / ".sync-skip").write_text("# not for daily use\n\n  gamma  # too noisy\n")
        self.sync()
        want = {"alpha": str(self.repo / "skills/cat/alpha"), "beta": str(self.repo / "skills/in-progress/cat/beta")}
        self.assertEqual(self.links(self.claude), want)
        self.assertEqual(self.links(self.agents), want)

    def test_prunes_only_links_into_this_repo(self):
        write_skill(self.repo / "skills/cat/alpha")
        write_skill(self.repo / ".scratch/probe")
        write_skill(self.repo / "skills/cat/gamma")
        (self.repo / ".sync-skip").write_text("gamma\n")
        other = write_skill(self.home / "other/elsewhere")
        (self.claude / "deleted").symlink_to(self.repo / "deleted")
        (self.claude / "deleted-relative").symlink_to("../../repo/old/skills/deleted")
        (self.claude / "probe").symlink_to(self.repo / ".scratch/probe")
        (self.claude / "gamma").symlink_to(self.repo / "skills/cat/gamma")
        (self.claude / "elsewhere").symlink_to(other)
        (self.claude / "dead-elsewhere").symlink_to(self.home / "other/gone")
        (self.claude / "neighbour").symlink_to(self.home / "repo-two/x")
        write_skill(self.claude / "real")
        self.sync()
        self.assertEqual(set(self.links(self.claude)), {"alpha", "elsewhere", "dead-elsewhere", "neighbour"})
        self.assertTrue((self.claude / "real/SKILL.md").is_file())

    def test_dry_run_prints_the_same_actions_and_changes_nothing(self):
        write_skill(self.repo / "skills/cat/alpha")
        write_skill(self.repo / "skills/cat/moved")
        (self.claude / "deleted").symlink_to(self.repo / "deleted")
        (self.claude / "moved").symlink_to(self.repo / "old/moved")
        shutil.rmtree(self.home / ".agents")
        before = tree(self.home)
        dry = self.sync("--dry-run")
        self.assertEqual(tree(self.home), before)
        self.assertEqual(dry.replace("Dry run: nothing changed.\n", ""), self.sync())
        self.assertNotEqual(tree(self.home), before)

    def test_second_run_changes_nothing(self):
        write_skill(self.repo / "skills/cat/alpha")
        (self.claude / "deleted").symlink_to(self.repo / "deleted")
        self.sync()
        before = self.state()
        out = self.sync()
        self.assertEqual(self.state(), before)
        self.assertNotRegex(out, "linked|updated|pruned")

    def test_unknown_option_is_an_error(self):
        write_skill(self.repo / "skills/cat/alpha")
        self.sync("--dryrun", ok=False)
        self.assertEqual(self.links(self.claude), {})


class Installs(Case):
    def records(self) -> dict:
        return {(g["name"], Path(r["root"]).parent.name): {**r, "problem": g["problem"], "managed_by": g["managed_by"]}
                for g in json.loads(self.skills("installs", "--json")) for r in g["installs"]}

    def test_every_status(self):
        self.link_both("shared", write_skill(self.repo / "skills/cat/shared"))
        self.link_both("gone", self.repo / "gone")
        self.link_both("probe", write_skill(self.repo / ".consult/scratch/probe"))
        write_skill(self.agents / "mine")
        write_skill(self.agents / "tool")
        (self.claude / "tool").symlink_to("../../.agents/skills/tool")
        self.lock("tool")
        (self.claude / "twin").symlink_to(write_skill(self.repo / "skills/cat/twin", BODY))
        write_skill(self.agents / "twin", BODY, front="license: MIT\n")
        (self.claude / "differs").symlink_to(write_skill(self.repo / "skills/cat/differs", "one way to do it"))
        write_skill(self.agents / "differs", "a completely unrelated text")
        self.paradev()
        write_skill(self.claude / ".trash/old")
        write_skill(self.claude / "synced/org/pdf")

        got = {k: (r["status"], r["problem"]) for k, r in self.records().items()}
        self.assertEqual(got, {
            ("shared", ".claude"): ("linked", False), ("shared", ".agents"): ("linked", False),
            ("gone", ".claude"): ("dead link", True), ("gone", ".agents"): ("dead link", True),
            ("probe", ".claude"): ("scratch", True), ("probe", ".agents"): ("scratch", True),
            ("mine", ".agents"): ("own folder", False),
            ("tool", ".claude"): ("linked", False), ("tool", ".agents"): ("own folder", False),
            ("twin", ".claude"): ("linked", True), ("twin", ".agents"): ("copy", True),
            ("differs", ".claude"): ("linked", False), ("differs", ".agents"): ("own folder", False),
            ("paradev-browser", ".agents"): ("copy", True),
        })

    def test_copy_names_its_original_and_managers_are_named(self):
        self.paradev()
        write_skill(self.agents / "tool")
        self.lock("tool")
        self.link_both("shared", write_skill(self.repo / "skills/cat/shared"))
        recs = self.records()
        self.assertEqual(recs["paradev-browser", ".agents"]["copy_of"], "paradev:browser")
        self.assertIn("paradev", recs["paradev-browser", ".agents"]["managed_by"])
        self.assertIn("skills CLI", recs["tool", ".agents"]["managed_by"])
        self.assertIsNone(recs["shared", ".claude"]["managed_by"])
        self.assertEqual(recs["shared", ".claude"]["manager"], {"kind": "repo", "name": "~/repo"})

    def test_text_lists_problems_and_counts_the_rest(self):
        self.link_both("shared", write_skill(self.repo / "skills/cat/shared"))
        self.link_both("gone", self.repo / "gone")
        out = self.skills("installs")
        self.assertIn("gone", out)
        self.assertIn("1 redundant · 1 healthy", out)
        self.assertNotIn("shared", out)
        self.assertIn("shared", self.skills("installs", "--all"))

    def test_inventory_broken_links_cover_both_roots(self):
        self.link_both("gone", self.repo / "gone")
        inv = json.loads(self.cmd(sys.executable, SCRIPTS / "inventory.py"))
        self.assertEqual(inv["broken_links"], ["~/.claude/skills/gone → ~/repo/gone", "~/.agents/skills/gone → ~/repo/gone"])


class Remove(Case):
    def test_remove_then_undo_restores_the_tree_exactly(self):
        self.link_both("alpha", write_skill(self.repo / "skills/cat/alpha"))
        self.link_both("gone", self.repo / "gone")
        folder = write_skill(self.agents / "mine")
        (folder / "notes.txt").write_text("keep me")
        (self.claude / "mine").symlink_to("../../.agents/skills/mine")
        before = self.state()
        self.skills("remove", "alpha", "gone", "mine", "--apply")
        for root in (self.claude, self.agents):
            self.assertEqual(list(root.iterdir()), [])
        self.assertTrue((self.repo / "skills/cat/alpha/SKILL.md").is_file())
        self.assertEqual((self.repo / ".sync-skip").read_text(), "alpha\n")
        kept = list((self.home / ".claude/manage-context/trash").rglob("notes.txt"))
        self.assertEqual([p.read_text() for p in kept], ["keep me"])

        dry = self.undo()
        self.assertIn("Put back the link ~/.claude/skills/mine → ../../.agents/skills/mine", dry)
        self.assertNotEqual(self.state(), before)
        self.undo("--apply")
        self.assertEqual(self.state(), before)

    def test_undo_keeps_the_rest_of_the_skip_list(self):
        self.link_both("alpha", write_skill(self.repo / "skills/cat/alpha"))
        (self.repo / ".sync-skip").write_text("# why\nother\n")
        self.skills("remove", "alpha", "--apply")
        self.assertEqual((self.repo / ".sync-skip").read_text(), "# why\nother\nalpha\n")
        self.undo("--apply")
        self.assertEqual((self.repo / ".sync-skip").read_text(), "# why\nother\n")

    def test_sync_after_remove_does_not_bring_it_back(self):
        write_skill(self.repo / "skills/cat/alpha")
        write_skill(self.repo / "skills/cat/beta")
        self.sync()
        self.skills("remove", "alpha", "--apply")
        self.sync()
        self.assertEqual([p.name for p in self.claude.iterdir()], ["beta"])
        self.undo("--apply")
        self.sync()
        self.assertEqual({p.name for p in self.claude.iterdir()}, {"alpha", "beta"})

    def test_removed_scratch_work_stays_gone_without_a_skip_entry(self):
        write_skill(self.repo / "skills/cat/alpha")
        self.link_both("probe", write_skill(self.repo / ".consult/scratch/probe"))
        self.skills("remove", "probe", "--apply")
        self.assertFalse((self.repo / ".sync-skip").exists())
        self.sync()
        self.assertEqual([p.name for p in self.claude.iterdir()], ["alpha"])

    def test_dry_run_writes_nothing(self):
        self.link_both("alpha", write_skill(self.repo / "skills/cat/alpha"))
        write_skill(self.agents / "mine")
        before = tree(self.home)
        self.assertIn("Dry run", self.skills("remove", "alpha", "mine"))
        self.assertEqual(tree(self.home), before)

    def test_managed_folders_need_force(self):
        copy = self.paradev()
        write_skill(self.agents / "tool")
        self.lock("tool")
        before = self.state()
        out = self.skills("remove", "paradev-browser", "tool", "--apply", ok=False)
        self.assertRegex(out, "paradev-browser: managed by the paradev app, which may restore it")
        self.assertRegex(out, "tool: managed by the skills CLI, which may restore it")
        self.assertEqual(self.state(), before)
        action = {"kind": "install", "target": "paradev-browser", "action": "remove"}
        self.plan([action], "--apply", ok=False)
        self.plan([{**action, "force": "yes"}], "--apply", ok=False)
        self.assertEqual(self.state(), before)

        self.assertIn("! managed by the skills CLI", self.skills("remove", "tool", "--force", "--apply"))
        self.assertIn("! managed by the paradev app", self.plan([{**action, "force": True}], "--apply"))
        self.assertFalse(copy.exists())
        self.assertFalse((self.agents / "tool").exists())

    def test_what_is_not_an_install_is_rejected_with_the_alternative(self):
        self.paradev()
        write_skill(self.home / "market/acme/skills/fly")
        self.settings({"plugins": {"acme@m": [{"installPath": str(self.home / "market/acme")}]}},
                      self.home / ".claude/plugins/installed_plugins.json")
        self.settings({"enabledPlugins": {"acme@m": True}})
        before = self.state()
        for name, say in {"paradev": "a plugin, not a skill", "paradev:browser": "uninstall it in the app",
                          "acme:fly": "skills.py set --plugin acme off", "anthropic-skills:pdf": "claude.ai",
                          "paradev-brows": "did you mean paradev-browser"}.items():
            self.assertIn(say, self.skills("remove", name, "--apply", ok=False))
        self.assertEqual(self.state(), before)

    def test_undo_refuses_to_overwrite(self):
        self.link_both("alpha", write_skill(self.repo / "skills/cat/alpha"))
        write_skill(self.agents / "mine")
        self.skills("remove", "alpha", "mine", "--apply")
        write_skill(self.agents / "mine", "a newer one")
        before = self.state()
        self.assertIn("~/.agents/skills/mine exists now; not overwritten", self.undo("--apply", ok=False))
        self.assertEqual(self.state(), before)

    @unittest.skipIf(os.geteuid() == 0, "root ignores folder permissions")
    def test_apply_that_stops_midway_can_be_undone(self):
        self.link_both("alpha", write_skill(self.repo / "skills/cat/alpha"))
        before = self.state()
        self.agents.chmod(0o555)
        self.addCleanup(self.agents.chmod, 0o755)
        self.assertIn("Stopped midway", self.skills("remove", "alpha", "--apply", ok=False))
        self.assertFalse((self.claude / "alpha").is_symlink())
        self.assertTrue((self.agents / "alpha").is_symlink())
        self.agents.chmod(0o755)
        self.undo("--apply")
        self.assertEqual(self.state(), before)


class PlainDryRun(Case):
    def say(self, action: dict) -> str:
        return next(ln for ln in self.plan([action]).splitlines() if ln.startswith("• "))

    def skill(self, name: str, action: str, scope: str, **kw) -> str:
        return self.say({"kind": "skill", "target": name, "action": action, "scope": scope, **kw})

    def test_a_pasted_skill_switch(self):
        write_skill(self.claude / "alpha")
        self.assertEqual(self.skill("alpha", "off", "global", est_tokens=381),
                         "• alpha: auto → off, in every project. /name stops working. Saves ~381 tokens per session.")
        self.assertEqual(self.skill("alpha", "user-invocable-only", "project", est_tokens=0),
                         "• alpha: auto → /slash, in this project only. The model does not see it; /name still works.")

    def test_both_entry_points_say_the_same(self):
        write_skill(self.claude / "alpha")
        said = self.skill("alpha", "off", "global")
        self.assertIn(said, self.skills("set", "alpha", "off"))
        self.assertRegex(said, r"Saves ~\d+ tokens per session\.$")

    def test_says_when_and_why_nothing_changes_here(self):
        write_skill(self.claude / "locked", front="disable-model-invocation: true\n")
        self.assertRegex(self.skill("locked", "on", "global"), "stays /slash here, because its SKILL.md")
        write_skill(self.claude / "pinned")
        local = self.project / ".claude/settings.local.json"
        self.settings({"skillOverrides": {"pinned": "on"}}, local)
        said = self.skill("pinned", "off", "global")
        self.assertIn("pinned: stays auto here, because", said)
        self.assertIn("settings.local.json sets it", said)
        self.assertIn("In other projects: off.", said)
        self.assertNotIn("Saves", said)

    def test_plugin_mcp_tool_and_remove(self):
        self.settings({"plugins": {"acme@m": [{"installPath": str(self.home / "market/acme")}]}},
                      self.home / ".claude/plugins/installed_plugins.json")
        self.settings({"enabledPlugins": {"acme@m": True}})
        plugin = {"kind": "plugin", "target": "acme", "plugin_id": "acme@m", "action": "disable", "scope": "global"}
        self.assertTrue(self.say({**plugin, "est_tokens": 90}).startswith("• acme: plugin on → off, in every project."))
        self.settings({"enabledPlugins": {"acme@m": True}}, self.project / ".claude/settings.json")
        self.assertIn("plugin stays on here, because", self.say(plugin))
        mcp = {"kind": "mcp", "target": "db", "source": "user", "action": "disable", "scope": "project"}
        self.assertTrue(self.say(mcp).startswith("• db: MCP server on → off, in this project only."))
        tool = {"kind": "tool", "target": "Artifact", "action": "disable", "scope": "global"}
        self.assertTrue(self.say(tool).startswith("• Artifact: built-in tool on → off, in every project."))
        self.link_both("alpha", write_skill(self.repo / "skills/cat/alpha"))
        said = self.say({"kind": "install", "target": "alpha", "action": "remove", "est_tokens": 0})
        self.assertTrue(said.startswith("• alpha: links removed from ~/.claude/skills and ~/.agents/skills."), said)

    def test_settings_apply_and_undo_with_an_undo_file_from_an_older_version(self):
        write_skill(self.claude / "alpha")
        self.settings({"model": "x", "skillOverrides": {"alpha": "off"}})
        old = self.home / ".claude/manage-context/undo/20260101-000000-plan.json"
        self.settings({"manage_context_undo": 1, "edits": [
            {"file": str(self.home / ".claude/settings.json"), "keys": ["skillOverrides", "alpha"],
             "op": "delete", "value": None, "secret": False}]}, old)
        self.undo("--apply")
        read = lambda: json.loads((self.home / ".claude/settings.json").read_text())  # noqa: E731
        self.assertEqual(read(), {"model": "x"})
        self.skills("set", "alpha", "off", "--apply")
        self.assertEqual(read(), {"model": "x", "skillOverrides": {"alpha": "off"}})
        self.undo("--apply")
        self.assertEqual(read(), {"model": "x"})


if __name__ == "__main__":
    unittest.main()
