"""One plain sentence per planned change, so a dry run can be read without the JSON.

Both entry points (skills.py and apply_plan.py) print `sentence` first and the edits
below it. It says what changes, where, what the user will notice, and, when nothing
changes in this project, why.
"""

from __future__ import annotations

import difflib

import installs
import inventory
from inventory import SHORT

WHERE = {"global": "in every project", "project": "in this project only"}
MODEL = {
    "on": "The model sees its description and may run it unasked",
    "name-only": "The model sees only its name",
    "user-invocable-only": "The model does not see it",
}


def hint(name: str, known) -> str:
    m = difflib.get_close_matches(name, list(known), n=3)
    return f" (did you mean {', '.join(m)}?)" if m else ""


def _and(xs: list[str]) -> str:
    return " and ".join(xs) if len(xs) < 3 else ", ".join(xs[:-1]) + " and " + xs[-1]


def _tokens(saved: float | None) -> str:
    if not saved:
        return ""
    return f" {'Saves' if saved > 0 else 'Adds'} ~{abs(round(saved)):,} tokens per session."


def _switch(name: str, what: str, before: str, after: str, scope: str, effect: str,
            stuck: str, saved: float | None, elsewhere: str) -> str:
    """The shared shape of every on/off change. `stuck` says why nothing changes here."""
    if stuck:
        others = f" In other projects: {elsewhere}." if scope == "global" and elsewhere else ""
        return f"{name}: {what}stays {before} here, because {stuck}.{others}"
    if before == after:
        return f"{name}: {what}already {before}, so nothing changes."
    return f"{name}: {what}{before} → {after}, {WHERE[scope]}. {effect}.{_tokens(saved)}"


def _skill(a: dict, inv: dict) -> str:
    name, target, scope = a["target"], a["action"], a["scope"]
    e = next((x for x in inv["skills"] if x["name"] == name and x["scope"] != "elsewhere"), None)
    if not e:  # bundled with Claude Code: only its settings are on disk
        e = inventory.settings_only(name, inv)
    before, after = e["role"], inventory.predict(e, target, scope)
    stuck = ""
    if before == after != target or (before == after and scope == "global" and "project" in e["set_by"]):
        stuck = (f"{inv['files'][e['set_by']]} sets it, which wins over the global value" if "project" in e["set_by"]
                 else "managed policy locks it" if e["locked"] == "policy"
                 else "its SKILL.md sets disable-model-invocation: true; only off changes that")
    if after == "off":
        effect = "The model no longer sees it" if e["model_only"] else "/name stops working"
    else:
        effect = MODEL[after] + ("" if e["model_only"] else
                                 "; /name works again" if before == "off" else "; /name still works")
    saved = a.get("est_tokens")
    if saved is None and e["path"]:
        saved = inventory.tokens(e, before) - inventory.tokens(e, after)
    elsewhere = SHORT[target] if "project" in e["set_by"] else ""
    return _switch(name, "", SHORT[before], SHORT[after], scope, effect, stuck, saved, elsewhere)


# kind -> (what it is, effect of off, effect of on)
ON_OFF = {
    "plugin": ("plugin ", "Its {n}agents, MCP servers and hooks stop loading", "Its {n}agents, MCP servers and hooks load"),
    "mcp": ("MCP server ", "Its tools and instructions leave the prompt", "Its tools and instructions load"),
    "tool": ("built-in tool ", "The model can no longer use it, and skills that rely on it stop working",
             "The model can use it"),
}


def _on_off(a: dict, inv: dict, stuck: str, noop: bool) -> str:
    what, off, on = ON_OFF[a["kind"]]
    after = "on" if a["action"] == "enable" else "off"
    # A stuck tool or MCP server is one another setting keeps off.
    before = "off" if stuck else after if noop else {"on": "off", "off": "on"}[after]
    effect = on if after == "on" else off
    if a["kind"] == "plugin":
        p = next((p for p in inv["plugins"] if p["id"] == a["plugin_id"]), None)
        before = "on" if p and p["enabled"] else "off"
        n = len(p["members"]) if p else 0
        effect = effect.format(n=f"{n} skill{'s' * (n != 1)}, " if n else "")
    return _switch(a["target"], what, before, after, a["scope"], effect, stuck, a.get("est_tokens"), after)


