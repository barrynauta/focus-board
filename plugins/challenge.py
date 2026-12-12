#!/usr/bin/env python3
"""Focus Board plugin: a habit challenge as a checklist card on the Today tab.

A challenge is a few phases (for example three months), each adding habits to the daily list.
Tick a habit on the card; the card shows the day, the phase and your streak of complete days.

Options (config.json, "options"):
  file    a challenge file of your own (JSON, format below). Without it, an example is written to the
          plugin's cache folder the first time; edit that one or point "file" elsewhere.
  source  instead of a file: a command that keeps the list itself (sensors, reminders, ...). It is run
          as "<source> card" and, on a click, "<source> tap <id>"; both print a Focus Board card.

Challenge file:
  {"name": "90 days of discipline", "start": "2027-01-04",
   "phases": [{"name": "Month 1: the basics", "days": 28, "add": ["Up at 07:30", "Drink a litre of water"]},
              {"name": "Month 2: push", "days": 28, "add": ["One hour of focused work"]}]}

Habits carry over: each phase keeps the earlier ones and adds its own. Ticks stay on your Mac, in the
plugin's cache folder (ticks.json). Nothing leaves your Mac.
"""
from __future__ import annotations

import json
import os
import re
import shlex
import subprocess
import sys
from datetime import date, timedelta
from pathlib import Path

CACHE = Path(os.environ.get("FOCUSBOARD_CACHE", "."))
OPT_FILE = os.environ.get("FOCUSBOARD_OPTION_FILE")
OPT_SOURCE = os.environ.get("FOCUSBOARD_OPTION_SOURCE")
ACTION = os.environ.get("FOCUSBOARD_ACTION")
ITEM = os.environ.get("FOCUSBOARD_ITEM")

EXAMPLE = {
    "name": "90 days of discipline",
    "start": (date.today() + timedelta(days=(7 - date.today().weekday()) % 7 or 7)).isoformat(),
    "phases": [
        {"name": "Month 1: the basics", "days": 28,
         "add": ["Up at the same time, weekends too", "Drink a litre of water", "Five minutes of journaling"]},
        {"name": "Month 2: push", "days": 28,
         "add": ["One hour of focused work", "Move for 20 minutes"]},
        {"name": "Month 3: lock it in", "days": 35,
         "add": ["Keep a streak on your hardest habit"]},
    ],
}


def emit(card: dict) -> None:
    print(json.dumps(card, ensure_ascii=False))


def from_source(cmd: str) -> None:
    args = [os.path.expanduser(a) for a in shlex.split(cmd)]
    args += ["tap", ITEM] if ACTION == "tick" and ITEM else ["card"]
    r = subprocess.run(args, capture_output=True, text=True, timeout=50)
    if r.returncode != 0:
        sys.exit(f"source failed: {r.stderr.strip()[-300:]}")
    sys.stdout.write(r.stdout)


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")[:40]


def habits_for(ch: dict, day: date) -> tuple[str | None, list[str], int, int]:
    """(phase name, habits, day number, total days) for a day; phase None outside the challenge."""
    start = date.fromisoformat(ch["start"])
    total = sum(p["days"] for p in ch["phases"])
    n = (day - start).days
    habits: list[str] = []
    edge = 0
    for p in ch["phases"]:
        habits += p.get("add", [])
        edge += p["days"]
        if 0 <= n < edge:
            return p["name"], habits, n + 1, total
    return None, habits, n + 1, total


def streak(ch: dict, ticks: dict, today: date) -> int:
    """Complete days in a row, counting today only when it is complete already."""
    def complete(d: date) -> bool:
        phase, habits, _, _ = habits_for(ch, d)
        return phase is not None and set(map(slug, habits)) <= set(ticks.get(d.isoformat(), []))
    d = today if complete(today) else today - timedelta(days=1)
    n = 0
    while complete(d):
        n += 1
        d -= timedelta(days=1)
    return n


def main() -> None:
    if OPT_SOURCE:
        from_source(OPT_SOURCE)
        return
    path = Path(os.path.expanduser(OPT_FILE)) if OPT_FILE else CACHE / "challenge.json"
    if not path.exists():
        if OPT_FILE:
            sys.exit(f"challenge file not found: {path}")
        path.write_text(json.dumps(EXAMPLE, indent=2) + "\n")
    ch = json.loads(path.read_text())
    today = date.today()
    tick_file = CACHE / "ticks.json"
    ticks = json.loads(tick_file.read_text()) if tick_file.exists() else {}

    if ACTION == "tick" and ITEM:
        done = ticks.setdefault(today.isoformat(), [])
        done.remove(ITEM) if ITEM in done else done.append(ITEM)
        tick_file.write_text(json.dumps(ticks, indent=1))

    phase, habits, n, total = habits_for(ch, today)
    name = ch.get("name", "Challenge")
    if n < 1:
        start = date.fromisoformat(ch["start"])
        left = (start - today).days
        emit({"title": f"{name} · starts {start:%a %d %b}", "subtitle": f"in {left} day{'s' if left != 1 else ''}",
              "text": " · ".join(p["name"] for p in ch["phases"]) + (f" (edit {path})" if not OPT_FILE else "")})
        return
    if phase is None:
        emit({"title": f"{name} · done", "subtitle": f"{total} days"})
        return
    done = set(ticks.get(today.isoformat(), []))
    items = [{"id": slug(h), "text": h, "done": slug(h) in done} for h in habits]
    s = streak(ch, ticks, today)
    sub = f"{phase} · {sum(i['done'] for i in items)} of {len(items)} done" + (f" · streak {s}" if s else "")
    emit({"title": f"{name} · day {n} of {total}", "subtitle": sub, "items": items})


if __name__ == "__main__":
    main()
