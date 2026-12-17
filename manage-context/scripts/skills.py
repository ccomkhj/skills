#!/usr/bin/env python3
"""See the role every skill plays in a project, and switch skills with one command.

    skills.py [list] [--project DIR] [--role auto|name|slash|off] [--all] [--json]
    skills.py set NAME... STATE [--scope global|project] [--project DIR] [--apply]
    skills.py set --plugin NAME... on|off [--scope global|project] [--project DIR] [--apply]
    skills.py installs [--all] [--json]
    skills.py remove NAME... [--force] [--apply]

STATE: auto (on), name (name-only), slash (user-invocable-only), off.
Without --scope, `set` writes where the current value comes from: the project file if a
project setting decides the skill here, else global.
`installs` shows where each skill is installed, redundant ones first (installs.py).
`remove` takes a skill out of every folder that has it; --force also removes one that an
app or the skills CLI manages.
`set` and `remove` print a dry run: one sentence per change, then every edit. --apply
writes it with backups and an undo file (apply_plan.py).
Changes take effect in the next session.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import apply_plan  # noqa: E402
import installs  # noqa: E402
import inventory  # noqa: E402
from explain import hint  # noqa: E402
from inventory import SHORT  # noqa: E402

ALIAS = {
    "auto": "on", "on": "on",
    "name": "name-only", "name-only": "name-only",
    "slash": "user-invocable-only", "user": "user-invocable-only",
    "user-invocable-only": "user-invocable-only", "uio": "user-invocable-only",
    "off": "off",
}
HEAD = {
    "on": "AUTO: model sees name + description and may run it unasked; /name works",
    "name-only": "NAME ONLY: model sees just the name; /name works",
    "user-invocable-only": "/SLASH ONLY: hidden from the model; you type /name",
    "off": "OFF: hidden from both",
}
SET_BY = {
    "default": "default", "global": "global setting", "project": "project setting",
    "project-shared": "project setting (shared)", "frontmatter": "SKILL.md frontmatter (locked)",
    "plugin": "plugin", "policy": "managed policy (locked)",
}
SCOPE = {"global": "global", "project": "this project", "account": "claude.ai",
         "synced": "org", "bundled": "built-in", "plugin": "plugin", "elsewhere": "other project"}


def set_by_text(e: dict) -> str:
    t = SET_BY.get(e["set_by"], e["set_by"] or "")
    g = e["layers"].get("global")
    if e["set_by"] in ("project", "project-shared") and g and g != e["role"]:
        t += f" (global: {SHORT[g]})"
    return t


def elsewhere_text(items: list[dict], limit: int = 3, raw: bool = False) -> str:
    parts = [f"{Path(x['project']).name}: {x['value'] if raw else SHORT[x['value']]}" for x in items[:limit]]
    return ", ".join(parts) + (f" +{len(items) - limit}" if len(items) > limit else "")


def cmd_list(inv: dict, role: str | None, show_all: bool):
    f = inv["files"]
    print(f"{inv['project']} · global {f['global']} · project {f['project']}")
    own = [e for e in inv["skills"] if e["scope"] in inventory.OVERRIDABLE]
    for r in inventory.STATES:
        if role and r != role:
            continue
        rows = [e for e in own if e["role"] == r]
        tok = sum(inventory.tokens(e, r) for e in rows)
        print(f"\n{HEAD[r]} · {len(rows)}" + (f" · ~{tok:,} tokens" if tok else ""))
        w = max([len(e["name"]) for e in rows] + [10])
        for e in rows:
            extra = []
            if e["model_only"]:
                extra.append("no /name (user-invocable: false)")
            if e["elsewhere"]:
                extra.append("elsewhere " + elsewhere_text(e["elsewhere"]))
            t = inventory.tokens(e, r)
            print(f"  {e['name']:<{w}}  {SCOPE[e['scope']]:<12} {set_by_text(e):<34}"
                  f"{('~' + str(t)) if t else '':>6}  {' · '.join(extra)}".rstrip())
    if role:
        return
    print("\nPLUGINS: their skills ignore skillOverrides; switch the whole plugin")
    by = {e["name"]: e for e in inv["skills"]}
    for p in inv["plugins"]:
        roles: dict[str, int] = {}
        for m in p["members"]:
            r = by[m]["role"]
            roles[SHORT[r]] = roles.get(SHORT[r], 0) + 1
        mix = ", ".join(f"{n} {k}" for k, n in roles.items())
        how = {"marketplace": f"({SET_BY.get(p['set_by'], 'not enabled')})" if p["set_by"] else "(not enabled)",
               "skills-dir": "(folder in ~/.claude/skills; no switch)",
               "synced": "(claude.ai org; manage there)"}[p["kind"]]
        el = f" · elsewhere {elsewhere_text(p['elsewhere'], raw=True)}" if p.get("elsewhere") else ""
        ign = sum(1 for m in p["members"] if by[m]["layers"])
        ign = f" · {ign} skillOverrides ignored" if ign else ""
        n = len(p["members"])
        print(f"  {'on ' if p['enabled'] else 'off'}  {p['name']:<24} {n:>3} skill{'s' * (n != 1)}"
              f"{' (' + mix + ')' if mix and p['enabled'] else ''} {how}{el}{ign}")
    only = [e for e in inv["skills"] if e["scope"] == "elsewhere"]
    print(f"\nONLY IN OTHER PROJECTS · {len(only)}" + ("" if show_all else " (--all lists them)"))
    if show_all:
        for e in only:
            print(f"  {e['name']:<32} {', '.join(e['installed_in'])}")
    if inv["stale"]:
        print(f"\nOVERRIDES WITH NO SKILL ON DISK · {len(inv['stale'])} "
              "(built-in command, bundled skill, or removed skill)")
        print("  " + ", ".join(f"{s['name']}={'/'.join(SHORT[v] for v in s['layers'].values())}"
                               for s in inv["stale"]))
    if inv["broken_links"]:
        print(f"\nBROKEN LINKS · {len(inv['broken_links'])} (skills.py remove NAME)")
        for b in inv["broken_links"]:
            print(f"  {b}")


def cmd_set(inv: dict, project: Path, names: list[str], state: str, scope: str | None,
            plugin: bool, do_apply: bool):
    actions, errors = [], []
    if plugin:
        if state not in ("on", "off"):
            sys.exit("a plugin is on or off")
        plugins = {p["name"]: p for p in inv["plugins"]}
        for n in names:
            p = plugins.get(n.split("@")[0])
            if not p:
                errors.append(f"{n}: no such plugin" + hint(n, plugins))
            elif p["kind"] != "marketplace":
                errors.append(f"{n}: {p['kind']} plugin has no setting ({p['where']}); see references/levers.md")
            else:
                sc = scope or "global"
                actions.append({"kind": "plugin", "target": p["name"], "plugin_id": p["id"],
                                "action": "enable" if state == "on" else "disable", "scope": sc})
    else:
        by = {e["name"]: e for e in inv["skills"]}
        for n in names:
            e = by.get(n)
            if not e:
                errors.append(f"{n}: no such skill" + hint(n, by))
            elif e["scope"] == "plugin":
                errors.append(f"{n}: plugin skills ignore skillOverrides; "
                              f"use `set --plugin {e['plugin']} off`, or edit its SKILL.md")
            elif e["scope"] == "elsewhere":
                errors.append(f"{n}: installed only in {', '.join(e['installed_in'])}; run this there")
            else:
                sc = scope or ("project" if e["set_by"] in ("project", "project-shared") else "global")
                actions.append({"kind": "skill", "target": n, "action": state, "scope": sc,
                                "source": e["scope"]})
    changes, rejected = apply_plan.stage(actions, inv, project)
    apply_plan.run(changes, errors + rejected, do_apply, "set")


INSTALL_HEAD = {
    "dead link": "DEAD LINK: the target is gone",
    "scratch": "SCRATCH: the source is in a hidden folder, an agent's scratch work",
    "copy": "COPY: same text as another install",
    "linked": "LINKED", "own folder": "OWN FOLDER",
}


def cmd_installs(groups: list[dict], show_all: bool):
    for status, redundant in installs.STATUS.items():
        rows = [(g, r) for g in groups for r in g["installs"] if r["status"] == status]
        if not rows or not (redundant or show_all):
            continue
        n = len({g["name"] for g, _ in rows})
        print(f"\n{INSTALL_HEAD[status]} · {n} skill{'s' * (n != 1)}, {len(rows)} install{'s' * (len(rows) != 1)}")
        w = max(len(g["name"]) for g, _ in rows)
        for g, r in rows:
            by = f" · managed by {g['managed_by']}" if g["managed_by"] else ""
            what = f"= {r['copy_of']}" if r["copy_of"] else f"→ {r['source']}" if r["kind"] == "link" else ""
            print(f"  {g['name']:<{w}}  {r['root']:<16}  {r['tools']:<17}  {what}{by}".rstrip())
    healthy = sum(1 for g in groups if not g["problem"])
    print(f"\n{len(groups) - healthy} redundant · {healthy} healthy" + ("" if show_all else " (--all lists them)"))
    print("One source linked into both folders is how it reaches both tools, not a duplicate.")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("cmd", nargs="?", default="list", choices=("list", "set", "installs", "remove"))
    ap.add_argument("args", nargs="*", help="set: NAME... STATE; remove: NAME...")
    ap.add_argument("--project", default=os.getcwd())
    ap.add_argument("--role", choices=("auto", "name", "slash", "off"))
    ap.add_argument("--all", action="store_true", help="list: also skills that live only in other projects; installs: also healthy ones")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--scope", choices=("global", "project"))
    ap.add_argument("--plugin", action="store_true", help="set: NAMEs are plugins")
    ap.add_argument("--force", action="store_true", help="remove: also what an app or the skills CLI manages")
    ap.add_argument("--apply", action="store_true")
    a = ap.parse_args()
    project = Path(a.project).resolve()
    inv = inventory.build(project)
    if a.cmd == "list":
        if a.json:
            print(json.dumps(inv, indent=1))
        else:
            cmd_list(inv, ALIAS.get(a.role) if a.role else None, a.all)
        return
    if a.cmd == "installs":
        if a.json:
            print(json.dumps(inv["installs"], indent=1))
        else:
            cmd_installs(inv["installs"], a.all)
        return
    if a.cmd == "remove":
        if not a.args:
            ap.error("remove needs NAME...")
        changes, rejected = apply_plan.stage(
            [{"kind": "install", "target": n, "action": "remove", "force": a.force} for n in a.args], inv, project)
        apply_plan.run(changes, rejected, a.apply, "remove")
        return
    if len(a.args) < 2 or a.args[-1].lower() not in ALIAS:
        ap.error("set needs NAME... STATE (auto | name | slash | off)")
    cmd_set(inv, project, a.args[:-1], ALIAS[a.args[-1].lower()], a.scope, a.plugin, a.apply)


if __name__ == "__main__":
    main()
