# Maintaining Checklist

## Install on Mac

Use macOS 14 or later with Git, Swift 6 and the macOS SDK. The build uses Apple frameworks and signs the app locally. If you already have Checklist or Stand-up Checklist, follow [Updating the app](#updating-the-app) instead.

For a first install, open Terminal in the folder where you keep projects and run the following commands.

```sh
git clone https://github.com/nafisk/checklist.git &&
  cd checklist &&
  mkdir -p "$HOME/Applications" &&
  sh standup/build.sh "$HOME/Applications/Checklist.app" &&
  open "$HOME/Applications/Checklist.app"
```

If you already cloned the repository, start with the `mkdir` command from the repository root. If the build says `Destination exists`, it stopped before replacing the installed app. Follow the [update steps](#updating-the-app).

On first launch, choose **Start on this Mac** or **Choose a folder…**. If Checklist finds an existing list, it opens that list. [Add a task and put the widget on your desktop](../README.md#get-started).

Run the remaining commands from the repository root.

## Build and test

```sh
work="$(mktemp -d)" &&
  out="$work/checklist" &&
  sh standup/verify.sh "$out" &&
  open "$out/wide.png"
```

The output folder contains a signed local build, a test log and eighteen widget previews. The tests use fictional tasks in a temporary directory. They cover first launch, stale saves, rollover, duplicate clicks, editing and overflow in both widget sizes.

For changes across clients, use [verify.sh](../verify.sh) at the repository root. These commands also run the generator drift check, browser model tests and local MCP tests. They need Python 3 and Node 18 or later.

| Command | Additional coverage |
| --- | --- |
| `sh verify.sh` | Quick checks only |
| `sh verify.sh mac` | Everything above, the offline WebKit page and a web and MCP proposal round trip |
| `sh verify.sh apple` | Shared Swift tests and iOS build. Set `SIMULATOR_ID` to run the simulator UI tests |
| `sh verify.sh android emulator-5554` | Install, test and remove a QA package on a disposable emulator |

## Updating the app

Upgrading from Stand-up Checklist? Move the old app outside Applications first. Both names use the same bundle identifiers. Keep only one app registered. Update CLI shortcuts to `~/Applications/Checklist.app/Contents/MacOS/Standup`. The executable, URL scheme, stored files and widget identity stay the same.

1. Run the tests above. If you change the HTML, rebuild the app to bundle the updated template.
2. Wait for **Saving…** to disappear and resolve any save errors before you quit the editor. If **Review changes** appears, resolve the conflict first.
3. Move the existing app out of `~/Applications` and keep a backup. Move the verified `Checklist.app` into its place and open it once. Leave the data folder alone.
4. Quit the editor and check that the widget still refreshes.

```sh
app="$HOME/Applications/Checklist.app/Contents/MacOS/Standup"
"$app" --widget-status
"$app" --refresh-widget
```

The first command counts configured widgets. The second rebuilds the snapshot and asks WidgetKit to refresh it.

If the widget still shows an older layout, check which executable is loaded. A previous version can keep running after the bundle has been replaced.

```sh
pluginkit -m -A -D -v -i local.nafis.organizer.standup.widget
lsof -c OrganizerWidget -a -d txt | grep '/MacOS/OrganizerWidget$'
```

If the executable points to a backup, quit that OrganizerWidget process in Activity Monitor. Run the refresh command again and check that the new process points inside the installed app.

## Rendering a stand-up

[Brief.swift](Brief.swift) takes the saved list or a proposed set of display rows and fills the JSON block in the bundled HTML template. It leaves out IDs and revision metadata when exporting, and escapes embedded markup in task titles. See the [agent guide](../docs/agents.md) for commands and examples.

## Files and ownership

| File | What it does |
| --- | --- |
| [ChecklistStore.swift](ChecklistStore.swift) | Resolves storage, verifies moves and checks revisions before saving |
| [StorageUI.swift](StorageUI.swift) | Handles first launch, Settings and recovery |
| [Repository.swift](Repository.swift) | Locates the nearest repository and checks its index and ignore rules |
| [SharedList.swift](../apple/SharedList.swift) | Saved JSON, validation, New York dates, clocks and calendar links for Mac and iOS |
| [main.swift](main.swift) | Mac startup, window lifecycle and the WebKit message handler |
| [CLI.swift](CLI.swift) | Command routing, bounded input and exit codes |
| [WidgetSync.swift](WidgetSync.swift) | Publishes snapshots and checks widget actions against the latest row |
| [Proposals.swift](Proposals.swift) and [ReviewUI.swift](ReviewUI.swift) | Validate changes and show the native review before approval |
| [InlineReview.swift](InlineReview.swift) | Confirm chat selections, verify saves and refresh the widget |
| [Suggestions.swift](Suggestions.swift) and [History.swift](History.swift) | Manage suggested tasks and preserve earlier versions |
| [day-browser.js](day-browser.js) and [DayHistory.swift](DayHistory.swift) | Browse dates in the Mac editor and record daily activity |
| [Brief.swift](Brief.swift) | Produces display-only HTML and JSON |
| [MobileStore.swift](../apple/MobileStore.swift) | App Group cache, iCloud folder access and recovery |
| [Portable clients](../portable/README.md) | Browser, Android and the local MCP adapter |
| [sources.sh](sources.sh) | Compiler inputs for the app, widget and isolated fixtures |
| [standup.html](../assets/standup.html) | Draws the editor and handles task interactions |
| [InlineTests.swift](InlineTests.swift) | Checks the agent preview in WebKit and captures a fictional list |
| [Design.swift](widget/Design.swift) | Lays out the widget and selects visible tasks |
| [Snapshot.swift](widget/Snapshot.swift) | Defines the snapshot format and sample tasks |
| [OrganizerWidget.swift](widget/OrganizerWidget.swift) | Schedules WidgetKit refreshes |

The default location is `~/Library/Application Support/Stand-up Checklist/`. Back up **standup.json**. It contains the brief date, a revision, deleted IDs and three ordered groups. Each task has a title, completion flag, day, time and stable ID. The revision detects conflicts. The separate local history records when a change was saved. That timestamp does not prove when a task happened.

The app detects older lists in `Nafis Organizer/standup.json` under Application Support. If both default and legacy files exist without a saved selection, the user chooses one. Keep the existing bundle identifiers and link scheme so installed widgets keep working.

**collapsed-<list UUID>.json** in Application Support stores the IDs of collapsed parents for this Mac. The editor and widget share this preference. The task document, history and exported briefs keep all checkpoints.

**widget.json** is a disposable snapshot. The sandboxed extension reads only that file at the original Application Support path, even after a move. When you click a checkbox, the app checks the link against the current task before saving. Repeated clicks on an old snapshot are ignored. Title links use the same random row reference to focus the corresponding editor row. Stale links open the editor without selecting a different row. The widget receives just a count of visible suggestions. The editor keeps their titles, explanations and proposed times private.

## Saved-list rules

Use `SharedList.read` to validate a saved list. Keep the original bytes until the save succeeds. A re-encoded list with identical tasks can still have a different digest. A writer must match the selection, original bytes and revision.

The saved file keeps three groups in order (Earlier, Today and Upcoming). The Mac and HTML timelines show a selected date. **Show other dates** reveals the remaining sections. Viewing a date never advances the saved day. The widget fills today first, then future dates, then past tasks. The widget keeps its current page for each size in the disposable snapshot. Changing the saved day, list, Today count or layout resets those pages. The arrows on the date strip shift the visible dates by a week without changing the open list. Dropping a task or break on a date moves it immediately and keeps the time range. Undo restores the original date and position. Moving a top-level task between dated sections still opens the calendar for confirmation. Checkpoints move directly to the receiving parent’s date and can be moved back with Undo. Setting a date changes the schedule. Checking a row changes only completion. New dates are YYYY-MM-DD in New York time, or empty for an unscheduled row. Resolve legacy weekdays against the saved date and section before carrying a task across days. A missing date in Upcoming stays unscheduled.

A saved task starts with `[title, done, day, time, id]`. A break uses `[title, false, day, time, id, [], "break"]`. It needs a same-day range and never counts toward completion or carries forward. A task named “Break” stays a task. Display exports omit the ID in both formats.

Tasks with checkpoints append a sixth field, an array of `{id, title, done}` objects with an optional `time` string. Checkpoint IDs are unique across the list. A checkpoint inherits its parent’s day and moves with it. Dropping a task onto a parent preserves its ID, time and calendar link. With at least one checkpoint, the parent is complete exactly when every step is checked. This also applies when reading older lists. Changing parent completion sets every step, while a title or schedule edit preserves partial progress. Removing the last step keeps the current parent state. Widget snapshots flatten expanded rows so each checkbox has its own tap target. A collapsed parent carries the completed and total step counts. Only visible rows count toward Today’s page size.

Keep private IDs and calendar URLs out of display exports. Unknown top-level keys cause a read error so a future field cannot disappear on save. A broken optional event is skipped without hiding its task.

Change [tokens.json](../design/tokens.json) or [clock.js](../portable/web/clock.js) at the source, then run `python3 design/generate.py`. Commit the generated files. Add shared examples to [contracts.json](../design/contracts.json) when changing clock labels or calendar link rules.

## Troubleshooting

**The widget is missing.** Launch the installed app once. Check that the extension appears at a single installed path with `pluginkit -mAv -i local.nafis.organizer.standup.widget`. Keep the `_NSExtensionMain` linker flag in [build.sh](build.sh) so the gallery can load the extension.

**The widget is stale.** Run the refresh command above and check the latest timeline result.

```sh
/usr/bin/log show --last 2m --style compact --predicate 'process == "chronod" AND category == "timeline.store" AND eventMessage CONTAINS "local.nafis.organizer.standup.widget" AND eventMessage CONTAINS "on local reload"'
```

If the log reports a bundle version mismatch after an update, look for an OrganizerWidget process that predates the update. Quit that old extension in Activity Monitor and refresh again.

## Storage contract

The editor, widget links and CLI resolve the same selection. Application Support holds a private `location.json` (file URL and selection ID), `writer.lock` and `widget.json`. The CLI reads the current selection on every invocation. If a selected list disappears, exports fail. Rendering input from stdin still works.

The host checks the selection, revision and original bytes under a lock before replacing a list. The lock coordinates Checklist processes only. Use the CLI for reads and the editor for changes. Another program writing JSON directly could bypass these checks.

Switching lists rotates the selection ID. Even an identical copy gets new widget links. Moving copies the original to Recovery under Application Support, verifies the destination and updates the selection last. The previous file remains in place. Recovery copies capture the time of the move and do not track later edits.


## Changing folders

Open **Settings** with **⌘,**. Finish pending edits and conflict reviews first. A folder inside a Git worktree resolves to its nearest root. Checklist requires an untracked, ignored `.checklist/` there. It checks the index and effective ignore rules on open and before saving. With permission, it can append `/.checklist/` to the local exclude file shared by linked worktrees. It never stages or commits your data. If Git is missing or cannot confirm protection, choose a regular folder.

If the volume is offline, reconnect it and reopen Checklist. **Locate** lets you select the folder again. **Restore** lets you choose a recovery copy and an empty destination. Use **Manage recovery copies** to reveal old copies in Finder and remove any you no longer need. For a stale widget after switching, press **⌘R** in the editor.


## Proposals and history

[Proposals.swift](Proposals.swift) checks the version, selection, revision, exact saved bytes, New York day and task IDs. It accepts explicit additions and replacements. [ReviewUI.swift](ReviewUI.swift) displays plain text in a native confirmation dialog. The save path checks the pending bytes and base again under the writer lock. A changed list, stale day or switched selection invalidates approval.

[History.swift](History.swift) saves the prior list, time, source label and changes before replacing the active file. Restoring advances the revision and creates a new history entry. The history is local and bounded. It is not a synchronized backup or an authenticated audit log.

Application Support holds private task text in `Pending/` and `History/`, separated by selection ID. Moving or reopening a different list creates a new selection. Old history and drafts stay in the former selection’s folder. The widget can read neither directory. Exports omit both.

[Connected review](../docs/agents.md#review-in-chat) keeps question answers and update visibility in a separate `Review-<selection>.json` file under Application Support. It stores prompt hashes, answers and read markers. Only the current Eastern day is displayed. A new day's first response replaces the previous day's records. These records stay on the Mac. The latest chat addition can be undone only while its saved content matches the digest in history.

## Shared display settings

Edit [the design tokens](../design/tokens.json) and run `python3 design/generate.py` from the repository root. Commit the generated Swift, Java and CSS. The generator also embeds the browser clock helper in the standalone HTML. The Mac test script runs `python3 design/generate.py --check`.

Appearance is stored separately in `appearance.json`. The Mac editor stores the **Show suggestions** choice here so hiding the section leaves the recommendations untouched. The editor and both Mac widget sizes use one column. New editors default to **Grouped**. The Mac widget and older column settings start in **Timeline**. HTML briefs start grouped independently of saved preferences. Use the gear or **View → Layout** to choose **Grouped** for headings at midnight, noon and 5 PM Eastern. The renderer sorts by the parent’s start time with stable ties. HTML calendar labels can include a device time zone, so the display projection includes the Eastern minute for affected rows without exporting private IDs. Changing layout leaves task revisions untouched. Optional event records live in `standup.json` under `events`, keyed by stable task ID. A list without that field is still valid. Update all clients before sharing a calendar-linked file. History, local widget snapshots and backups may include private links. When reading a list, Checklist ignores invalid event records and orphaned references. Valid tasks remain available. The next task save drops those invalid references.


## Daily history

The Mac saves completion times, task text, checkpoints and moves under `~/Library/Application Support/Stand-up Checklist/Days/<selection ID>/YYYY-MM/YYYY-MM-DD.json`. Day boundaries use New York time. Checking a late task counts on the day you checked it. Unchecking it the same day removes the completion. The time beside a task is its scheduled time.

These files stay separate from the 30 recovery versions in Change History. They have no automatic expiry. Include the Days folder in private Mac backups if you want to keep it. To clear this history, quit Checklist and move the relevant selection folder out of Days. This leaves the live list and recovery versions intact. Choosing a new list location starts a separate archive. Widgets, HTML exports and synced list files do not include the archive.
