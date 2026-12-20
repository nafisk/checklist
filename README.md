# Stand-up Checklist

A macOS desktop widget for yesterday’s progress, today’s tasks and what’s coming up. Check off a task on the desktop, click **+** to add one, or click a title to open the editor.

![Stand-up Checklist in dark mode with work, errands and appointments](design/widget.png)

## Get started

You need macOS 14 or later, Swift 6 and the macOS SDK. The build uses Apple frameworks and signs the app locally.

```sh
git clone https://github.com/nafisk/stand-up-checklist.git
cd stand-up-checklist
mkdir -p "$HOME/Applications"
sh standup/build.sh "$HOME/Applications/Stand-up Checklist.app"
open "$HOME/Applications/Stand-up Checklist.app"
```

On first launch, press **⌘N**, type a task and press **Return**. Right-click your wallpaper, choose **Edit Widgets** and search for **Stand-up Checklist**. Add **Large** or **Extra Large**. You can quit the editor with **⌘Q** and keep using the widget.

Already installed? See [updating the app](standup/README.md#updating-the-app).

## A day with the widget

- **Today comes first.** The widget fits nine rows. With eight tasks today, there’s room for one from yesterday. With nine, the other headings show how many tasks are hidden. Click a title for the full list.
- **Plans change.** Drag a task to move it. Click the calendar to set a date or time. The widget highlights your next appointment. A change can take a few seconds to appear.
- **You decide what carries over.** When the day changes in New York, open **Review day** and choose what to carry forward, defer, finish or leave in the past. You can undo the rollover until the next edit, reload or quit.

## Where tasks live

The app saves your list in a private JSON file on your Mac. The widget reads a separate snapshot. There’s no account or sync service.

See the [developer guide](standup/README.md) for file locations, tests and troubleshooting.
