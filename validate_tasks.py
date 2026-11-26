import pathlib
import re
import sys

REQ = ["tier", "depends_on", "read", "write", "signature", "steps", "acceptance", "out_of_scope"]
blocks = re.split(r"(?m)^## (?=T-\d+)", pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))[1:]
errors, ids = [], []
if not blocks:
    errors.append("no tasks found (want '## T-001: title')")
for b in blocks:
    head, _, body = b.partition("\n")
    m = re.match(r"(T-\d+): (\S.*)", head)
    if not m:
        errors.append(f"bad heading: {head!r} (want '## T-001: title')")
        continue
    tid = m.group(1)
    ids.append(tid)
    keys = dict(re.findall(r"(?m)^- (\w+):[ \t]*(.*)$", body))
    for k in REQ:
        if k not in keys:
            errors.append(f"{tid}: missing '- {k}:'")
    if keys.get("tier") not in ("local", "mid", "strong"):
        errors.append(f"{tid}: tier must be local, mid or strong")
    if len([x for x in keys.get("read", "").split(",") if x.strip()]) > 5:
        errors.append(f"{tid}: read lists more than 5 files")
    w = [x for x in keys.get("write", "").split(",") if x.strip()]
    if not w or len(w) > 3:
        errors.append(f"{tid}: write must list 1-3 files")
    if "`" not in keys.get("acceptance", ""):
        errors.append(f"{tid}: acceptance needs a command in backticks")
    if not 1 <= len(re.findall(r"(?m)^\s+\d+\. \S", body)) <= 8:
        errors.append(f"{tid}: steps must have 1-8 numbered items")
for b in blocks:
    dep = re.search(r"(?m)^- depends_on:[ \t]*(.*)$", b)
    for d in re.findall(r"T-\d+", dep.group(1) if dep else ""):
        if d not in ids:
            errors.append(f"{b.split(':', 1)[0]}: depends_on unknown task {d}")
print("\n".join(errors) if errors else f"OK: {len(ids)} tasks")
sys.exit(1 if errors else 0)