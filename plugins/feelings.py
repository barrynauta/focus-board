#!/usr/bin/env python3
"""Focus Board plugin: name how you feel, on Gloria Willcox's Feeling Wheel, and keep a journal line.

Tap a family (mad, sad, scared, joyful, powerful, peaceful), then a word, then how strong
(a bit, quite, very, deeply), and say what it was about if you like. A "Journal" button takes a
longer entry. The card shows this week's tally of good and hard feelings, never what you wrote.

Options (config.json, "options"):
  folder   where to keep the log when no command is set: feelings-YYYY-MM.md and journal-YYYY-MM.md
           (default: the plugin's cache folder). Plain markdown, one line per entry.
  felt     instead: a command that keeps a feeling. The sentence ("quite frustrated about the
           meeting") is added as its last argument. Its output is shown on the card; when it ends
           with a question mark, the card asks for an answer and sends the sentence again with it.
  journal  instead: a command that keeps a journal entry, the text added as its last argument.

Commands get up to 40 seconds before the card says it is still busy; the result shows when the
card runs next. Nothing leaves your Mac unless your command sends it somewhere.

Reference: Gloria Willcox, "The Feeling Wheel", Transactional Analysis Journal 12(4), 1982.
"""
from __future__ import annotations

import json
import os
import shlex
import subprocess
import time
from datetime import date, datetime, timedelta
from pathlib import Path

CACHE = Path(os.environ.get("FOCUSBOARD_CACHE", "."))
STATE = CACHE / "state.json"
TALLY = CACHE / "tally.json"
ACTION = os.environ.get("FOCUSBOARD_ACTION", "")
ITEM = os.environ.get("FOCUSBOARD_ITEM", "")
TEXT = os.environ.get("FOCUSBOARD_TEXT", "").strip()
OPT = {k: os.environ.get("FOCUSBOARD_OPTION_" + k.upper(), "") for k in ("folder", "felt", "journal")}

WHEEL = {
    "mad": ("red", ["hurt", "hostile", "angry", "critical", "frustrated", "irritated", "annoyed",
                    "fed up", "jealous", "skeptical", "resentful", "impatient"]),
    "sad": ("blue", ["tired", "bored", "lonely", "guilty", "ashamed", "depressed", "disappointed",
                     "sleepy", "down", "discouraged"]),
    "scared": ("purple", ["anxious", "insecure", "confused", "helpless", "rejected", "worried",
                          "nervous", "uneasy", "overwhelmed", "embarrassed"]),
    "joyful": ("yellow", ["excited", "energetic", "cheerful", "hopeful", "playful", "amused",
                          "creative", "happy", "delighted", "enthusiastic"]),
    "powerful": ("orange", ["proud", "important", "respected", "appreciated", "confident",
                            "valued", "worthwhile", "determined", "aware"]),
    "peaceful": ("green", ["content", "thoughtful", "trusting", "loving", "relieved", "calm",
                           "relaxed", "grateful", "serene", "nurturing"]),
}
HARD = {"mad", "sad", "scared"}
INTENSITY = ["a bit", "quite", "very", "deeply"]
IDLE_RESET = timedelta(minutes=30)


def load(p: Path, default):
    try:
        return json.loads(p.read_text())
    except Exception:
        return default


def save(state: dict) -> None:
    state["at"] = time.time()
    STATE.write_text(json.dumps(state))


def emit(card: dict) -> None:
    print(json.dumps(card, ensure_ascii=False))


def chip(id_: str, text: str, color: str | None = None) -> dict:
    return {"id": id_, "text": text, **({"color": color} if color else {})}


# ------------------------------------------------------------------ keeping

def start(kind: str, text: str) -> dict:
    """Keep a feeling or journal entry: by the command in the options, or in a markdown file."""
    cmd = OPT[kind]
    if not cmd:
        folder = Path(os.path.expanduser(OPT["folder"])) if OPT["folder"] else CACHE
        folder.mkdir(parents=True, exist_ok=True)
        now = datetime.now()
        with (folder / f"{'feelings' if kind == 'felt' else 'journal'}-{now:%Y-%m}.md").open("a") as f:
            f.write(f"- {now:%Y-%m-%d %H:%M} | {text}\n")
        return {"done": True, "out": "Kept."}
    out = CACHE / f"{kind}.out"
    args = [os.path.expanduser(a) for a in shlex.split(cmd)] + ["--", text]
    p = subprocess.Popen(args, stdout=out.open("w"), stderr=subprocess.STDOUT, start_new_session=True)
    job = {"pid": p.pid, "out": str(out), "kind": kind}
    for _ in range(80):  # up to 40 seconds, well inside Focus Board's 60
        if p.poll() is not None:
            return {"done": True, "out": out.read_text().strip() or "Kept.", "code": p.returncode}
        time.sleep(0.5)
    return {"done": False, "job": job}


def check(job: dict) -> dict:
    try:
        os.kill(job["pid"], 0)
        return {"done": False, "job": job}
    except OSError:
        return {"done": True, "out": Path(job["out"]).read_text().strip() or "Kept."}


def kept(out: str) -> bool:
    """A feeling counts once the command kept it: not a question, not a refusal or an error."""
    o = out.strip().lower()
    return not o.endswith("?") and "nothing was kept" not in o and "nothing saved" not in o and "error" not in o


