# Focus Board

A macOS menu-bar app to work through the day one task at a time: an Eisenhower matrix for your tasks, a Today list with a Pomodoro timer, and your calendar next to it.

<img src="docs/matrix.png" width="680" alt="The matrix: Do, Schedule, Delegate and Delete, with tasks in each quadrant">

- **Matrix**: four quadrants, classic Eisenhower by default (Do, Schedule, Delegate, Delete). Rename and recolour them under the gear menu, *Quadrants...*. Add a task with the bar at the top, move it with a right-click, click it for the details (edit the text and notes there).
- **Today**: pick tasks into a Today list with the sun button, drag to reorder, tick them off with the circle. Ticked off by mistake? Open *Done today* and click the check to undo.
- **Focus mode**: a small always-on-top panel with the first Today task and a Pomodoro timer (25/5, a long break of 15 after 4; adjustable). Pause, *Done*, *Later* (to the end of Today), stop. A sound marks the end of a focus period or break.
- **Calendar**: two columns side by side, *Today* (all-day events first, a red now-line, past events dimmed) and *Upcoming* (the next 7 days). Read only, from macOS Calendar, so every account you added there (iCloud, Google, Exchange). Hide calendars in the tab's *Calendars* menu; click an event for its details. macOS asks for calendar access the first time you open the tab.

<p>
<img src="docs/today.png" width="440" alt="Today: four tasks picked from the matrix, with focus time per task">
<img src="docs/detail.png" width="380" alt="Details of a task: quadrant, notes, focus time, and buttons to move or edit it">
</p>
<p>
<img src="docs/focus.png" width="340" alt="Focus mode: the current task with a 25-minute timer">
</p>
<img src="docs/calendar.png" width="680" alt="Calendar: today's events with a now-line next to the coming seven days">

(All tasks and events in these pictures are made up.)

Everything stays on your Mac, in `~/Library/Application Support/FocusBoard/`:

| File | What |
|---|---|
| `tasks.json` | your tasks |
| `data.json` | the Today list, focus time per task, settings |
| `config.json` | optional: quadrant names and colours, or a different task source (below) |

No account, no network, no telemetry.

## Build

Needs macOS 14 and the Swift toolchain (Xcode or the command line tools).

    ./make_app.sh
    open ~/Applications/FocusBoard.app

`make_app.sh` builds a release binary, wraps it in an app bundle with an ad-hoc signature and installs it in `~/Applications`. Because the signature is ad hoc, macOS may ask for calendar access again after a rebuild.

## Markdown task lists instead of tasks.json

If you keep your tasks as checklists in markdown files, Focus Board can read and tick those instead. Lines `- [ ] ...` are open (`- [~]` is in flight), and a tag `#urgent`, `#important`, `#followup` or `#low` says where they belong. Ticking a task off rewrites only that line: `- [x] ... (done 7 Dec 2026)`.

List the files in a JSON file:

```json
{
  "work":     {"path": "~/notes/work/TODO.md", "title": "Work"},
  "personal": {"path": "~/notes/TODO.md", "title": "Personal", "section": "Open"}
}
```

(`section` limits a board to the lines under that heading.) Then point `config.json` at it and say which quadrant each tag or board goes to; the first matching rule wins, `"tag": "none"` matches lines without a tag:

```json
{
  "source": "markdown",
  "markdown": {
    "boards": "~/notes/boards.json",
    "order": ["work", "personal"],
    "rules": [
      {"board": "personal", "quadrant": "personal"},
      {"tag": "urgent", "quadrant": "do"},
      {"tag": "important", "quadrant": "schedule"},
      {"tag": "followup", "quadrant": "waiting"},
      {"tag": "low", "quadrant": "later"},
      {"tag": "none", "quadrant": "later"}
    ]
  },
  "quadrants": [
    {"id": "do", "name": "Do first", "color": "green", "hint": "#urgent"},
    {"id": "schedule", "name": "Schedule", "color": "purple", "hint": "#important"},
    {"id": "personal", "name": "Personal", "color": "orange"},
    {"id": "waiting", "name": "Waiting", "color": "pink", "hint": "#followup"}
  ],
  "folded": [
    {"id": "later", "name": "Later", "color": "blue", "hint": "#low"}
  ]
}
```

`quadrants` are the four cells, in the order top left, top right, bottom left, bottom right; `folded` are extra lists shown collapsed under the matrix. Colours: red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray. Other optional fields: `dataFile` (where `data.json` lives), `pal` (true: the bear from [Posture Pal](../posture-pal/) bows at the start and end of a focus period) and `markdown.appendToFirstBlock` (boards where new tasks go at the end of the first block instead of under the first `##` heading).

## Checks without the UI

    .build/release/FocusBoard --dump [--all]          # what the app reads, with the quadrant of each task
    .build/release/FocusBoard --addtest tasks "Text"  # add a task to Today
    FOCUSBOARD_HOME=/tmp/fb .build/release/FocusBoard --dump   # use another data folder
    ./make_screenshots.sh                              # redo the pictures in docs/ from made-up tasks and events

## Licence

MIT, see [LICENSE](LICENSE).
