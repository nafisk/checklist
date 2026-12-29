# Checklist on other devices

These clients use files. They never need your Apple account. A base contains private tasks and IDs. Use a trusted transfer method, leave the files out of Git and delete them when done.

## Transfer today’s list

Use Checklist 2.7 or later on your Mac before importing proposals from these clients. Their checkboxes use the completion-only operation so dates stay intact. Start the current day in Checklist on your Mac. Export a fresh base in Terminal.

```sh
cli="$HOME/Applications/Checklist.app/Contents/MacOS/Standup"
folder="$(mktemp -d)"
"$cli" --proposal-base > "$folder/checklist-base.json" && open "$folder"
```

To include calendar links, replace `--proposal-base` with `--calendar-base`. This opt-in export includes private Google Calendar URLs and timing details. Transfer it only to a trusted device. Use the link on the right to open Calendar. The checkbox still toggles the task.

Open the file in the web or Android app. Check off tasks, add to Today, or use **Set time** for a flexible task, then save a proposal. Scheduling and checking the same item produces one combined edit for review. On the Mac run these commands with the downloaded file.

```sh
draft="$HOME/Downloads/checklist-proposal.json"
"$cli" --check-proposal < "$draft" && "$cli" --propose < "$draft"
```

Open Checklist and press **⇧⌘P**. Edits take effect only after approval. If the date or source changed, export a fresh base and reconcile your edits.

## Web

Open [web/index.html](web/index.html) in a current browser. Files stay in memory and closing the tab clears them. Save your edits first. For installation and offline app caching, serve the contents of `web/` from a trusted HTTPS origin and use your browser’s Install or Add to Home Screen command. The service worker caches only static app assets. No deployment is included.

At midnight in New York the browser stops accepting changes. **Save snapshot** keeps your Today rows in a file for manual recovery. It leaves out event links. Open a fresh base to continue. Save and apply the first batch before making more than 250 changes.

## Android

Android 10 or later. With JDK 17+, Android SDK 34 and Build Tools 34.0.0 installed, run `sh build.sh /absolute/new/output-folder` inside [android](android). Set ANDROID_HOME if your SDK lives outside ~/Library/Android/sdk. This produces a local debug APK and a disposable signing key. Keep the output outside the checkout. Use a test device. Rebuilding with a new key requires uninstalling the old app, which removes its local data.

Add the Checklist widget from your launcher. Tap a checkbox to toggle a task or the heading for the full list. **Open Mac base** replaces this device’s Today list after confirmation. **Save file** exports changes as a proposal. Without an import, it saves a standalone task snapshot.

## Local agents

Use an MCP client’s stdio settings with command `/usr/bin/python3` and arguments `-IB` and the absolute path of [mcp/checklist.py](mcp/checklist.py). Run on the Mac with Checklist installed. The default tools read display rows and pending status. Only enable this for an agent allowed to see your tasks. Tool results may enter the agent’s context.

For a custom installation, set `CHECKLIST_CLI` to the absolute path of the trusted Standup executable. The adapter maps CLI errors to fixed messages without forwarding private paths. Exit codes 2 through 7 mean invalid input, stale base, pending review, rollover required, missing configuration and busy storage, respectively.

Append `--allow-review` to enable the [interactive review](../docs/agents.md#review-in-chat) in an MCP Apps host. It reads the active list. Changes require a separate confirmation on the Mac. This flag works independently of proposal submission.

Append `--allow-proposals` for validation and submission. The adapter keeps the real IDs and digest on the Mac. Use the returned draft identifier and task aliases for the current session. Reading another base replaces those aliases. Follow the [proposal contract](../docs/agents.md#propose-changes-for-approval). There is no approve or delete tool. The adapter runs no network listener.

Run `node test.js` from this directory with Node 18+ and Python 3 to check the browser model and MCP tool boundaries using fictional data.

The Android app treats expired Mac copies as read-only. **Save file** then exports a snapshot for manual recovery. Do not submit that snapshot as a proposal. The widget refreshes its display on the next system update.

Additional checks from this folder:

```sh
python3 -B test_mcp.py
out="$(mktemp -d)"
swiftc -swift-version 6 -warnings-as-errors WebTests.swift -o "$out/browser-tests"
"$out/browser-tests"
```

The last two commands need a Mac. They test the local page in WebKit without hosting it.

For a full round trip, run `python3 -B exchange_test.py /path/to/cli-fixture` using the test executable produced by `standup/verify.sh`. Use only that fixture. To verify the widget handler and proposal export, run `sh android/test.sh emulator-5554` with the serial of a disposable Android emulator. It installs a dedicated QA package and removes it on exit.

See the [UI test gallery](../docs/ui-tests/README.md#run-the-tests) for screenshot commands and examples.
