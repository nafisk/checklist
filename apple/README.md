# Checklist for iPhone and iPad

Open [Checklist.xcodeproj](Checklist.xcodeproj) in Xcode. Select the Checklist scheme and an iOS 17 or later simulator. For a personal device, set your signing team on both targets. Use a unique CHECKLIST_PREFIX for the app and Today extension, then register their matching App Group (`group.<prefix>`). There is no server to configure.

## Use the same list on your Mac and phone

1. On the Mac, back up your list. In Checklist settings choose **Move list**. Pick an empty, private folder in iCloud Drive. Wait for the file to upload.
2. On iPhone or iPad choose **List options → Open iCloud Drive folder** and select that folder. The app opens the existing `standup.json`. It keeps your previous on-device list separate.
3. Pull to refresh or bring Checklist to the foreground. On Mac, bring the editor forward to read incoming changes. Only work on one device at a time and wait for iCloud to finish before switching. If you see a conflict, preserve both copies before resolving it in Files or Finder.
4. Add Checklist from the Home Screen widget gallery. Use the Shortcuts app to find **Add to Checklist**. Long lists continue in the app.

This uses iCloud Drive file sync. It needs a downloaded file and access to its folder. An unavailable file never starts an empty replacement. A widget or Shortcut that cannot access a folder needs the app to reopen it. Changes outside the Mac app do not create Mac history entries. Keep independent backups.

If the cache is unreadable, explicitly select the shared folder again or restore an existing on-device copy. Checklist preserves the damaged cache before recovery and never invents a missing backup.

Choose **Task** for flexible, start-only or timed work. Choose **Break** for a start and end without a checkbox. A blank break name defaults to **Break**. The **Add to Checklist** shortcut also accepts start and end times and a **Break** switch. Update the Mac and mobile apps before sharing lists with breaks.

For a standalone list, skip the folder picker. Day labels use New York time for compatibility. Review a previous nonempty day on the Mac before adding to a shared list.

## Appearance and calendar

In **List options**, choose **Grouped** for Morning, Afternoon, Evening and Flexible, or **Timeline** for one chronological list. Tap **Set time** to give a flexible task a start and optional end. On the widget, this opens the app. Tap the progress count to fold or expand a task’s checkpoints in the app.

Choose a theme in **List options**. The app and Today widget read the preference from the same App Group. Choose **Events in device time** for linked events that have a known start timestamp. The day boundary stays in New York. Tap the calendar icon on the right to open Calendar. Small widgets leave that action to the app.

## Verify

Run `sh apple/verify.sh` for data tests and a simulator build. Set `SIMULATOR_ID` to the UDID of a disposable simulator to run the UI test. The UI test creates one fictional task and verifies persistence across relaunch.

Shared-folder access belongs to the app. The widget displays a cached copy and opens Checklist to apply a shared-file checkbox action. Stale actions fail if the file has changed. On-device checkboxes work in place. The Add shortcut carries unfinished tasks into a new local day. Shared lists keep Mac day review. The Mac widget reflects phone changes after the editor refreshes or the CLI runs `--refresh-widget`.

See the [UI test gallery](../docs/ui-tests/README.md#run-the-tests) for screenshot commands and examples.
