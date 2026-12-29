# Checklist

Check off tasks from a native macOS widget that stays on your desktop after you quit the editor. Share an HTML copy of your day with your AI assistant and choose which suggestions to add.

[![Extra Large Mac widget with a project review at 11 AM, flexible tasks and upcoming appointments](design/widget.png)](design/widget.png)

See the [product plan](docs/product-plan.md) for how approvals in chat update the Mac app and desktop widget.

## Installation

**Mac** · [Build Checklist from source](standup/README.md#install-on-mac) with Swift 6 and the macOS SDK on macOS 14 or later. Already installed? [Update Checklist](standup/README.md#updating-the-app) to keep your list and widget in place.

**iPhone or iPad** · [Set up the app and Today widget in Xcode](apple/README.md). You can keep a separate list on the device or [share a private iCloud Drive folder](apple/README.md#use-the-same-list-on-your-mac-and-phone). Let changes sync before editing on another device.

## Get started

1. Open Checklist and choose **Start on this Mac**. Returning users go straight to their list.
2. In the new task field, type `Review the project timeline` and press <kbd>Return</kbd>. If the field is closed, click **+** beside **Plan · ET**.
3. Right-click the desktop, choose **Edit Widgets**, and search for **Checklist**. Add **Large** or **Extra Large**.
4. Quit the editor with <kbd>⌘Q</kbd>. Click the square beside the task on your widget. Reopen Checklist a few seconds later to see the same checkmark.

Widget missing? Open the installed app once, then [check the widget registration](standup/README.md#troubleshooting).

## Plan a task or break

Click **+** in the editor or on the Mac widget. Choose **Task** or **Break**. A task can be flexible, have just a start time, or run from start to end. A break needs both times. Leave its name blank to use **Break**. Times use New York time and end on the same day.

Click a time to change it. Choose **Set time** beside a flexible task to schedule it. On the Mac widget, this opens the editor for that task. A cup marks a break. It has no checkbox and stays on its original day when you start tomorrow.

Update every app that reads your shared file before adding the first break. Older apps can read existing tasks but may reject a list containing breaks.

## Work with your assistant

Open the project folder in Codex or Claude Code on your Mac. Try this prompt with the [agent guide](docs/agents.md) and [sample list](examples/brief.json).

> Follow `docs/agents.md` to turn `examples/brief.json` into an offline HTML checklist in a temporary folder. Give me the file path and tell me which task has a time on the sample day. Leave my saved list alone.

You should see **Review the project timeline** at **11 AM** and **Pick up groceries** with no time set.

### Review suggestions

When you’re ready to share your tasks, ask a local agent to [suggest individual additions](docs/agents.md#suggest-tasks-for-individual-review). In the Mac editor, select the ones you want. If a time is suggested, keep it, pick another available time, or choose **No time**. Click **Add** to save your picks. In the example below, **Add 2** puts the outline review on Saturday and the book pickup on Monday. The grocery run stays a suggestion.

[![Mac editor with two of three suggestions selected, one scheduled and one without a time](docs/ui-tests/suggestions.png)](docs/ui-tests/suggestions.png)

Select **Suggested** on the widget to open the shortlist in the editor. Use **•••** to see a reason or dismiss an idea. The **×** hides the whole section. Restore it from the gear menu with **Show suggestions**.

### Review changes from an agent

For a batch of edits, ask the agent to [submit a proposal](docs/agents.md#propose-changes-for-approval). Press <kbd>⇧⌘P</kbd> in the Mac editor. **Apply changes** saves the whole batch and refreshes the widget. **Later** keeps it pending. **Discard** removes the draft.

With [connected review](docs/agents.md#review-in-chat) enabled, pick suggestions and times in chat, click **Add** and confirm the exact batch on your Mac. Choose **Undo addition** while the saved list still matches. **Refresh** picks up changes from the editor or widget. Answers and read updates stay separate from tasks.

The [offline chat review](portable/inline-review/README.md) still prepares draft replies. Its optional demo saves to a separate sample list.

### Export a stand-up

To open an offline copy of your saved list, run this in Terminal on your Mac.

```sh
cli="$HOME/Applications/Checklist.app/Contents/MacOS/Standup"
out="$(mktemp -d)" &&
  "$cli" --export-html > "$out/standup.html" &&
  open "$out/standup.html"
```

Browser edits disappear on reload. HTML and [JSON exports](docs/agents.md#command-reference) include your task text. Review them before sharing. A remote agent needs a copy you provide.

## A day with the widget

The widget fills up with today’s tasks first, then upcoming dates, then yesterday. If today’s tasks need another page, click **+N more**. Click a title to open it in the editor or **+** beside a date to add a task for that day.

Checklist uses New York time to group tasks by day. On Monday, for example, click **Start Monday** in the editor. For each unfinished task, choose **Carry forward**, **Later** (tomorrow), **Done** or **Keep in past**. Check the list and click **Start day**. You can undo this until the next edit, reload or quit.

### Browse a day on Mac

Use **‹** and **›** beside **Today** to move one day at a time. Click the date or calendar to choose a day. Click the year to type a distant year, then pick a month and day. Dots mark days with scheduled tasks or saved activity. **Today** returns to the current day.

Use the arrows at the ends of the date strip to browse a week at a time. The open list stays in place. Drag a task by its handle onto a date to move it there. For example, drop Monday’s task on Thursday. A timed task keeps its time range and an untimed task lands in **Flexible**. Checkpoints travel with the task. Choose **Undo** to move it back. Linked calendar events stay on their original dates.

Choose a future day to add or edit its tasks. Select **Show other dates** to see the full list, including undated tasks. On an earlier day, drag an unfinished **Scheduled** task to the saved day or a later date. Completed and moved entries are read-only.

**Completed** shows tasks checked off on this Mac that day. **Moved forward** shows where unfinished tasks went. **Scheduled** uses dates from the current list, so you can still find older tasks even when the day you checked them off is unknown. Hover over a completion to see when it was recorded.

Daily history starts with this version. It stays on this Mac for the selected list, even if you delete a completed task. Edits made elsewhere can change the schedule but do not create a local completion record. See [local storage](standup/README.md#daily-history) for backups and removal.

### Add checkpoints

Choose **••• → Add checkpoint**, or drag a task onto another until the parent highlights. Checking the last open step completes the parent. Reopening a step reopens the parent. Click the chevron to tuck the steps away on both the Mac and its widget.

<details>
<summary>Move steps with the mouse or keyboard</summary>

Drag to an indented line to reorder steps, a highlighted task to switch parents, or a full-width line to make a step its own task. Press <kbd>Esc</kbd> to cancel. With the drag handle focused, use <kbd>→</kbd> to nest under the previous task, <kbd>↑</kbd> or <kbd>↓</kbd> to move a step, and <kbd>←</kbd> to promote it.

A checkpoint inherits its parent’s date and keeps its own time and calendar link. Nesting goes one level deep. Checking or clearing the parent changes every step.

</details>

### Calendar events

Choose **••• → Date and time**, paste a Google Calendar event link, and click **Set**. Click the calendar icon on the right to open the event. The time on the left edits the checklist entry. Use the event page URL, since a Meet link won’t work. Checklist doesn’t poll Calendar or book meetings. **Check event** means the saved task differs from the event details supplied by your assistant.

Manual times use Eastern time. For events with exact timestamps, choose **Event times → Device time** in the gear menu. A pasted link alone provides no timestamps. Keep [exports with event links](portable/README.md#transfer-todays-list) private.

### Choose a layout

Each day shows tasks and breaks in start-time order, even after you check them off. Items with the same start time keep their manual order. Checkpoints stay with their parent.

**Timeline** shows a single column with untimed tasks at the end under **Flexible**. Drag between tasks at different times to review a proposed time, then click **Set** or **Cancel**.

**Grouped** adds Morning, Afternoon, Evening and Flexible headings. New editors and agent HTML copies start grouped. Switch using **Layout** in the gear menu on Mac or **List options** on iPhone and iPad. The Mac widget starts in Timeline and follows your saved layout choice. Changes in an HTML copy last until reload.

For a routine, choose **••• → Mark as habit** in the editor or end the title with `#habit`. This adds a repeat symbol and a purple time label. It does not create recurring tasks. Linked events keep their calendar button.

### Appearance

Open the gear menu and choose **Theme**. **System** follows your Mac. [Compare Graphite, Midnight and Daylight](docs/ui-tests/README.md#widget-themes).

## Where tasks live

Checklist works without an account. By default, your Mac saves `standup.json` in Application Support. Press <kbd>⌘,</kbd> and choose **Reveal in Finder** to find the active file. Choosing a folder doesn’t grant an agent access.

- **Move list** switches to a verified copy and leaves the old file in place. **Open list** switches without merging.
- **Checklist → Change History** lets you restore the entire list to just before a recent edit. The Mac keeps up to 30 changes per list selection. For a missing folder, see [locating a list or restoring a recovery copy](standup/README.md#changing-folders).
- **Using a Git repository?** Checklist stores tasks in `.checklist/standup.json` at the repository root and asks before adding a local exclusion. Keep a backup outside the checkout. A forced add can publish ignored files, and cleaning them can erase your tasks.

Update all devices before sharing a list with checkpoints or calendar links. Older clients may be unable to open it.

## Web, Android and MCP

🌐 [Web](portable/README.md#web) and [Android](portable/README.md#android) use file transfers. Export a list from your Mac and bring changes back as a proposal for review. The [local MCP adapter](portable/README.md#local-agents) gives an agent read access by default. You can enable proposal tools separately.

## Working on Checklist

📷 [Browse the app and widget screenshots](docs/ui-tests/README.md)

🛠 [Find the code for a feature](standup/README.md#files-and-ownership) · [Check the saved-list rules](standup/README.md#saved-list-rules) · [Run the tests](standup/README.md#build-and-test)
