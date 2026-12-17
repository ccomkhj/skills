#!/usr/bin/env python3
"""Every place a skill is installed on this machine, and which installs are redundant.

Claude Code and Codex-style tools each read their own folder (ROOTS), so one skill
linked into both is how it reaches both: never a problem by itself. What is redundant:

    dead link   the link's target is gone
    scratch     the source sits under a hidden folder (an agent's scratch work)
    copy        its SKILL.md says the same as another install or an enabled plugin's skill

`collect` returns one group per skill name, with one record per root. A record names
its manager when something would put it back after a removal: a repo whose sync.sh
links it, the skills CLI, or the app behind a plugin. The last two own the files, so
the group carries them as `managed_by`.
"""

from __future__ import annotations

import difflib
import json
import os
import re
from pathlib import Path

HOME = Path.home()
CLAUDE_SKILLS = HOME / ".claude" / "skills"
AGENTS_SKILLS = HOME / ".agents" / "skills"
ROOTS = {CLAUDE_SKILLS: "Claude Code", AGENTS_SKILLS: "Codex, Gemini CLI"}
SKILL_LOCK = HOME / ".agents" / ".skill-lock.json"  # written by `npx skills`

# status -> is it redundant?
STATUS = {"dead link": True, "scratch": True, "copy": True, "linked": False, "own folder": False}
COPY_RATIO = 0.9  # share of words two SKILL.md bodies have in common
COMMENT = re.compile(r"<!--.*?-->", re.S)
APP_MARK = re.compile(r"<!--\s*([\w-]+)-managed-skill\b")  # left by apps that sync their skills


def load_json(path: Path, default=None):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return default


def tilde(p) -> str:
    s, h = str(p), str(HOME)
    return "~" + s[len(h):] if s == h or s.startswith(h + "/") else s


def is_plugin_dir(d: Path) -> bool:
    return (d / "plugin.json").exists() or (d / ".claude-plugin" / "plugin.json").exists()


def sync_repo(source: Path) -> Path | None:
    """The repo whose sync.sh links this source."""
    return next((d for d in source.parents if (d / "sync.sh").is_file()), None)


def _body(md: Path) -> str:
    text = md.read_text(errors="replace")
    end = text.find("\n---", 3) if text.startswith("---") else -1
    return text[end + 4:] if end > 0 else text


def _same_text(a: str, b: str) -> bool:
    wa, wb = COMMENT.sub("", a).split(), COMMENT.sub("", b).split()
    if wa == wb:
        return bool(wa)
    m = difflib.SequenceMatcher(None, wa, wb, autojunk=False)
    return m.real_quick_ratio() >= COPY_RATIO and m.quick_ratio() >= COPY_RATIO and m.ratio() >= COPY_RATIO


def _in_hidden_folder(source: Path) -> bool:
    for base in [*(r.resolve() for r in ROOTS), HOME.resolve()]:
        if source.is_relative_to(base):
            source = source.relative_to(base)
            break
    return any(part.startswith(".") for part in source.parts)


def _roots() -> list[tuple[Path, str]]:
    """ROOTS, with a root that is only a link to another one merged into it."""
    out: dict[Path, tuple[Path, str]] = {}
    for root, tools in ROOTS.items():
        if root.is_dir():
            first, seen = out.get(root.resolve(), (root, ""))
            out[root.resolve()] = (first, f"{seen}, {tools}" if seen else tools)
    return list(out.values())


def _record(d: Path, root: Path, tools: str) -> dict | None:
    """One install, before copies and managers are known. None when it is not a skill."""
    link = d.is_symlink()
    dead = link and not d.exists()
    if not dead and (is_plugin_dir(d) or not (d / "SKILL.md").is_file()):
        return None
    source = Path(os.path.normpath(d.parent / os.readlink(d))) if dead else d.resolve()
    status = ("dead link" if dead else "scratch" if _in_hidden_folder(source)
              else "linked" if link else "own folder")
    return {"root": tilde(root), "tools": tools, "path": tilde(d), "kind": "link" if link else "folder",
            "source": tilde(source), "status": status, "copy_of": None, "manager": None}


def _manager(name: str, rec: dict, body: str, locked: set[str]) -> dict | None:
    source = Path(rec["source"]).expanduser()
    if repo := sync_repo(source):
        return {"kind": "repo", "name": tilde(repo)}
    if rec["status"] == "dead link":
        return None
    if name in locked and any(source.is_relative_to(r.resolve()) for r in ROOTS if r.is_dir()):
        return {"kind": "cli", "name": "the skills CLI"}
    if mark := APP_MARK.search(body):
        return {"kind": "app", "name": f"the {mark[1]} app"}
    plugin = (rec["copy_of"] or "").split(":")
    if len(plugin) == 2 and name == "-".join(plugin):
        return {"kind": "app", "name": f"the {plugin[0]} app"}
    return None


def collect(plugin_skills: dict[str, Path]) -> list[dict]:
    """Groups `{name, problem, managed_by, installs: [record]}`, sorted by name.

    `plugin_skills` maps the full name (plugin:skill) of every skill an enabled plugin
    loads to its SKILL.md.
    """
    groups: dict[str, list[dict]] = {}
    for root, tools in _roots():
        for d in sorted(root.iterdir()):
            if d.name.startswith(".") or d.name == "synced":
                continue
            if rec := _record(d, root, tools):
                groups.setdefault(d.name, []).append(rec)

    by_short: dict[str, list[str]] = {}
    for full in plugin_skills:
        plugin, short = full.split(":", 1)
        for alias in (short, f"{plugin}-{short}"):
            by_short.setdefault(alias, []).append(full)
    locked = set((load_json(SKILL_LOCK, {}) or {}).get("skills") or {})

    out = []
    for name, recs in sorted(groups.items()):
        originals = {full: _body(plugin_skills[full]) for full in by_short.get(name, [])}
        sources = set()  # already standing as an original
        # Links first: a folder next to a link with the same text is the copy.
        for rec in sorted(recs, key=lambda r: r["kind"] == "folder"):
            body = "" if rec["status"] == "dead link" else _body(Path(rec["path"]).expanduser() / "SKILL.md")
            if rec["status"] in ("linked", "own folder") and rec["source"] not in sources:
                rec["copy_of"] = next((o for o, text in originals.items() if _same_text(body, text)), None)
                if rec["copy_of"]:
                    rec["status"] = "copy"
                else:
                    sources.add(rec["source"])
                    originals[rec["path"]] = body
            rec["manager"] = _manager(name, rec, body, locked)
        owners = [r["manager"]["name"] for r in recs if r["manager"] and r["manager"]["kind"] != "repo"]
        out.append({"name": name, "problem": any(STATUS[r["status"]] for r in recs),
                    "managed_by": owners[0] if owners else None, "installs": recs})
    return out
