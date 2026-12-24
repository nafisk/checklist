# Google Tasks on iPhone

**Proposed first release.** Checklist would show one Google Tasks list on iPhone and in its widget. The same widget can appear on a Mac through Continuity. The existing app still uses local data or iCloud Drive. Nothing here connects an account or changes existing lists.

## One task, several views

- Google Tasks owns saved tasks. A user picks an existing list or explicitly creates one. “Checklist” is a suggested name.
- The personal agent uses [Google's Tasks MCP server](google-tasks-agent.md). Suggestions and approval stay in the user's chat. The agent writes only confirmed work it has permission to manage.
- The iPhone app calls the [Tasks REST API](https://developers.google.com/workspace/tasks/reference/rest) directly. An App Group holds a local copy for the widget. Each account and list gets its own cache and pending edits.
- [Google Calendar shows dated tasks](https://support.google.com/calendar/answer/9901136?hl=en&co=GENIE.Platform%3DiOS) when Tasks is visible for the same account. A scheduled task needs one write. Creating a second event would introduce duplicate reminders and conflicting edits. Calendar events, invitations and free/busy access are outside this release.
- One [interactive iPhone widget](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities) serves both screens. Mac interactions travel to the phone. [Continuity requires](https://support.apple.com/en-us/108996) the same Apple Account and a nearby iPhone or the same Wi-Fi network. No separate Mac sign-in.

**Example.** An agent adds “Return the books” for next Friday. Google Calendar displays it on Friday. The user moves the task to Saturday in Calendar. On refresh, Checklist displays it once on Saturday. The user checks it on the desktop. The iPhone sends the completion to Tasks. The next agent review sees it as done.

## Implementation order

### 1. Prove the Google round trip

- [ ] Use a disposable list with fictional tasks. Select the same account and list separately in each client. Google issues different [task IDs](https://developers.google.com/workspace/tasks/reference/mcp/tools_list/list_tasks) and [list IDs](https://developers.google.com/workspace/tasks/reference/mcp/tools_list/list_task_lists) for REST and MCP. Never pass IDs between interfaces or join by title.
- [ ] Create a date-only task and a timed task via MCP. Check the date in REST and Google Calendar. Reschedule in Calendar, complete via a REST status-only patch, then reopen via MCP. Check that the scheduled time survives in Google. Include two identically named tasks.
- [ ] Test a nested task, parent completion and reopening. Record Google's actual behavior before promising automatic parent completion. Verify a deadline without a scheduled date separately.
- [ ] Verify that hiding Tasks in Calendar hides the display without deleting the task. Confirm the workflow works with no Calendar API permission.

**Pass when** the same tasks survive all edits without duplicates, dropped times or silent changes to other fields. If a REST edit loses a time, keep that operation read-only and open Google Tasks for it until resolved.

### 2. Build a read-only iPhone pilot

- [ ] Register an iOS OAuth client for the app's bundle ID. Follow [Google's iOS authorization flow](https://developers.google.com/identity/sign-in/ios/additional-scopes). Start with Tasks read access. Handle denied permission and revocation. Store credentials in Keychain. Never embed a web client secret.
- [ ] Choose a list, fetch all pages, and display dated tasks, unscheduled tasks and subtasks. Keep the date portion of REST `due` as a civil date. Converting midnight UTC to local time can move the task to yesterday.
- [ ] Adapt [MobileStore](../apple/MobileStore.swift) to read an account-specific cache. Reuse the existing App Group. Add SQLite only if the cache needs it. Keep the old local and iCloud data intact and separate. Make import an explicit future action.
- [ ] Implement the date picker with separate Scheduled and Completed queries. For [tasks.list](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks/list), use `dueMin` and `dueMax` for scheduled dates. Use `completedMin`, `completedMax`, `showCompleted=true` and `showHidden=true` for completion dates. Read every page, compute local midnight boundaries with a calendar, and filter results to the requested day. Test daylight saving transitions.

**Pass when** account switching and sign-out clear the old widget contents, a stale response cannot repopulate them, and an offline launch shows the last successful refresh. A reopened, moved or deleted task may no longer match an earlier query. Do not present these results as an immutable activity log.

### 3. Make checkbox edits reliable

- [ ] Request [Tasks write access](https://developers.google.com/workspace/tasks/auth) when enabling edits. Explain that the grant covers all task lists even though the app uses only the chosen one. Keep timed scheduling in Google or the agent. Use the REST [task fields](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks) for date-only work.
- [ ] Record the desired status, account, list, task ID and known version locally before sending. Reconcile with the current server value before retrying. Send only changed fields. Keep unsent edits visible and stop on conflicts. Never replay a pending edit under another account.
- [ ] Refresh on launch, foreground, pull-to-refresh and after edits. Use `updatedMin` with overlap, include hidden completions and deletions, deduplicate by REST ID, advance the cursor after every page succeeds, and periodically reconcile the full list. Avoid constant polling.
- [ ] Test competing agent and phone edits, offline toggles, timeouts after successful writes, deleted rows, permission changes, quota errors and sign-out with pending work. Do not silently discard a pending edit.

**Pass when** a retry cannot invert a checkbox twice, overwrite a manual reschedule or recreate a deleted task.

### 4. Verify the widget on real devices

- [ ] Adapt [widget intents](../apple/Intents.swift) to use the same cache and pending edits. Test how far a widget action can sync with the app closed. Request timeline reloads after changes and show pending or stale state. [WidgetKit controls refresh timing](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date).
- [ ] On a signed iPhone and a paired Mac without the native Mac app, test completion, reopening, a disconnected phone, sign-out, and recovery. Check available sizes, layout, and what tapping the widget body opens. Measure how long a change made by an agent takes to appear with the app closed.

**Pass when** a desktop check reaches Google exactly once or visibly remains pending, and the UI never claims a stale result is current. Keep the existing desktop app available until this passes.

### 5. Prepare for other users

- [ ] Review Google's consent and verification requirements before public distribution. Test with a second account. Document disconnect, deletion, privacy and support.
- [ ] Keep the app on Google's no-cost Standard Tier. Monitor the project, set conservative request budgets, back off on throttling and keep cached data available. Measure requests per active user before expanding. Do not enable paid capacity automatically.
- [ ] Document an optional [Google Tasks export](https://support.google.com/tasks/answer/10017961?hl=en). Keep exports private and independent of the live account. Calendar and the widget are views of the same data. An export made after deletion cannot recover deleted tasks.

## Cost and ownership

Google hosts the tasks. Each user controls their data through Google sign-in. The distributed app normally shares one developer project's quota. A separate OAuth login does not give each user another project's allowance. Developers building from source can register their own project and iOS client. A personal agent can use its own Google project or its host's connector.

Google publishes a [50,000-query daily REST courtesy limit and separate MCP quotas](https://developers.google.com/workspace/tasks/limits). The Standard Tier MCP allowance is 5,000 requests per project per product per day. Check the project's actual quotas and [Google's rollout dates](https://developers.google.com/workspace/guides/quota-usage-tiers) before release. A hundred people averaging 20 single-page REST reads a day would use 2,000 queries before edits, retries or extra pages.

This plan requires no Checklist server, Cloudflare deployment, separate account system or hosted suggestion store. New network access, authentication code and dependencies are separate implementation decisions.
