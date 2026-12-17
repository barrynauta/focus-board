# Focus Board

A macOS menu-bar app to work through the day one task at a time. Click the checklist icon in the menu bar and a window opens with three tabs: Today (your tasks for the day on a timeline, with a Pomodoro timer), an Eisenhower matrix to sort your tasks, and your calendar, plus a Check-in tab when [plugins](#plugins) such as a feelings journal or a photo of the day use it. Today and the matrix are two views on the same tasks: what you plan, tick off or delay in one shows in the other.

(All tasks and events in the pictures below are made up.)

### Matrix: sort what you have to do

Every task sits in one of four quadrants. By default they are the classic Eisenhower ones: **Do** (urgent and important), **Schedule** (important, not urgent), **Delegate** (urgent, not important) and **Delete** (neither). Rename and recolour them under the gear menu, *Quadrants...*.

Each quadrant lists tasks in flight first, then by due date (the leading date such as "Mon 14 Dec", or a "(due 2026-12-24)"), overdue on top, then the undated ones in file order. Type a task in the bar at the top and pick its quadrant. Drag a task onto another quadrant (also the folded ones under *More*) to move it. Right-click a task to move it, tick it off, or put it on Today; the sun button does the last one too. Tasks with a filled sun are already on Today.

<img src="docs/matrix.png" width="736" alt="The matrix with the four classic quadrants and a few tasks in each">

The matrix is also on the iPhone, as a Home Screen widget made with Claude's widgets: your boards by quadrant, with Done on each task and a picker for the board. See [iPhone widget](ios-widget/).

<img src="ios-widget/docs/widget-large.png" width="342" alt="The large iPhone widget: quadrant tiles with counts, the board button and 3 urgent tasks with a Done button each">

### Today: your day on a timeline

Today and the day plan are one tab (since 14 Dec 2026). On top, *To plan*: the Today tasks that have no time yet. Drag one onto the timeline, click + to put it at the next free half hour, or click the circle when it is done. Right-click one to plan a time, delay it or take it off Today. Below is the timeline (see [Day plan](#day-plan-give-your-tasks-a-time)). *Done (n)* in the bar lists what you ticked off today; pick one to undo it.

The picture on top is a [plugin](#plugins) (photo in the screenshot: Dominicus Johannes Bergsma, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0), via Wikimedia Commons).

### Planning from the matrix, delaying, rescheduling

The sun button next to a task in the matrix opens a small planner: *Today, no time yet* puts it in *To plan*; a day, a time and a length give it a block straight away. A later day writes that day as the task's due date on its board line, so the matrix sorts it there; the block waits on that day and the task joins Today when the day comes. A filled sun means on Today, a calendar icon means planned on a later day.

A task you don't get to stays in the matrix. Right-click it in *To plan* or on the timeline: *Delay* (tomorrow, the day after, next Monday, in two weeks) takes it off Today and its open blocks, and writes the new date on its line; *Reschedule or delay...* moves its block to another day and time, or delays it to a date you pick. Ticking a task off anywhere (circle in *To plan*, checkmark on a block, the timer) ticks it off on its board.

### Details of a task

Click a task, in Today or in the matrix, to see everything about it: quadrant, notes, when it was added and how long you focused on it. From here you can move it, tick it off, take it off Today, or edit its text and notes.

*Send to Claude* opens [Claude Code](https://code.claude.com/docs/en/deep-links) in your terminal with a prompt about the task filled in: the task's line and where it is. The prompt asks Claude to analyse the task first and to start only after you say yes, and to tick the task off on its board line when it is done. Nothing is sent until you press Enter. With `"terminal": "warp"` it opens a new [Warp](https://www.warp.dev) tab instead, in that folder, that starts `claude` with the prompt (through a Warp tab config the app writes to `~/.warp/tab_configs/focus_board_claude.toml`); there Claude reads the prompt straight away, and the prompt itself makes it ask before it starts. Change the prompt and the folder Claude Code starts in with `claude` in `config.json` (see [Markdown task lists](#markdown-task-lists-instead-of-tasksjson)).

<img src="docs/detail.png" width="436" alt="Details of a task: quadrant chip, notes, added date, focus time, and buttons">

### Focus mode

*Start focus* opens a small panel that stays on top of your other windows, with the first task of Today and a Pomodoro timer: 25 minutes of focus, 5 minutes of break, a long break of 15 after four rounds (all adjustable in the gear menu). The dots count the focus periods you did today. The buttons pause, tick the task off (the timer goes on with the next one), move it to the end of Today, or stop. A sound marks the end of each focus period and break. The panel never takes the keyboard away from what you are working on. A planned block on the Today tab starts the same panel by itself, timed to the block instead of 25 minutes (see [Day plan](#day-plan-give-your-tasks-a-time)).

The tomato in the panel follows the timer: determined, with a headband, while you focus; a blank look when paused; dozing during a break; cheering when a focus period is done; eyes wide when the break is over.

<img src="docs/tomato.png" width="660" alt="The tomato's five moods: focusing, paused, on a break, focus period done, break over">

<img src="docs/focus.png" width="396" alt="Focus panel: the current task and a 24:55 countdown with pause, done, later and stop buttons">

### Do Not Disturb while focusing

Focus Board can switch macOS Do Not Disturb on while the focus timer is open (a Pomodoro or a planned block) and off when you stop, a block ends, or you quit the app. macOS has no way for an app to do that by itself, so it runs two shortcuts that you make once in the Shortcuts app:

1. New shortcut, name it exactly `Focus Board DND on`. Add the action *Set Focus*, set it to *Turn Do Not Disturb On* *Until Turned Off*.
2. New shortcut `Focus Board DND off`, action *Set Focus*: *Turn Do Not Disturb Off*.
3. In the gear menu, switch on *Do Not Disturb while focusing* (it appears once both shortcuts exist; give it a few seconds).

You can pick another Focus than Do Not Disturb in the shortcuts, such as *Work*, or let them do more, such as closing Mail. The bear and the bell are Focus Board's own and still show.

### Calendar: today and the week ahead

Two columns side by side. *Today* lists all-day events first, dims what is over and draws a red line at the current time; *Upcoming* shows the next seven days. The events come from macOS Calendar, so every account you added there (iCloud, Google, Exchange) shows up; Focus Board only reads them. Hide calendars you don't need in the *Calendars* menu (here or on the Today tab); calendars you switch off in the Calendar app still reach other apps, so choose them here. Click an event to open it in the Calendar app; right-click for its location, attendees and notes here (also on the Today tab). macOS asks for calendar access the first time you open the tab, and again only if the app's signature changes (see [Build](#build)).

<img src="docs/calendar.png" width="736" alt="Calendar: today's events with a now-line at 13:40 next to the coming seven days">

### Day plan: give your tasks a time

The timeline on the Today tab, a bit like Structured. Drag a block to move it, drag its lower edge to make it longer or shorter, right-click for a length, *Focus on this now*, *Reschedule or delay...*, *Delay* or *Remove from the plan*. Click an empty spot for a block of your own, such as lunch or the gym. Your calendar events stand in their own lane, read only; the *Calendars* menu picks which calendars show (calendars you switch off in the Calendar app still reach other apps, so choose here). The red line is now, the block you are in has an outline, and the top line says how much is planned and how much is still free before 18:00. The arrows plan the next seven days.

What happens around a planned block:

- **Two minutes before:** a small golden bell swings in at the bottom right of the screen, where the bear visits, rings and says what is coming up. Click it to send it away.
- **At the start:** the focus timer opens and starts by itself, for the block's own length (a 30-minute block gives 30 minutes), also for a block you typed yourself. The timer opening is the signal, so there is no second bell. With *Start the timer when a block starts* switched off in the gear menu, the bell says *Now: ...* instead.
- **During the block:** the checkmark in the timer ends the block as done (a task block ticks its task off too); the cross only stops the timer.
- **At the end:** the timer stops and the bell says *Time's up*.
- **macOS notifications:** at the start (a task block gets a *Start focus* button) and at the end (*Done*, or *15 minutes more*). Useful when the screen is locked; macOS asks once for permission, or allow Focus Board under System Settings, Notifications.

Calendar events get none of this, your calendar app already reminds you. *Remind me of planned blocks* in the gear menu switches the bell, the timer start and the notifications off together.

Ticking a task block off ticks the task off on its board. *Start focus* takes the task of the block you are in. The plan is stored with your other app data; nothing is written to your calendar.

<img src="docs/day.png" width="736" alt="Day: two tasks still to plan on the left; on the right a timeline with a stand-up from the calendar, three planned blocks and the now-line at lunch">

## Your data

Everything stays on your Mac, in `~/Library/Application Support/FocusBoard/`:

| File | What |
|---|---|
| `tasks.json` | your tasks |
| `data.json` | the Today list, the Day plan, focus time per task, settings |
| `config.json` | optional: quadrant names and colours, or a different task source (below) |

No account, no telemetry, and no network unless you turn on a plugin that uses it.

## Build

Needs macOS 14 and the Swift toolchain (Xcode or the command line tools).

    git clone https://github.com/barrynauta/focus-board.git
    cd focus-board && ./make_app.sh
    open ~/Applications/FocusBoard.app

`make_app.sh` builds a release binary, wraps it in an app bundle, signs it and installs it in `~/Applications`. It builds with `Pal` (the bear and the character sheets, also used by Posture Pal), which is in the `Pal` folder of this repository.

**Signing.** macOS ties privacy permissions, such as calendar access, to the app's signature. An ad hoc signature changes with every build, so macOS would ask again after each rebuild. The script therefore signs with a local code-signing certificate when the login keychain has one (name in `SIGN_IDENTITY`, default `Barry Local Code Signing`), and falls back to ad hoc otherwise. To make your own, once:

    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout key.pem -out cert.pem \
      -subj "/CN=My Local Code Signing" -addext "keyUsage=critical,digitalSignature" \
      -addext "extendedKeyUsage=critical,codeSigning" -addext "basicConstraints=critical,CA:false"
    openssl pkcs12 -export -legacy -inkey key.pem -in cert.pem -name "My Local Code Signing" -out id.p12 -passout pass:temp
    security import id.p12 -k ~/Library/Keychains/login.keychain-db -P temp -T /usr/bin/codesign
    rm key.pem id.p12
    SIGN_IDENTITY="My Local Code Signing" ./make_app.sh

The certificate does not need to be trusted and never leaves your Mac; it only gives the app a stable identity there.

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

`quadrants` are the four cells, in the order top left, top right, bottom left, bottom right; `folded` are extra lists shown collapsed under the matrix. Colours: red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray. Other optional fields: `dataFile` (where `data.json` lives), the parts below, `plugins` (see [Plugins](#plugins)) `markdown.appendToFirstBlock` (boards where new tasks go at the end of the first block instead of under the first `##` heading) and `markdown.openAt` (the link that opens a board file at a task's line, with `{path}` and `{line}`; default `vscode://file{path}:{line}`, `""` opens the file in its default app). `claude.cwd` is the folder *Send to Claude* starts Claude Code in (default your home folder) and `claude.prompt` its prompt, with `{task}`, `{board}`, `{path}` and `{line}`; `claude.terminal` is `"link"` (default, Claude Code's own link) or `"warp"`.

On markdown boards, moving a task to another quadrant (drag or right-click) changes its priority tag on the line (`#urgent`, `#important`, `#followup`, `#low`, by the `rules`). A move that no tag can make, such as out of a list a board rule fills, is refused with a message.

## Parts you can turn on and off

Focus Board is a todo matrix with a Today list at heart; the rest is optional, in `config.json` (restart Focus Board after a change):

| Field | Default | What |
|---|---|---|
| `pomodoro` | `true` | the Pomodoro timer: *Start focus*, the focus panel, focus time per task, the minutes in the gear menu. `false` leaves the matrix, Today, the calendar and the Day plan; blocks then get the bell, not the timer |
| `tomato` | `true` | the tomato in the focus panel |
| `posture` | `false` | posture nudges, as in [Posture Pal](https://github.com/barrynauta/mac-apps/tree/main/posture-pal): after 20 minutes of active time at the Mac (locked screen, sleep or two minutes away start the count again) the Pal (the bear, or the character you chose) steps in at the bottom right and reminds you to sit tall. During a call (camera or microphone in use) it waits. The gear menu shows when the next one comes, and has *Show the Pal now*, snooze and the interval |
| `pal` | `false` | the same Pal visits at the start and end of each focus period |
| `character` | `"bear"` | who comes for `posture` and `pal`: `"bear"`, `"panda-bamboo"`, `"panda-martial-arts"`, `"random"` (another one each visit), the name of your own sheet in `~/Library/Application Support/Pal/Characters`, or a path to a sheet. Also in the gear menu under *Character*, with *Add your own character...*. Read at each visit, so a change counts without a restart. See [Posture Pal](../posture-pal/#characters) for making your own |

```json
{ "pomodoro": true, "tomato": true, "posture": true, "pal": true }
```

With `posture` on you don't need the separate Posture Pal app; run one of the two, or the bear comes twice. *Open at login* is in the gear menu.

## Plugins

A plugin is a small program that Focus Board runs now and then and shows as a card at the top of the Today tab. Four come with it:

- [`plugins/photos-of-the-day.swift`](plugins/photos-of-the-day.swift): a picture from your own Photos library. A photo taken on this day in an earlier year ("7 years ago today"), else one of your favourites, else any photo; screenshots skipped, wide photos and favourites first. macOS asks once whether Focus Board may read your photos; nothing leaves your Mac. Options: `album` (only photos from that album), `pick` (`on-this-day`, `favourites` or `any`). Refresh picks another one.
- [`plugins/daily-image.sh`](plugins/daily-image.sh): the Wikimedia Commons picture of the day (free, no account or key; once a day it fetches the picture and keeps it on your Mac).
- [`plugins/challenge.py`](plugins/challenge.py): a habit challenge as a checklist. A challenge has phases (say three months), each adding habits to the daily list; tick them on the card, which shows the day, the phase and your streak of complete days. The first run writes an example challenge to the plugin's cache folder; edit it, or point the `file` option at your own. Option `source` hands the list to another program instead (run as `<source> card`, and `<source> tap <id>` on a click), for a list that ticks itself from your own data.
- [`plugins/feelings.py`](plugins/feelings.py): name how you feel on Gloria Willcox's Feeling Wheel. Tap a family (mad, sad, scared, joyful, powerful, peaceful), a word, how strong (a bit, quite, very, deeply), and what it was about; *Journal* takes a longer entry. The card shows the week's tally of good and hard feelings, never what you wrote. Option `model`: `willcox` (default) or `plutchik`, Robert Plutchik's wheel, where the ring already says how strong (strong in the middle, mild outside) with the pairs such as love and awe around it. *Open the wheel* shows it full size. Entries go to markdown files in the `folder` option (default: the plugin's cache folder), or to commands of your own (`felt`, `journal`) that get the sentence as their last argument; a command's answer shows on the card, and one ending in a question mark gets a field to answer it.

Click a card to open its link (the picture's page, or your photo full size in Preview); right-click to refresh it or hide it until tomorrow.

Turn a plugin on in `config.json`:

```json
"plugins": [
  {"name": "photos-of-the-day", "everyMinutes": 60, "place": "checkin",
   "url": "https://raw.githubusercontent.com/barrynauta/mac-apps/4f73d4f532522052143ba0d78b9a62a531e387d8/focus-board/plugins/photos-of-the-day.swift",
   "sha256": "0e676b0112782fcac2271f4703bfcf34e195e51eb778921db97517d2bd537579",
   "options": {"pick": "on-this-day"}}
]
```

| Field | What |
|---|---|
| `name` | the program's file name in `~/Library/Application Support/FocusBoard/plugins/`, with or without its extension |
| `url` | optional: where to download it from when it is not in the plugins folder yet. Downloaded once, never updated; to update, delete the file. Point it at a commit (as above), not at `main`, so the file cannot change under you |
| `sha256` | required with `url`: the SHA-256 of that file. A download that does not match is not installed, and a `url` without it is not downloaded. Get it with `curl -fsSL <url> \| shasum -a 256` after reading the file |
| `everyMinutes` | how often it runs (default 60). The daily image fetches only once a day, whatever this says |
| `place` | where the card shows: `checkin`, the Check-in tab (picture cards in a column on the right; the tab shows only when a plugin uses it), or `today`, above the day plan |
| `options` | handed to the program as environment variables `FOCUSBOARD_OPTION_<NAME>`, e.g. `FOCUSBOARD_OPTION_PICK` (the daily image takes `lang`, default `en`) |

Only plugins listed in `config.json` run; a file in the plugins folder does nothing by itself. Restart Focus Board after changing the list.

**Writing your own.** Any executable works: a shell script, Python (`.py` runs with `/usr/bin/python3`), a compiled program, or a Swift file, which Focus Board compiles once with `swiftc` (and again when the file changes), so it can use Apple frameworks such as Photos. It prints one JSON object, every field optional:

```json
{"title": "Waterfall above the Panixersee", "subtitle": "Picture of the day · CC BY-SA 4.0",
 "text": "shown when there is no image", "image": "/a/local/file.jpg", "link": "https://..."}
```

A text card can also be a checklist: add `"items": [{"id": "walk", "text": "8,000 steps", "done": false, "detail": "5,210 so far"}]` (`done` and `detail` optional). A click on an item ticks it on screen at once and runs the plugin again with `FOCUSBOARD_ACTION=tick` and `FOCUSBOARD_ITEM=<id>`; the card it prints then replaces the old one, so the plugin decides what a click means.

Two more parts for text cards: `"chips": [{"id": "mad", "text": "mad", "color": "red"}]`, buttons in rows (a click runs the plugin with `FOCUSBOARD_ACTION=choose`), and `"input": {"id": "about", "placeholder": "...", "button": "Keep", "lines": 1}`, a text field (sending runs it with `FOCUSBOARD_ACTION=input` and the text in `FOCUSBOARD_TEXT`). With these a plugin can ask a few questions in a row, keeping its own state in its cache folder.

A card can also offer a wheel to pick from: `"wheel": {"button": "Open the wheel", "title": "...", "center": "tap a wedge", "rings": [{"inner": 0.17, "outer": 0.4, "fontSize": 10, "segments": [{"id": "pick:joy", "text": "Joy", "color": "#EBC24E", "from": -22.5, "to": 22.5}]}], "chips": [...]}`. Rings go from the centre out (`inner` and `outer` as parts of the radius), angles in degrees from the top, clockwise; colours by name or `#RRGGBB`. Focus Board draws it in a sheet, lights a segment under the pointer and runs the plugin with `FOCUSBOARD_ACTION=choose` and the segment's id on a click; labels follow the ring or the radius, whichever fits.

<img src="docs/feelings-wheel.png" width="430" alt="The feelings plugin's Plutchik wheel: eight emotions in three intensities, with the pairs around them">

With an `image` the card is a picture with the title over it; without one it is a text card. The image must be a local file: download it into the folder in `FOCUSBOARD_CACHE`, which is the plugin's own (`plugin-cache/<name>/` in the data folder) and also its working directory. `FOCUSBOARD_FORCE=1` means the user asked for a refresh. Printing nothing hides the card; a non-zero exit or output that is not JSON keeps the last card and logs the error (Console.app, process FocusBoard). A run that takes longer than 60 seconds is stopped.

A plugin runs as you, with access to everything you have: only turn on plugins you have read or trust, and mind that a `url` pointing at someone else's repository runs whatever is there at the moment of the download.

## iPhone widget

The matrix also works as a Home Screen widget on the iPhone, made with Claude's widgets (beta): your boards by quadrant, Done on each task, a detail view and a board picker with "All". It reads your boards through a connector in Claude. Files and steps are in [ios-widget/](ios-widget/).

## Checks without the UI

    .build/release/FocusBoard --dump [--all]          # what the app reads, with the quadrant of each task
    .build/release/FocusBoard --addtest tasks "Text"  # add a task to Today
    FOCUSBOARD_HOME=/tmp/fb .build/release/FocusBoard --dump   # use another data folder
    .build/release/FocusBoard --plugintest <name>     # run one plugin from config.json once and print its card or error
    ./make_screenshots.sh                              # redo the pictures in docs/ from made-up tasks and events

## Licence

MIT, see [LICENSE](LICENSE).

## License

MIT, see [LICENSE](LICENSE). Focus Board started in [mac-apps](https://github.com/barrynauta/mac-apps) and moved here with its history on 17 Dec 2026.