def _remove(a: dict, inv: dict) -> str:
    name = a["target"]
    recs = find_install(name, inv)["installs"]
    live = [r for r in recs if r["status"] != "dead link"]
    links = [r["root"] for r in recs if r["kind"] == "link"]
    folders = [r["root"] for r in recs if r["kind"] == "folder"]
    what = []
    if links:
        what.append(f"link{'s' * (len(links) > 1)} removed from {_and(links)}")
    if folders:
        what.append(f"folder{'s' * (len(folders) > 1)} moved from {_and(folders)} to the trash")
    out = f"{name}: {_and(what)}."
    if not live:
        return out + " The target is already gone, so nothing stops working."
    out += f" {_and([t for r in live for t in r['tools'].split(', ')])} can no longer use it."
    gone = {r["path"] for r in recs}
    if twin := next((r["copy_of"] for r in live if r["copy_of"] and r["copy_of"] not in gone), None):
        out += f" The same text stays installed as {twin}."
    for source in sorted({r["source"] for r in live if r["kind"] == "link"} - gone):
        out += f" Its source {source} is not touched."
    saved = a.get("est_tokens")
    return out + _tokens(listed_tokens(name, inv) if saved is None else saved)


def listed_tokens(name: str, inv: dict) -> int:
    """What removing an install saves: its listing, if this project lists that install."""
    e = next((x for x in inv["skills"] if x["name"] == name and x["scope"] == "global"), None)
    return inventory.tokens(e, e["role"]) if e else 0


def sentence(a: dict, inv: dict, stuck: str, noop: bool) -> str:
    if a["kind"] == "install":
        return _remove(a, inv)
    if a["kind"] == "skill":
        return _skill(a, inv)
    return _on_off(a, inv, stuck, noop)


def find_install(name: str, inv: dict) -> dict | None:
    return next((g for g in inv["installs"] if g["name"] == name), None)


def not_removable(name: str, inv: dict) -> str:
    """Why `name` is not an installed skill that can be removed, and what to do instead."""
    plugins = {p["name"]: p for p in inv["plugins"]}
    e = next((x for x in inv["skills"] if x["name"] == name), None)
    prefix = name.split(":", 1)[0]
    folder = next((r / name for r in installs.ROOTS if installs.is_plugin_dir(r / name)), None)
    if prefix == inventory.ACCOUNT_PREFIX:
        return f"{name}: synced from your claude.ai account; use `skills.py set {name} off`, or remove it on claude.ai"
    if folder or prefix in plugins:
        p = plugins.get(prefix) or {}
        what = f"a skill of the {prefix} plugin" if ":" in name else "a plugin, not a skill"
        if p.get("kind") == "marketplace" and not folder:
            return f"{name}: {what}; switch the plugin off with `skills.py set --plugin {prefix} off`"
        if p.get("kind") == "synced":
            return f"{name}: {what}; manage it on claude.ai"
        return f"{name}: {what}, installed as {installs.tilde(folder) if folder else p['where']}; uninstall it in the app that put it there"
    if e and e["scope"] == "project":
        return f"{name}: lives in this project ({e['where']}); use `skills.py set {name} off`, or delete it in the repo"
    if e and e["scope"] == "elsewhere":
        return f"{name}: installed only in {', '.join(e['installed_in'])}; delete it in that repo"
    if e:
        return f"{name}: a command file ({e['path']}), not an installed skill; use `skills.py set {name} off`"
    return f"{name}: not installed" + hint(name, [g["name"] for g in inv["installs"]])
