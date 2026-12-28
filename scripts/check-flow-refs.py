#!/usr/bin/env python3
"""Check flows/*.json against the console contract (flow-contract v1).

  python3 scripts/check-flow-refs.py

Fails when a flow file or doors.json does not parse, a `refs` / `os_stage` entry
("<flow-basename>#<stage-id>") names no real stage, a `detect` id is not in the
contract list, an `in[]` or `tools` item has a bad shape, or an object repeats a key (JSON keeps
only the last one, so the earlier text never reaches the agent, the page or the console).
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DETECT = {"organization", "cloud_account", "pool_created", "pool_ready",
          "peering_created", "peering_ready", "cleanup", "quota_gpu"}
errs = []
stages = {}


def no_dup_keys(pairs):
  keys = [k for k, _ in pairs]
  dups = sorted({k for k in keys if keys.count(k) > 1})
  if dups:
    raise ValueError(f"duplicate key(s) {dups} in an object with id {dict(pairs).get('id')!r}")
  return dict(pairs)


step_doors = []
for f in sorted(ROOT.glob("plugins/*/skills/*/flows/*.json")):
  try:
    d = json.loads(f.read_text(), object_pairs_hook=no_dup_keys)
  except ValueError as e:
    errs.append(f"{f.name}: {e}")
    continue
  if f.name == "doors.json":
    doors = d
    continue
  for st in d["stages"]:
    stages[f"{f.stem}#{st['id']}"] = st
    for s in st["steps"]:
      where = f"{f.stem}#{st['id']}:{s['id']}"
      if "detect" in s and s["detect"] not in DETECT:
        errs.append(f"{where}: unknown detect {s['detect']!r}")
      if "doors" in s:
        step_doors.append((where, s["doors"]))
      if "tools" in s:
        tl = s["tools"]
        ok = isinstance(tl, list) and tl and all(
          isinstance(x, dict) and isinstance(x.get("id"), str) and isinstance(x.get("label"), str)
          and isinstance(x.get("d"), str) and set(x) <= {"id", "label", "d", "c"} for x in tl)
        if not ok or len({x["id"] for x in tl}) != len(tl):
          errs.append(f"{where}: tools must be a non-empty list of {{id, label, d, c?}} with unique ids")
      if any(not isinstance(s.get(k, False), bool) for k in ("owner_only", "infra_only")):
        errs.append(f"{where}: owner_only and infra_only must be booleans")
      for i in s.get("in", []):
        ok = isinstance(i, str) or (isinstance(i, dict) and isinstance(i.get("label"), str)
                                    and set(i) <= {"label", "secret", "placeholder"})
        if not ok:
          errs.append(f"{where}: bad in[] item {i!r}")
        elif isinstance(i, dict) and "placeholder" in i and i["placeholder"] not in s.get("c", ""):
          errs.append(f"{where}: placeholder {i['placeholder']!r} not in c")

try:
  doors
except NameError:
  sys.exit("doors.json not found")
for door in doors["doors"]:
  refs = list(door.get("os_stage", {}).values())
  for cs in door["stages"]:
    refs += cs["refs"]
    if not cs["refs"] and "skill" not in cs:
      errs.append(f"{door['id']}/{cs['id']}: empty refs need a skill")
  for r in refs:
    if r not in stages:
      errs.append(f"{door['id']}: ref {r!r} is not a stage")
  ids = [cs["id"] for cs in door["stages"]]
  if len(ids) != len(set(ids)):
    errs.append(f"{door['id']}: duplicate console stage ids")
door_ids = {d["id"] for d in doors["doors"]}
for where, ds in step_doors:
  if not isinstance(ds, list) or not ds or not set(ds) <= door_ids:
    errs.append(f"{where}: doors must be a non-empty list of door ids, got {ds!r}")
for e in errs:
  print("FAIL ", e)
if not errs:
  print(f"OK    flows and doors.json: {len(stages)} stages, {len(doors['doors'])} doors")
sys.exit(1 if errs else 0)
