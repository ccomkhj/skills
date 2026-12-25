#!/usr/bin/env python3
"""Apply a manage-context plan (exported from the HTML report) to Claude Code config.

    apply_plan.py PLAN.json [--project DIR]            # dry run: print every edit
    apply_plan.py PLAN.json [--project DIR] --apply    # write, with backups + undo file
    apply_plan.py --undo UNDO.json --apply              # revert a previous apply

Each plan action becomes primitive edits: JSON edits (set / delete / list-add /
list-remove) on a known config file, or filesystem steps (STEPS) for removing an
install. Only the combinations in `compile_action` are accepted. The undo file is
written before the first change, so an apply that stops midway can still be undone.
Files are re-read immediately before writing and replaced atomically, so edits made
by a running Claude Code since the dry run are kept. Values from ~/.claude.json are
never printed: an MCP server entry shows as "<server config>".
"""

from __future__ import annotations

import argparse
import copy
import datetime as dt
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path
from typing import NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import installs  # noqa: E402
import inventory  # noqa: E402
from explain import find_install, not_removable, sentence  # noqa: E402
from installs import HOME, tilde  # noqa: E402

CLAUDE_DIR = HOME / ".claude"
CLAUDE_JSON = HOME / ".claude.json"
STATE_DIR = CLAUDE_DIR / "manage-context"
PARKED = STATE_DIR / "parked-mcp-servers.json"
TRASH = STATE_DIR / "trash"


class _Absent:
    def __repr__(self):
        return "(absent)"

    def __bool__(self):
        return False


ABSENT = _Absent()

SKILL_STATES = {"on", "name-only", "user-invocable-only", "off"}
CORE_TOOLS = {"Bash", "Read", "Edit", "Write", "Skill", "ToolSearch"}  # keep in sync with scan.py
NAME_RE = re.compile(r"^[\w.:@ /-]{1,200}$")


def settings_file(scope: str, project: Path) -> Path:
    return {
        "global": CLAUDE_DIR / "settings.json",
        "project": project / ".claude" / "settings.local.json",
    }[scope]


def load(path: Path) -> dict:
    if not path.exists():
        return {}
    return json.loads(path.read_text())


def get(doc: dict, keys: list):
    cur = doc
    for k in keys:
        if not isinstance(cur, dict) or k not in cur:
            return ABSENT
        cur = cur[k]
    return cur


# ---------- plan -> primitive edits ----------


def local_plugins() -> set[str]:
    """Short names of plugins installed on this machine; their skills ignore skillOverrides."""
    inst = load(CLAUDE_DIR / "plugins" / "installed_plugins.json")
    out = {pid.split("@")[0] for pid in (inst.get("plugins") or {})}
    g = CLAUDE_DIR / "skills"
    for d in g.iterdir() if g.is_dir() else []:
        if installs.is_plugin_dir(d):
            out.add(inventory._manifest(d).get("name") or d.name)
    return out


def edit(file: Path, keys: list, op: str, value=None, secret=False) -> dict:
    return {"file": str(file), "keys": keys, "op": op, "value": value, "secret": secret}


class Compiled(NamedTuple):
    edits: list[dict]
    warnings: list[str] = []
    stuck: str = ""  # why the change has no effect in this project


