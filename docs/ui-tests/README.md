# UI test screenshots

These are captures from passing tests with fictional tasks. Open any image at full size. The tests check task state in code. These images are for visual review.

## Tasks and breaks

The iPhone 18 Pro simulator test adds a 15-minute break and checks that the one open task still counts as **0 of 1 done**. The Mac widget test places a break before a timed task. Only the task has a checkbox and can receive the next appointment highlight.

| iPhone after adding a break | Mac widget |
|---|---|
| <img src="iphone-05-break.png" width="255" alt="An open task and a 15-minute break"> | ![Break and task with start and end times](breaks.png) |

## iPhone and iPad

On iPhone 18 Pro and 13-inch iPad Pro simulators, the test adds **Review project notes**, uses **Set time** to move it out of Flexible, completes it, terminates Checklist, then launches it again. The checkmark should still be there. The test switches to Midnight before relaunch and checks that the theme and the checkmark both persist. After reopening the task, it switches back to System and checks that the original light or dark appearance returns.

| Added | Completed | After relaunch | Reopened |
|---|---|---|---|
| ![iPhone task added](iphone-01-added.png) | ![iPhone task checked](iphone-02-completed.png) | ![iPhone task still checked](iphone-03-after-relaunch.png) | ![iPhone task reopened](iphone-04-reopened.png) |
| ![iPad task added](ipad-01-added.png) | ![iPad task checked](ipad-02-completed.png) | ![iPad task still checked](ipad-03-after-relaunch.png) | ![iPad task reopened](ipad-04-reopened.png) |

## Mac

The picker test opens the calendar, jumps to February 29, 2008, and crosses a year boundary with the day arrows. It checks that **Today** returns to the same tasks and revision. The saved day shows nested tasks and two moves recorded in the test archive.

| Choose a date | Browse a saved day |
|---|---|
| ![Calendar open in the Mac editor](calendar.png) | ![Completed tasks and new dates for moved tasks](past-day.png) |

The test captures the native dialogs before it simulates approval and restoration. The duplicate titles test that each row gets a different ID.

| Review a proposal | Preview a restore |
|---|---|
| ![Review dialog with two proposed tasks](review.png) | ![Restore dialog with a summary of changes](restore.png) |

## Android and web

On an Android 14 emulator, the test delivers the same widget action twice, then opens the app and checks that the task is still complete. This tests the handler and the app, leaving launcher placement for a manual check. WebKit loads the local page, checks one task, adds another task and a break, then verifies the proposal. The angle brackets around `<b>Example</b>` should appear as typed.

| Android app | Offline web page |
|---|---|
| <img src="android.png" width="255" alt="Checked Android task after duplicate widget action"> | ![One completed task and a new task in WebKit](web.png) |

## Run the tests

From the repository root, use a fresh output directory. Keep result bundles, logs and personal screenshots out of Git.

```sh
out="$(mktemp -d)"
sh standup/verify.sh "$out/mac"
(cd portable && swiftc -swift-version 6 -warnings-as-errors WebTests.swift -o "$out/web-test" && "$out/web-test" "$out/web.png")
```

For each disposable iPhone or iPad simulator, choose its UDID from `xcrun simctl list devices`. Use a different bundle name for each run. In Xcode, open the test report and expand the attachments, or export the PNGs and check their names in `manifest.json`.

```sh
SIMULATOR_ID="<UDID>" RESULT_BUNDLE="$out/phone.xcresult" sh apple/verify.sh
xcrun xcresulttool export attachments --path "$out/phone.xcresult" --output-path "$out/phone" --filter '*.png'
```

For Android, start a disposable emulator and use its serial. The [Android build requirements](../../portable/README.md#android) apply.

```sh
sh portable/android/test.sh emulator-5554 "$out/android.png"
```

Review images before sharing. Publish only the named captures from synthetic runs. The tests never update this gallery automatically. Physical devices, Home Screen placement and iCloud sync need separate checks.

## Suggested tasks on Mac

The WebKit test checks that each idea has just one checkbox, hides and restores the section using the gear, then selects two ideas, clears the second time, and captures this frame before approval. It verifies that the list stays unchanged until approval, saves both open tasks on their own dates, dismisses a third idea and reverses the batch.

![Suggested tasks in the Mac editor](suggestions.png)

The widget uses the same fictional tasks. **Suggested · 3** counts recommendations available to review. **Add 2** in the editor reflects the two currently selected. The editor expands the review controls below the flexible tasks.

![Widget with the same tasks and a link to review three suggestions](paired.png)

## Timeline and Grouped

Both layouts use one column. Choose **View → Layout** in the Mac app or use the gear. The test changes the layout from the app menu, checks the widget snapshot and verifies that the task file stays byte-for-byte identical.

![Extra Large widget in one column](single.png)

![Grouped widget with morning, afternoon and evening headings](grouped.png)

## Checkpoints

The widget shows a dash for a partially completed task, two indented steps and a link to review suggestions. The tests verify page and time group boundaries, and check that clicking a title distinguishes two steps with identical names. In WebKit, the tests drag one task onto another, reorder steps, transfer a step to a different parent, undo the move and promote a checkpoint back to a task. They also verify that nesting preserves the time and calendar link. The tests check sibling taps, repeated taps, automatic parent completion, reopening, bulk toggling, editing, undo and export without IDs.

The widget test checks the left edge of both time badges at 1× and 2×. The editor test compares grip and time positions at two widths, then checks that timed and untimed checkpoints share the same checkbox column.

| Large | Extra Large |
|---|---|
| ![The parent title wraps while the time stays in its column](checkpoints-small.png) | ![Aligned time ranges with two indented checkboxes under a scheduled task](checkpoints.png) |

### Collapsing a parent and reading a long appointment

The Large widget shows a collapsed task with one of two steps complete. The first range crosses noon. The second stays within the afternoon. The tests verify that collapsing leaves the saved list untouched, that a hidden step still follows its parent’s checkbox, and that wrapping a title never costs a visible Today row.

![Collapsed parent and two long tasks with calendar ranges](collapsed.png)

## Daily sections

Each day has one divider above its heading. This single-column example fits twelve rows into a height that gives each row a fractional position. The tests sample the rendered pixels across every heading at both 1× and 2× to catch missing or doubled lines.

![Monday through Thursday with one divider above every heading](weekdays.png)

The inline preview uses a fictional Monday. The test drags an open task from Sunday to Monday, then undoes the move. It also pages the date strip, drags a flexible task from December 28 to December 31, and checks that a timed task keeps its calendar link and checkpoints. Each suggestion keeps its explanation and suggested time together. The **+** beside **Plan · ET** opens the task and break form for the selected date. The test rejects an end before the start, adds a break, edits its end and adds a timed task.

![Inline checklist with bulleted suggestions and separate dates](inline.png)

The Extra Large desktop widget has 24 tasks for today in this example. The first page fits 11 tasks and the Flexible heading. Click **+13 more** to advance. The layout tests follow every page and check that each task appears exactly once.

![Extra Large widget with timed tasks above Flexible and a page control](wide-today.png)

## Widget themes

These renders use the Mac widget's SwiftUI view with the same fictional list, date and clock. System picks Graphite in dark mode and Daylight in light mode.

**Graphite**

![Graphite widget](../../design/widget.png)

**Midnight**

![Midnight widget](midnight.png)

**Daylight**

![Daylight widget](daylight.png)
