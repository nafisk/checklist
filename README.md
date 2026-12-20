# Checklist

Keep one task list for yourself and the agents you choose. Check off tasks in a native macOS desktop widget, open the editor to plan your day, or export a standalone HTML checklist or JSON for an agent.

The goal is to use the same list across devices. Today the app runs on macOS. Browser exports are portable snapshots. Mobile widgets and cross-device sync are planned.

![Checklist in dark mode with work, errands and appointments](design/widget.png)

## Get started

You need macOS 14 or later, Swift 6 and the macOS SDK. The build uses Apple frameworks and signs the app locally.

```sh
git clone https://github.com/nafisk/checklist.git
cd checklist
mkdir -p "$HOME/Applications"
sh standup/build.sh "$HOME/Applications/Checklist.app"
open "$HOME/Applications/Checklist.app"
```

On first launch, press **⌘N**, type a task and press **Return**. Right-click your wallpaper, choose **Edit Widgets** and search for **Checklist**. Add **Large** or **Extra Large**. You can quit the editor with **⌘Q** and keep using the widget.

Already installed? See [updating the app](standup/README.md#updating-the-app).

## Export a stand-up

Run this after saving a few tasks. It opens an offline HTML copy of the full list, including rows hidden on the widget.

```sh
cli="$HOME/Applications/Checklist.app/Contents/MacOS/Standup"
out="$(mktemp -d)"
"$cli" --export-html > "$out/standup.html" && open "$out/standup.html"
```

Edits in the browser last until you refresh. Use the app to save changes. The [agent guide](docs/agents.md) includes prompts for Codex and Claude Code, example JSON, and a way to preview a proposed plan without modifying your list.

## A day with the widget

Click a square to complete a task, **+** to add one or a task title to open the editor.

- **Today comes first.** The widget fits nine rows. With eight tasks today, there’s room for one from yesterday. With nine, the other headings show how many tasks are hidden. Click a title for the full list.
- **Plans change.** Drag a task to move it. Click the calendar to set a date or time. The widget highlights your next appointment. A change can take a few seconds to appear.
- **You decide what carries over.** When the day changes in New York, open **Review day** and choose what to carry forward, defer, finish or leave in the past. You can undo the rollover until the next edit, reload or quit.

## Where tasks live

The app saves the current list in a private JSON file on your Mac. Run `"$cli" --data-path` to locate it. Back up this file if you want to restore the list later. The widget reads a separate snapshot, and HTML exports are independent copies. There’s no account, cloud sync or built-in history.

See the [developer guide](standup/README.md) for file locations, tests and troubleshooting.