def compile_action(a: dict, inv: dict, project: Path) -> Compiled:
    kind, target = a.get("kind"), a.get("target", "")
    action, scope = a.get("action"), a.get("scope")
    if not isinstance(target, str) or not NAME_RE.match(target):
        raise ValueError(f"invalid target name: {target!r}")

    if kind == "install":
        if action != "remove":
            raise ValueError(f"install {target}: unsupported {action}")
        return compile_remove(a, inv)

    if kind == "skill":
        if action not in SKILL_STATES or scope not in ("global", "project"):
            raise ValueError(f"skill {target}: unsupported {action}/{scope}")
        prefix = target.split(":", 1)[0] if ":" in target else None
        if a.get("source") in ("plugin-skill", "plugin") or (prefix and prefix in local_plugins()):
            raise ValueError(f"skill {target}: plugin skills ignore skillOverrides; switch the {prefix} plugin")
        keys = ["skillOverrides", target]
        if scope == "global":
            f = settings_file("global", project)
            return Compiled([edit(f, keys, "delete") if action == "on" else edit(f, keys, "set", action)])
        # project scope = settings.local.json, the top layer: "on" must be explicit
        # when a lower layer would otherwise hide the skill.
        shared, local = project / ".claude" / "settings.json", settings_file("project", project)
        lower = get(load(shared), keys)
        if lower is ABSENT:
            lower = get(load(settings_file("global", project)), keys)
        if action == "on" and lower in (ABSENT, "on"):
            return Compiled([edit(local, keys, "delete")])
        return Compiled([edit(local, keys, "set", action)])

    if kind == "plugin":
        pid = a.get("plugin_id")
        if action not in ("disable", "enable") or scope not in ("global", "project"):
            raise ValueError(f"plugin {target}: unsupported {action}/{scope}")
        installed = load(CLAUDE_DIR / "plugins" / "installed_plugins.json")
        known = set((installed.get("plugins") or installed).keys())
        if pid not in known:
            raise ValueError(f"plugin {target}: {pid!r} is not an installed marketplace plugin")
        stuck = ""
        if scope == "global":
            for layer in (project / ".claude" / "settings.json", settings_file("project", project)):
                v = get(load(layer), ["enabledPlugins", pid])
                if v is not ABSENT:  # the later layer wins
                    stuck = f"{tilde(layer)} sets it, which wins over the global value"
        return Compiled([edit(settings_file(scope, project), ["enabledPlugins", pid], "set", action == "enable")],
                        stuck=stuck)

    if kind == "mcp":
        if action not in ("disable", "enable"):
            raise ValueError(f"mcp {target}: unsupported action {action}")
        add = "list_add" if action == "disable" else "list_remove"
        off_here = ["projects", str(project), "disabledMcpServers"]
        if scope == "project":
            if a.get("source") == "mcpjson":
                f = settings_file("project", project)
                return Compiled([edit(f, ["disabledMcpjsonServers"], add, target)])
            return Compiled([edit(CLAUDE_JSON, off_here, add, target)])
        if scope == "global" and a.get("source") == "user":
            cfg = get(load(CLAUDE_JSON), ["mcpServers", target])
            listed_off = get(load(CLAUDE_JSON), off_here)
            stuck = ("" if listed_off is ABSENT or target not in listed_off
                     else "its disabledMcpServers in ~/.claude.json turns it off")
            if action == "disable":
                if cfg is ABSENT:
                    raise ValueError(f"mcp {target}: not in ~/.claude.json mcpServers")
                return Compiled([
                    edit(PARKED, [target], "set", cfg, secret=True),
                    edit(CLAUDE_JSON, ["mcpServers", target], "delete", secret=True),
                ], stuck=stuck)
            parked = get(load(PARKED), [target])
            if parked is ABSENT:
                raise ValueError(f"mcp {target}: nothing parked under that name")
            return Compiled([
                edit(CLAUDE_JSON, ["mcpServers", target], "set", parked, secret=True),
                edit(PARKED, [target], "delete", secret=True),
            ], stuck=stuck)
        raise ValueError(
            f"mcp {target}: no {scope} switch for a {a.get('source')} server "
            "(claude.ai: disconnect on claude.ai; plugin: disable the plugin)"
        )

    if kind == "tool":
        # A bare tool name in permissions.deny drops the tool from the model's list.
        if action not in ("disable", "enable") or scope not in ("global", "project"):
            raise ValueError(f"tool {target}: unsupported {action}/{scope}")
        if target in CORE_TOOLS or target.startswith("mcp__") or "(" in target:
            raise ValueError(f"tool {target}: not deniable here")
        f = settings_file(scope, project)
        deniers = [tilde(layer) for layer in inventory.layer_files(project).values()
                   if layer != f and target in (get(load(layer), ["permissions", "deny"]) or [])]
        return Compiled([edit(f, ["permissions", "deny"], "list_add" if action == "disable" else "list_remove", target)],
                        stuck=f"{' and '.join(deniers)} also den{'y' if len(deniers) > 1 else 'ies'} it, "
                              "and a deny in any settings file applies" if deniers else "")

    raise ValueError(f"unsupported kind: {kind!r}")


