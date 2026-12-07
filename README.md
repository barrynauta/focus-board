# Focus Board

A macOS menu-bar app to work through the day one task at a time. Click the checklist icon in the menu bar and a window opens with three tabs: an Eisenhower matrix to sort your tasks, a Today list to work from with a Pomodoro timer, and your calendar.

(All tasks and events in the pictures below are made up.)

### Matrix: sort what you have to do

Every task sits in one of four quadrants. By default they are the classic Eisenhower ones: **Do** (urgent and important), **Schedule** (important, not urgent), **Delegate** (urgent, not important) and **Delete** (neither). Rename and recolour them under the gear menu, *Quadrants...*.

Type a task in the bar at the top and pick its quadrant. Right-click a task to move it to another quadrant, tick it off, or put it on Today; the sun button does the last one too. Tasks with a filled sun are already on Today.

<img src="docs/matrix.png" width="736" alt="The matrix with the four classic quadrants and a few tasks in each">

### Today: the short list you work from

The tasks you picked for today, in the order you want to do them: drag to reorder, click the circle when a task is done. The coloured bar and chip show the quadrant a task came from, and the time shows how long you focused on it today. Ticked off by mistake? Open *Done today* and click the check to undo.

<img src="docs/today.png" width="496" alt="Today: four tasks in order, two with focus time">

### Details of a task

Click a task, in Today or in the matrix, to see everything about it: quadrant, notes, when it was added and how long you focused on it. From here you can move it, tick it off, take it off Today, or edit its text and notes.

<img src="docs/detail.png" width="436" alt="Details of a task: quadrant chip, notes, added date, focus time, and buttons">

### Focus mode

*Start focus* opens a small panel that stays on top of your other windows, with the first task of Today and a Pomodoro timer: 25 minutes of focus, 5 minutes of break, a long break of 15 after four rounds (all adjustable in the gear menu). The dots count the focus periods you did today. The buttons pause, tick the task off (the timer goes on with the next one), move it to the end of Today, or stop. A sound marks the end of each focus period and break. The panel never takes the keyboard away from what you are working on.

<img src="docs/focus.png" width="396" alt="Focus panel: the current task and a 24:55 countdown with pause, done, later and stop buttons">

### Calendar: today and the week ahead

Two columns side by side. *Today* lists all-day events first, dims what is over and draws a red line at the current time; *Upcoming* shows the next seven days. The events come from macOS Calendar, so every account you added there (iCloud, Google, Exchange) shows up; Focus Board only reads them. Hide calendars you don't need in the *Calendars* menu, and click an event for its location, attendees and notes. macOS asks for calendar access the first time you open the tab.

<img src="docs/calendar.png" width="736" alt="Calendar: today's events with a now-line at 13:40 next to the coming seven days">

## Your data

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
