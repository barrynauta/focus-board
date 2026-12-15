# Focus Board as an iPhone widget

The Focus Board matrix on your Home Screen, made with Claude's widgets (beta). It shows your todo boards by quadrant: urgent, important, follow-up and low. You can tick tasks off, open a task to read all of it, and switch between boards or see all of them at once.

<img src="docs/widget-large.png" width="342" alt="Large widget: quadrant tiles with counts, the board button and 3 urgent tasks, each with its date and a Done button">
<img src="docs/widget-medium.png" width="342" alt="Medium widget: the board button, 1 task with its quadrant and date, and a Done button">
<img src="docs/widget-small.png" width="162" alt="Small widget: the board name, 1 task, its date and a check button">

(Made-up tasks, drawn by the widget checker, not taken on an iPhone.)

## What it shows

- **Large:** four tiles with the count of each quadrant. Tap a tile to see its tasks, each with its date and a Done button. Tap a task's title for its full text, its date and when it was added. The board button opens a picker with your boards and "All".
- **Medium:** all quadrants in one list, urgent first, with the board button and page arrows.
- **Small:** one task at a time, with a check to tick it off. It shows the board that you picked last on a larger widget.
- **Lock Screen:** the number of urgent tasks and the first one.

Tasks that are weeks late go to the end of a list. A task whose start is the same as another one on its board gets no Done button, because the tick could hit the wrong line.

## What you need

- A Claude plan that has widgets (Pro, Max or Ultra), and an iPhone or iPad with iOS 26.4 or later and the newest Claude app.
- Your boards in Claude through a connector (an MCP server that you add in Claude's settings). The widget calls 2 tools on it:

| Tool | Input | What it gives back |
|---|---|---|
| `todo_boards` | none | All boards as JSON, see below. It should be marked read-only (`readOnlyHint`). If not, the widget only loads when you tap it. |
| `complete_todo` | `board`, `match` | Ticks off the 1 open task of that board whose text contains `match` (the first 60 characters of the task). If more than one task matches, it should tick off nothing. |

`todo_boards` sends this, as JSON or as JSON text in `{"result": "..."}`:

```json
{
  "boards": [
    {"key": "work", "title": "Work", "buckets": {
      "urgent": ["Tue 15 Dec: Send the release mail (added 14 Dec 2026)"],
      "important": [], "followup": [], "low": [], "unsorted": []
    }}
  ]
}
```

Each task is the text of its board line, without the `- [ ]`. A date at the start (`Tue 15 Dec:` or `Mon 18 Jan 2027:`) becomes its due date, and `(added ...)` becomes the added date. `unsorted` tasks go under Low.

The markdown boards of the Mac app (see [Markdown task lists](../README.md#markdown-task-lists-instead-of-tasksjson)) fit this shape. A small MCP server that reads those files can give the widget the same tasks as the app.

## Make it your own

1. In `widget.js`, change `BOARDS` to the keys of your own boards, each with a short name. Keep `["all", "All"]` first. Up to 6 boards fit the picker.
2. In `widget.json`, set `connector.name` to the name of your connector exactly as Claude's settings show it.

## Put it on your iPhone

1. Open a new chat in Claude (on the web, the Mac or the phone).
2. Attach `widget.js` and `widget.json`, and ask: "Make this into my iPhone widget."
3. Claude checks the files, may ask to read your boards once to try them, and publishes the widget.
4. Open that chat in the Claude app on your iPhone. Add "Widgets" from Claude to your Home Screen, then choose this widget (touch and hold it, Edit Widget). Tap Allow when it asks for the connector.

It asks for new data about every 30 minutes; iOS decides when. Open the Claude app at least once a week, or the widget stops getting new data.

## Limits

- No timer, alarm or notification: a widget cannot ring.
- No scrolling or typing. Long lists have page arrows.
- In the detail view a task stops after about 420 characters (160 in "All"), and links show as "(link)".
- "All" keeps at most 25 tasks per quadrant, the ones due first. The tiles still count all of them.
- The widget loads only when your connector can be reached.