def count(family: str) -> None:
    t = load(TALLY, {})
    day = t.setdefault(date.today().isoformat(), {"good": 0, "hard": 0})
    day["hard" if family in HARD else "good"] += 1
    TALLY.write_text(json.dumps(t))


def week_line() -> str:
    t = load(TALLY, {})
    monday = date.today() - timedelta(days=date.today().weekday())
    good = sum(v["good"] for d, v in t.items() if d >= monday.isoformat())
    hard = sum(v["hard"] for d, v in t.items() if d >= monday.isoformat())
    return f"This week: {good} good, {hard} hard" if good or hard else "Nothing kept yet this week"


# ------------------------------------------------------------------ steps

def handle(state: dict) -> dict:
    step = state.get("step", "home")
    if ACTION == "choose":
        if ITEM == "done":
            return {"step": "home"}
        if ITEM == "back":
            back = {"family": "home", "intensity": "family", "about": "intensity", "journal": "home"}
            return {**state, "step": back.get(step, "home")}
        if ITEM == "journal":
            return {"step": "journal"}
        if ITEM.startswith("fam:"):
            return {"step": "family", "family": ITEM[4:]}
        if ITEM.startswith("word:"):
            return {**state, "step": "intensity", "word": ITEM[5:]}
        if ITEM.startswith("int:"):
            return {**state, "step": "about", "intensity": ITEM[4:]}
        if ITEM == "skip" and step == "about":
            return keep(state, f"{state['intensity']} {state['word']}")
    if ACTION == "input" and TEXT:
        if ITEM == "about" and step == "about":
            return keep(state, f"{state['intensity']} {state['word']} about {TEXT}")
        if ITEM == "answer" and step == "result":
            return keep(state, f"{state['sentence']} ({TEXT})")
        if ITEM == "journal" and step == "journal":
            r = start("journal", TEXT)
            return {"step": "result" if r["done"] else "busy", "kind": "journal", **r}
    return state


def keep(state: dict, sentence: str) -> dict:
    r = start("felt", sentence)
    new = {"step": "result" if r["done"] else "busy", "kind": "felt", "family": state.get("family"),
           "sentence": sentence, **r}
    if r["done"] and kept(r["out"]):
        count(state.get("family", ""))
    return new


def card(state: dict) -> dict:
    step = state.get("step", "home")
    if step == "busy":
        r = check(state["job"])
        if not r["done"]:
            return {"title": "Keeping it ...", "subtitle": "still busy, shows here when done",
                    "chips": [chip("done", "Start over")]}
        state.update(step="result", **r)
        step = "result"
        if state.get("kind") == "felt" and kept(r["out"]):
            count(state.get("family", ""))
        save(state)
    if step in ("home",):
        return {"title": "How do you feel?", "subtitle": week_line(),
                "chips": [chip(f"fam:{f}", f, c) for f, (c, _) in WHEEL.items()] + [chip("journal", "Journal")]}
    if step == "family":
        f = state["family"]
        c, words = WHEEL[f]
        return {"title": f"{f.capitalize()}: which word fits?", "subtitle": "or the family itself",
                "chips": [chip(f"word:{f}", f, c)] + [chip(f"word:{w}", w, c) for w in words] + [chip("back", "Back")]}
    if step == "intensity":
        c = WHEEL[state["family"]][0]
        return {"title": f"How {state['word']}?", "subtitle": "a bit passes, deeply you will remember",
                "chips": [chip(f"int:{i}", f"{i} {state['word']}", c) for i in INTENSITY] + [chip("back", "Back")]}
    if step == "about":
        return {"title": f"{state['intensity'].capitalize()} {state['word']}", "subtitle": "About what, or whom?",
                "input": {"id": "about", "placeholder": "the meeting, a call, the walk ...", "button": "Keep"},
                "chips": [chip("skip", "Keep without"), chip("back", "Back")]}
    if step == "journal":
        return {"title": "Journal", "subtitle": "in your own words, kept as you write it",
                "input": {"id": "journal", "placeholder": "", "button": "Keep", "lines": 6},
                "chips": [chip("back", "Back")]}
    if step == "result":
        out = state.get("out", "Kept.")
        if state.get("kind") == "journal":
            ok = state.get("code", 0) == 0 and "error" not in out.lower()
            return {"title": "Kept." if ok else "Not kept", **({} if ok else {"text": out[-200:]}),
                    "chips": [chip("done", "Done")]}
        if out.rstrip().endswith("?"):
            return {"title": out, "input": {"id": "answer", "placeholder": "your answer", "button": "Send"},
                    "chips": [chip("done", "Leave it")]}
        return {"title": out, "subtitle": week_line(),
                "chips": [chip("journal", "Journal about it"), chip("done", "Done")]}
    return {"title": "How do you feel?"}


def main() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    state = load(STATE, {"step": "home"})
    if not ACTION and state.get("step") not in ("busy",) and time.time() - state.get("at", 0) > IDLE_RESET.total_seconds():
        state = {"step": "home"}
    if ACTION:
        state = handle(state)
    save(state)
    emit(card(state))


if __name__ == "__main__":
    main()
