#!/usr/bin/env python3
"""Cut a Claude Code transcript down to a case file: messages, tool calls, shortened results.

  trim_session.py <session.jsonl> <out.jsonl> [--from 2026-12-24T18:25] [--to ...] [--redact WORD ...]

Emails and tokens are always removed. Names can't be recognized, so they come from a private list, one per
line: every client, company and person that must not reach the judge's vendor. The list is .inspect/redact.txt
in the folder of <out.jsonl> or the nearest one above it. Without a list or --redact it stops.
End the slice (--to, UTC) before the session starts to discuss the lesson, or the case gives its answer away.
"""
import argparse, json, re, sys
from pathlib import Path

TEXT, CALL, RESULT = 8000, 9000, 5000
SECRET = re.compile(r"(gh[pousr]_|github_pat_|sk-|xox[a-z]-|AKIA|eyJ)[\w.-]{8,}")
NAMES = Path(".inspect/redact.txt")
EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.]+")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("session")
    ap.add_argument("out")
    ap.add_argument("--from", dest="start", default="")
    ap.add_argument("--to", dest="end", default="9999")
    ap.add_argument("--redact", nargs="*", default=[], help="names on top of the list")
    opts = ap.parse_args()
    lists = [d / NAMES for d in Path(opts.out).resolve().parents if (d / NAMES).is_file()]
    names = opts.redact + (lists[0].read_text().split("\n") if lists else [])
    names = sorted({n.strip() for n in names if n.strip()}, key=len, reverse=True)
    if not names:
        ap.error(f"no names to redact: write them to {NAMES} in the skills repo, one per line, and save the case below that repo")
    if not lists:
        print(f"warning: no {NAMES} above {opts.out}, so only the --redact names are removed", file=sys.stderr)
    words = re.compile("|".join(map(re.escape, names)), re.I)

    def clean(text, limit):
        text = re.sub(r"<system-reminder>.*?</system-reminder>", "", text, flags=re.S)
        text = words.sub("[name]", SECRET.sub("[secret]", EMAIL.sub("[email]", text)))
        if len(text) <= limit:
            return text
        return f"{text[:limit * 2 // 3]}\n…[{len(text) - limit} chars cut]…\n{text[-limit // 3:]}"

    seen, rows = set(), []
    for line in open(opts.session, errors="replace"):
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue  # a session that is still running can end in half a line
        at, uid = event.get("timestamp") or "", event.get("uuid")
        if event.get("type") not in ("user", "assistant") or not opts.start <= at < opts.end or uid in seen:
            continue
        seen.add(uid)
        content, blocks = event["message"].get("content"), []
        for b in [{"type": "text", "text": content}] if isinstance(content, str) else content or []:
            if b["type"] == "text" and clean(b["text"], TEXT).strip():
                blocks.append({"type": "text", "text": clean(b["text"], TEXT)})
            elif b["type"] == "tool_use":
                blocks.append({"type": "tool_use", "id": b["id"], "name": b["name"],
                               "input": clean(json.dumps(b["input"], ensure_ascii=False), CALL)})
            elif b["type"] == "tool_result":
                r = b.get("content") or ""
                r = r if isinstance(r, str) else "\n".join(x.get("text", "[image]") for x in r)
                blocks.append({"type": "tool_result", "tool_use_id": b["tool_use_id"],
                               "is_error": bool(b.get("is_error")), "content": clean(r, RESULT)})
        if blocks:
            rows.append(json.dumps({"at": at, "role": event["message"]["role"], "content": blocks},
                                   ensure_ascii=False))
    if not rows:
        ap.error("no messages in that window")
    text = "\n".join(rows) + "\n"
    open(opts.out, "w").write(text)
    print(f"{len(rows)} messages, {len(text) // 1024} KB, {text.count('[name]')} names redacted: {opts.out}")


if __name__ == "__main__":
    main()