def compile_remove(a: dict, inv: dict) -> Compiled:
    """Take a skill out of every root that has it. The source behind a link is never touched."""
    name, force = a["target"], a.get("force", False)
    if not isinstance(force, bool):
        raise ValueError(f"install {name}: force must be true or false, not {force!r}")
    group = find_install(name, inv)
    if not group:
        raise ValueError(not_removable(name, inv))
    recs = group["installs"]
    edits, warnings = [], []

    if owner := group["managed_by"]:
        if not force:
            raise ValueError(f"{name}: managed by {owner}, which may restore it. Remove it there, "
                             'or force it with --force (in a plan: "force": true)')
        warnings.append(f"managed by {owner}, which may restore it")

    for r in recs:
        path = Path(r["path"]).expanduser()
        edits.append({"op": "unlink", "path": str(path), "link": os.readlink(path)} if r["kind"] == "link"
                     else {"op": "trash", "path": str(path)})
    folders = {r["source"] for r in recs if r["kind"] == "folder"}
    for g in inv["installs"]:
        if g["name"] != name and any(r["source"] in folders for r in g["installs"]):
            warnings.append(f"{g['name']} links to this folder and will stop working")

    # sync.sh links by folder name and skips hidden folders, so a link under another
    # name, or to scratch work, never comes back.
    repos = {r["manager"]["name"] for r in recs if r["manager"] and r["manager"]["kind"] == "repo"
             and r["status"] not in ("dead link", "scratch") and Path(r["source"]).name == name}
    for repo in sorted(repos):
        root = Path(repo).expanduser()
        edits.append({"op": "line_add", "path": str(root / ".sync-skip"), "value": name})
        if ".sync-skip" not in (root / "sync.sh").read_text(errors="replace"):
            warnings.append(f"{repo}/sync.sh does not read .sync-skip, so its next run links {name} again")
    return Compiled(edits, warnings)


# ---------- primitive edits ----------


def apply_edit(doc: dict, e: dict):
    """Apply one edit in place; return its inverse (or None if it was a no-op)."""
    *parents, leaf = e["keys"]
    cur = doc
    for k in parents:
        cur = cur.setdefault(k, {})
    before = copy.deepcopy(cur[leaf]) if leaf in cur else ABSENT
    op = e["op"]
    if op in ("delete", "list_remove") and before is ABSENT:
        prune(doc, parents)
        return None
    if op == "set":
        if before == e["value"]:
            return None
        cur[leaf] = e["value"]
        inv = ("delete", None) if before is ABSENT else ("set", before)
    elif op == "delete":
        if before is ABSENT:
            return None
        del cur[leaf]
        inv = ("set", before)
    elif op in ("list_add", "list_remove"):
        lst = cur.get(leaf)
        lst = list(lst) if isinstance(lst, list) else []
        present = e["value"] in lst
        if (op == "list_add") == present:
            return None
        lst = lst + [e["value"]] if op == "list_add" else [x for x in lst if x != e["value"]]
        cur[leaf] = lst
        inv = ("list_remove" if op == "list_add" else "list_add", e["value"])
    else:
        raise ValueError(f"bad op {op}")
    prune(doc, parents)
    return {**e, "op": inv[0], "value": inv[1] if inv[0] != "delete" else None, "before": before}


def prune(doc: dict, parents: list):
    """Drop containers left empty along the path, deepest first."""
    for depth in range(len(parents), 0, -1):
        holder = doc
        for k in parents[: depth - 1]:
            holder = holder[k]
        if holder.get(parents[depth - 1]) == {}:
            del holder[parents[depth - 1]]


def describe(e: dict, before) -> str:
    path = "".join(f"[{json.dumps(k)}]" for k in e["keys"])
    if e.get("secret"):
        show = lambda v: "(absent)" if v is ABSENT else "<server config>"  # noqa: E731
    else:
        show = lambda v: "(absent)" if v is ABSENT else json.dumps(v)  # noqa: E731
    op = e["op"]
    if op == "set":
        return f"{path}: {show(before)} → {show(e['value'])}"
    if op == "delete":
        return f"{path}: {show(before)} → (removed)"
    verb = "add" if op == "list_add" else "remove"
    return f"{path}: {verb} {json.dumps(e['value'])}"


