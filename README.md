# Checklist

Keep one task list for yourself and the agents you choose. Check off tasks in a native macOS desktop widget, open the editor to plan your day, or export a standalone HTML checklist or JSON for an agent.

The goal is to use the same list across devices. Build the [iPhone and iPad app](apple/README.md) for a Today widget and Shortcuts. Share a folder through iCloud Drive or keep your lists on each device. Browser exports are portable snapshots.

![Checklist in dark mode with work, errands and appointments](design/widget.png)

[See the UI test screenshots](docs/ui-tests/README.md) for iPhone, iPad, Mac, Android and web.

Planning the iPhone version with Google Tasks? Read the [implementation plan](docs/google-tasks-plan.md) or [connect a personal agent](docs/google-tasks-agent.md) to Google Tasks today. The existing app still uses local files or iCloud Drive.

## Get started

You need macOS 14 or later, Swift 6 and the macOS SDK. The build uses Apple frameworks and signs the app locally.

```sh
git clone https://github.com/nafisk/checklist.git
cd checklist
mkdir -p "$HOME/Applications"
sh standup/build.sh "$HOME/Applications/Checklist.app"
open "$HOME/Applications/Checklist.app"
```

On first launch, choose **Start on this Mac**. Type your first task under Today and press **Return**. Use **⌘N** to add another. Right-click your wallpaper, choose **Edit Widgets** and search for **Checklist**. Add **Large** or **Extra Large**. You can quit the editor with **⌘Q** and keep using the widget.