def write_atomic(path: Path, doc: dict, private: bool):
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(doc, indent=2, ensure_ascii=False) + "\n"
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    with os.fdopen(fd, "w") as fh:
        fh.write(text)
    mode = 0o600 if private or not path.exists() else path.stat().st_mode & 0o777
    os.chmod(tmp, mode)
    os.replace(tmp, path)


# ---------- filesystem steps ----------
# Each step is checked against what is on disk: "do", "done" (already so, e.g. the
# apply stopped before it), or ValueError when something else is there now.

STEPS = {
    "unlink": "Remove the link {path} → {link}",
    "symlink": "Put back the link {path} → {link}",
    "move": "Move the folder {path} to {to}",
    "line_add": "Add {value} to {path}, so a sync leaves it out",
    "line_remove": "Take {value} out of {path}, so a sync links it again",
}


def skip_lines(path: Path) -> list[str]:
    return path.read_text().splitlines() if path.exists() else []


def skip_name(line: str) -> str:
    """The skill a .sync-skip line names; sync.sh reads it the same way."""
    return line.split("#", 1)[0].strip()


def check_step(e: dict) -> str:
    op, path = e["op"], Path(e["path"])
    here = os.path.lexists(path)
    if op in ("unlink", "symlink"):
        same = path.is_symlink() and os.readlink(path) == e["link"]
        if here and not same:
            raise ValueError(f"{tilde(path)} is something else now; not touched")
        return "do" if here == (op == "unlink") else "done"
    if op == "move":
        there = os.path.lexists(e["to"])
        if here == there:
            raise ValueError(f"{tilde(e['to'])} exists now; not overwritten" if here
                             else f"{tilde(path)} is gone, so it can't be moved to {tilde(e['to'])}")
        return "do" if here else "done"
    if op in ("line_add", "line_remove"):
        listed = e["value"] in map(skip_name, skip_lines(path))
        return "done" if listed == (op == "line_add") else "do"
    raise ValueError(f"bad op {op}")


def invert_step(e: dict) -> dict:
    if e["op"] == "move":
        return {"op": "move", "path": e["to"], "to": e["path"]}
    other = {"unlink": "symlink", "symlink": "unlink", "line_add": "line_remove", "line_remove": "line_add"}
    return {**e, "op": other[e["op"]]}


def do_step(e: dict):
    if check_step(e) == "done":
        return
    op, path = e["op"], Path(e["path"])
    if op == "unlink":
        path.unlink()
    elif op == "symlink":
        path.parent.mkdir(parents=True, exist_ok=True)
        path.symlink_to(e["link"])
    elif op == "move":
        Path(e["to"]).parent.mkdir(parents=True, exist_ok=True)
        os.rename(path, e["to"])
    else:
        lines = skip_lines(path)
        if op == "line_add":
            lines.append(e["value"])
        else:
            lines = [ln for ln in lines if skip_name(ln) != e["value"]]
        if lines:
            path.write_text("\n".join(lines) + "\n")
        else:  # only this script's line was in it
            path.unlink()


def describe_step(e: dict) -> str:
    return STEPS[e["op"]].format(**{k: tilde(v) for k, v in e.items()})


# ---------- dry run and apply ----------


class Change(NamedTuple):
    sentence: str  # empty for an undo, whose steps speak for themselves
    warnings: list[str]
    edits: list[dict]


def stage(actions: list[dict], inv: dict, project: Path) -> tuple[list[Change], list[str]]:
    """Compile plan actions; the second list holds the rejections."""
    changes, rejected = [], []
    for a in actions:
        try:
            c = compile_action(a, inv, project)
        except ValueError as exc:
            rejected.append(str(exc))
            continue
        noop = all("keys" in e and apply_edit(load(Path(e["file"])), e) is None for e in c.edits)
        changes.append(Change(sentence(a, inv, c.stuck, noop), c.warnings, c.edits))
    return changes, rejected


def run(changes: list[Change], rejected: list[str], do_apply: bool, label: str) -> Path | None:
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    docs: dict[str, dict] = {}  # config file -> its content with the edits so far
    json_edits: dict[str, list[dict]] = {}
    steps: list[dict] = []
    inverses: list[dict] = []
    refused: list[str] = []
    for c in changes:
        print()
        if c.sentence:
            print(f"• {c.sentence}")
        for w in c.warnings:
            print(f"  ! {w}")
        for e in c.edits:
            if "keys" in e:
                doc = docs.setdefault(e["file"], load(Path(e["file"])))
                text = f"{tilde(e['file'])} {describe(e, get(doc, e['keys']))}"
                inv = apply_edit(doc, e)
                todo = inv is not None
                if todo:
                    inverses.append({k: v for k, v in inv.items() if k != "before"})
                    json_edits.setdefault(e["file"], []).append(e)
            else:
                if e["op"] == "trash":
                    path = Path(e["path"])
                    root = path.parent.parent.name.lstrip(".")  # both roots may hold this name
                    e = {"op": "move", "path": e["path"], "to": str(TRASH / stamp / root / path.name)}
                text = describe_step(e)
                try:
                    todo = check_step(e) == "do"
                except ValueError as exc:
                    refused.append(str(exc))
                    continue
                if todo:
                    inverses.append(invert_step(e))
                    steps.append(e)
            print(f"  ~ {text}" if todo else f"  = {text} (already so, skipped)")

    if rejected:
        print("\nRejected:")
        for msg in rejected:
            print(f"  ✗ {msg}")
    if refused:
        print("\nRefused, nothing was changed:")
        for msg in refused:
            print(f"  ✗ {msg}")
        sys.exit(1)
    if not changes:
        sys.exit("\nNo applicable edits.")
    if not do_apply:
        print(f"\nDry run: {len(inverses)} edit(s). Re-run with --apply to write.")
        return None
    if not inverses:
        print("\nNothing to change.")
        return None

    backup_dir = STATE_DIR / "backups" / stamp
    for file in json_edits:
        path = Path(file)
        if path.exists():
            backup_dir.mkdir(parents=True, exist_ok=True)
            dest = backup_dir / (path.name if path != CLAUDE_JSON else "claude.json")
            if dest.exists():
                dest = backup_dir / f"{abs(hash(file))}-{path.name}"
            shutil.copy2(path, dest)
            os.chmod(dest, 0o600)
    undo = STATE_DIR / "undo" / f"{stamp}-{label}.json"
    write_atomic(undo, {"manage_context_undo": 1, "edits": list(reversed(inverses))}, private=True)
    undo_cmd = f"apply_plan.py --undo {tilde(undo)} --apply"
    try:
        for file, es in json_edits.items():
            path = Path(file)
            doc = load(path)  # fresh read, right before writing
            for e in es:
                apply_edit(doc, e)
            write_atomic(path, doc, private=path in (CLAUDE_JSON, PARKED))
        for e in steps:
            do_step(e)
    except (OSError, ValueError) as exc:
        sys.exit(f"\nStopped midway: {exc}\nPut everything back with: {undo_cmd}")
    print(f"\nApplied {len(inverses)} edit(s)." + (f" Backups: {tilde(backup_dir)}" if json_edits else ""))
    print(f"Undo: {undo_cmd}")
    print("Changes take effect in the next Claude Code session.")
    return undo


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("plan", nargs="?")
    ap.add_argument("--project", default=None)
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--undo", help="undo file written by a previous --apply")
    args = ap.parse_args()

    if args.undo:
        doc = load(Path(os.path.expanduser(args.undo)))
        if doc.get("manage_context_undo") != 1:
            sys.exit("not a manage-context undo file")
        run([Change("", [], doc["edits"])], [], args.apply, "undo")
        return
    if not args.plan:
        ap.error("PLAN.json is required (or --undo)")

    plan = load(Path(args.plan))
    if plan.get("manage_context_plan") != 1:
        sys.exit("not a manage-context plan (missing manage_context_plan: 1)")
    project = Path(args.project or plan.get("project") or os.getcwd()).resolve()
    if plan.get("project") and Path(plan["project"]).resolve() != project:
        sys.exit(f"plan is for {plan['project']}, not {project}; pass --project to confirm")

    changes, rejected = stage(plan.get("actions") or [], inventory.build(project), project)
    run(changes, rejected, args.apply, "plan")


if __name__ == "__main__":
    main()