Already installed? See [updating the app](standup/README.md#updating-the-app).

## Appearance

Choose **System**, **Graphite**, **Midnight** or **Daylight**. System follows light and dark mode. On Mac, open the gear in the bottom-right corner of the editor and choose **Theme**. On iPhone and iPad, open **List options → Theme**. Android and web put the picker above the task list. Preferences stay on each device. Its widget follows the app when the timeline refreshes. macOS and iOS may apply their own tint. The smallest iOS widget keeps room for task titles by hiding times and event links.

[Compare the three widget palettes](docs/ui-tests/README.md#widget-themes).

## Calendar events

In the Mac editor, hover over a task and choose **••• → Date and time**. Pick a date and paste its Google Calendar event link. Click **Set**. The time with an arrow opens the original event. Use the same menu to change the date or remove the link. Only Google Calendar event pages are accepted. Checklist keeps the event identifier and drops extra parameters such as account selectors and RSVP tokens. Treat the identifier as private. An invite, a Meet link or a booking page won't work.

Checklist groups days in New York time. Open the gear and choose **Event times → Device time** to convert events with exact timestamps supplied by an assistant. A pasted link alone has no timestamp. Device time, cancellation updates and availability checks use event details supplied by a trusted calendar-aware assistant. Manual task times and time suggestions stay in ET. **Check event** means the saved task and its calendar source differ. A cancellation leaves your task intact. Checklist does not book meetings or poll Google Calendar.

Update every device before sharing a calendar-linked list. Older clients may not recognize the extra field. Ordinary exports omit the links. For a private transfer to Android or web use [the calendar-enabled base](portable/README.md#transfer-todays-list).

## Export a stand-up

Run this after saving a few tasks. It opens an offline HTML copy of the full list, including rows hidden on the widget.

```sh
cli="$HOME/Applications/Checklist.app/Contents/MacOS/Standup"
out="$(mktemp -d)"
"$cli" --export-html > "$out/standup.html" && open "$out/standup.html"
```

Edits in the browser last until you refresh. Use the app to save changes. The [agent guide](docs/agents.md) includes prompts for Codex and Claude Code, example JSON, and a way to preview a proposed plan without modifying your list.

## Review changes from an agent

Try the [compact review](portable/inline-review/README.md) to pick suggestions, draft answers together and dismiss updates you’ve read. The browser preview keeps changes in memory. The optional MCP demo uses a separate sample list.

An agent on your Mac can [submit a proposal](docs/agents.md#propose-changes-for-approval). Open the editor and press **⇧⌘P** to review it. Apply the changes together, discard them or come back later. Your widget keeps showing the saved list until you approve.

Use **Checklist → Change History** to see recent edits from the editor, the widget and approved proposals. You can restore the whole list to just before a change. Checklist keeps up to 30 changes per list selection on this Mac. Three slots are reserved for recent approvals and restores when available.

## Choose a layout

In the Mac app, choose **View → Layout → Auto**, **One Column** or **Two Columns**. The Extra Large widget follows that choice. One column gives long titles more room. Two columns fit more dates. Large widgets and narrow editor windows always use one column.

## Add checkpoints

In the Mac editor, drag a task onto the middle of another task. Release when the parent lights up. A line between tasks means the drop will reorder them. You can also focus the drag handle and press **→** to nest under the task above.

You can drag a checkpoint again at any time.

| Drop location | Result |
| --- | --- |
| Indented blue line | Insert the checkpoint between steps |
| Highlighted task | Move the checkpoint to that parent |
| Full-width line near the left edge | Turn the checkpoint back into a task |

Press **Esc** to cancel a drag. With the checkpoint handle focused, use **↑** or **↓** to move it. At the ends of a group it moves to the neighboring task. **←** turns it back into a task.

The new checkpoint takes its parent’s date and keeps its own time and calendar link. Choose **Undo** to restore the original task, or **••• → Make a task** to move the checkpoint out on the parent’s date. A task with checkpoints stays at the top level.

To write a new step, choose **••• → Add checkpoint** and press **Return** after typing. Click its title to rename it. Use **••• → Delete checkpoint** to remove it and **Undo delete** to bring it back.

Click the chevron beside a parent in the Mac editor or widget to hide its steps. The collapsed row shows how many are complete. Click the count to expand it. Both views remember the same choice on this Mac. Collapsing a task leaves its date, completion and saved file alone.

Checkpoints sit one level below a task and move with it. A dash in the parent checkbox means some steps are complete. Check the last open step to complete the task. Reopen any step to reopen the task. Clicking the parent checkbox checks or clears all its steps at once. This works in the app and on the widget. Update other Apple clients before using checkpoints in a shared list. Older versions cannot open rows with checkpoints.

## Review suggestions

In the Mac editor, check the suggestions you want and click **Add**. Each **•••** menu lets you see the reason or dismiss one suggestion. The **×** next to **Add** hides the whole section without dismissing anything. Turn **Show suggestions** back on from the gear. When suggestions are visible, click **Suggested** beside Today on the widget to review them in the editor.

## A day with the widget

Click a square to complete a task or **+** to add one. Click a task or checkpoint title to open the editor at that row. Drag there to rearrange the list.

- **Today comes first.** The desktop widget shows today’s tasks, then future dates in order, then yesterday. In **Auto**, Extra Large switches to two columns when needed. **+N more** appears only when today’s tasks and checkpoints need another page. Click it to advance, then **Back to start** to return. Other dates use the remaining space. Open the editor for the full list. The **+** beside a future date starts a task for that date.
- **Plans change.** In the editor, use **••• → Date and time** to reschedule a task. Times include hours and minutes, like **08:00 PM**. Narrow widget columns show **03:15–05:00 PM** or **11:30 AM–12:15 PM**. Titles wrap to a second line where space permits. Click a shortened title to read it in full in the editor. Use the gear to add a task without a date. You’ll find it under **No date**. The widget highlights your next appointment. A change can take a few seconds to appear.
- **You decide what carries over.** When the day changes in New York, open **Review day** and choose what to carry forward, defer, finish or leave in the past. You can undo the rollover until the next edit, reload or quit.

## Where tasks live

Checklist saves one file, `standup.json`. The default is a private folder in Application Support. Existing users keep their list and skip setup. To change locations, open the editor and press **⌘,** for **Settings → Storage**.

- **Move list** copies your current tasks to a new location and switches to it after verifying the copy. Your old file stays where it was. Only the new copy receives edits.
- **Open list** selects an existing checklist. It leaves the two lists separate.
- **Reveal in Finder** shows the active file. You can also run `"$cli" --data-path`.

Choose a regular folder to save directly inside it. Choose a Git checkout, including this one or a private agent repository, to use `.checklist/standup.json` at its root. Checklist shows the full path first. If the folder needs a local Git exclusion, you’ll be asked before it’s added.

**Keep a backup outside the checkout.** Git normally skips ignored files. A forced add can publish them, and cleaning ignored files can delete them. Moving a list makes a recovery copy on this Mac. You can restore it to an empty folder or manage the copies in Settings. It only contains tasks as they were when you moved.

No account is required. Folder access is controlled by your Mac. Choosing a folder doesn’t give an agent access. For Apple devices, explicitly select the same private iCloud Drive folder on each device.

## Working on Checklist

Start with the [code map](standup/README.md#files-and-ownership) and [saved-list rules](standup/README.md#saved-list-rules). Run `sh verify.sh` for the quick checks and `sh verify.sh mac` for a signed test build, widget previews and a full proposal round trip. The [developer guide](standup/README.md) covers device tests and troubleshooting.

## Web, Android and MCP

Use the [portable clients](portable/README.md) to check off tasks in a browser or Android home-screen widget. Export a list on the Mac, transfer the file, then bring a proposal back for review. The optional local MCP adapter supports reading tasks and preparing proposals. You control when changes take effect.
