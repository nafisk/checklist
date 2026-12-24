# Checklist on iPhone

**Proposed release.** A person with an iPhone and a Google account should be able to manage a whole week without an AI account. The same interactive widget should work on their Home Screen and Mac desktop. A personal agent can help with the same list from a separate chat.

The current app uses local data or iCloud Drive. The Google connection and the interface below are planned. Keep the installed Mac app and existing lists intact during the pilot. New native Mac and Android work is paused.

## What belongs where

| Surface | Everyday actions |
| --- | --- |
| iPhone app | Choose a list, create and edit tasks, change dates, manage subtasks and order, complete, reopen, delete and browse prior days. |
| iPhone and Mac widgets | Read today's tasks and upcoming days, check or reopen a task, see whether an edit is pending. Open the phone app for full editing. |
| Google Tasks | Store the authoritative tasks for each signed-in user. |
| Google Calendar | Show and reschedule dated tasks through the built-in Tasks layer. Write a task once. Avoid creating duplicate calendar events. |
| Optional personal agent | Manage confirmed work under the user's instructions. Offer suggestions and collect approval in chat. Keep undecided suggestions out of Google and Checklist. |

**First milestone.** Add “Return the books” for Friday in Checklist. See it once in [Google Calendar](https://support.google.com/calendar/answer/9901136?hl=en&co=GENIE.Platform%3DiOS). Move it to Saturday there. Refresh Checklist and check it off from the widget. Reopen it on the phone. Do this without ever connecting an agent.

## Build in this order

### 0. Check the risky assumptions first

- [ ] Test with fictional date-only, timed, recurring, deadline-only and nested tasks. Confirm that a minimal REST status patch preserves times and recurrence in Google. Check whether a stale version precondition is enforced, whether date filters miss deadlines and how a parent behaves when all steps are checked. Record failures before enabling edits.
- [ ] In parallel, open the [agent guide](google-tasks-agent.md) from fresh T3 Code and Codex Cloud chats. Check actual tool availability, Google consent and callback support. A missing connector blocks only that host's agent setup.

**Pass when** the team knows which edits are safe to offer. Use Google Tasks for unsupported operations. No agent integration is needed to start building the phone app.

### 1. Get one real task through the whole loop

- [ ] Use a disposable Google Tasks list and fictional data. Register the bundle ID and iOS OAuth client in one developer Google Cloud project, enable Tasks and configure consent. Test [direct iOS access](https://developers.google.com/identity/sign-in/ios/additional-scopes). Review public verification requirements early.
- [ ] Start with account selection, list selection or explicit creation, add for a date, refresh, complete and reopen. Explain that [write access](https://developers.google.com/workspace/tasks/auth) covers all lists even though Checklist uses one. Keep credentials in Keychain.
- [ ] Use the existing [App Group](../apple/MobileStore.swift) with a separate Google cache and pending queue. Keep Google credentials out of the task file. Test the [checkbox intent](../apple/Intents.swift) with the phone locked and unlocked, after restart and after OAuth expiry. Verify Keychain access from the process handling the tap. Test the first milestone on a signed iPhone. Prove a Mac desktop check with the native Mac app absent before investing in layout polish. Check Extra Large availability and measure both tap latency and remote refresh delay with the app closed.
- [ ] Repeat the safety checks from phase 0 through the iPhone UI. Test date changes separately. Disable any operation that risks losing information and use the task’s `webViewLink` to open Google Tasks.

**Pass when** the first milestone works, the desktop action reaches the correct task, and the app never creates a duplicate event. No Calendar API access, personal agent or Checklist server is required.

### 2. Finish the standalone iPhone app

- [ ] Add title and notes editing, date changes, separate deadlines, unscheduled tasks, ordering, subtasks, nesting, deletion with confirmation and undo where safe. Test parent completion and reopening against Google before implementing automatic propagation. Keep the existing themes.
- [ ] Add day arrows, Today and a year picker. Keep the calendar date in REST `due` intact across time zones. For [tasks.list](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks/list), query scheduled dates with `dueMin` and `dueMax`. Query completions with `completedMin`, `completedMax`, `showCompleted=true` and `showHidden=true`. Read every page and filter by calendar-day boundaries including daylight saving changes.
- [ ] Include deadline-only tasks even when a scheduled-date query leaves them out. Test duplicate titles, manual rescheduling and check-offs from Google. History shows what still matches the requested day. Moving, reopening or deleting a task can change earlier results.

**Scope limit.** The [Tasks REST API](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks) exposes scheduled dates but omits scheduled times. Google's [agent tool](https://developers.google.com/workspace/tasks/reference/mcp/tools_list/create_task) supports time and recurrence. Offer Google Tasks for advanced scheduling so these actions never require an agent. Do not promise exact feature parity.

### 3. Make both widgets dependable

- [ ] Prioritize today's tasks, then upcoming days. Read the phone's cache and theme when rendering a timeline. Avoid a Google request on every widget render. [Mac interactions run on iPhone](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities). Check [Continuity requirements](https://support.apple.com/en-us/108996), available sizes and the tap-to-open behavior on real hardware.
- [ ] Record the desired status, account, list, task ID and known version before sending. Recheck the remote value before retrying. Show pending edits and stale data. A retry must never reverse a checkbox, recreate a deleted task or overwrite a manual change.
- [ ] Refresh on foreground, pull-to-refresh and edits. Use `updatedMin` with overlap, include hidden completions and deletions, deduplicate by REST ID and advance the cursor only after every page succeeds. Reconcile periodically. [WidgetKit controls refresh timing](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date).
- [ ] Test offline taps, a disconnected phone, revoked consent, timeouts, quota limits and account switching. Keep pending edits isolated. Clear old widget content on sign-out and reject late responses.

**Pass when** a tap updates Google once or clearly shows that work remains pending. An offline widget must never leak another account's data.

### 4. Add optional agent setup from one link

- [ ] Put **Set up my agent** in Settings. Copy a starter prompt and a public, versioned [setup guide](google-tasks-agent.md). Include no account identifiers, list IDs or credentials. The normal app flow skips this step.
- [ ] Test T3 Code and Codex Cloud separately. Verify that a fresh chat can open the guide, discover the Google Tasks tools, guide the user through consent and identify the intended list. Record which hosts need a separate connector setup or a new chat. Never claim a connection based on the link alone.
- [ ] Test adding one approved suggestion and leaving another in chat. Confirm the task appears once in Calendar and Checklist, then complete on iPhone and verify through the agent. Discover [task IDs](https://developers.google.com/workspace/tasks/reference/mcp/tools_list/list_tasks) and [list IDs](https://developers.google.com/workspace/tasks/reference/mcp/tools_list/list_task_lists) separately in MCP and REST. Never exchange them or reconcile by title alone.

**Pass when** users can disconnect their agent and keep managing every core task action on iPhone.

### 5. Prepare for public use

- [ ] Complete required OAuth verification and privacy disclosures. Test a second account. Document disconnect, account changes and [private exports](https://support.google.com/tasks/answer/10017961?hl=en). Calendar and the widget show the same data. An independent backup requires an export before deletion.
- [ ] Keep the app on the no-cost Standard Tier. Monitor the developer project's [REST and MCP quotas](https://developers.google.com/workspace/tasks/limits), back off on throttling and retain cached data. Measure calls per active user before expanding. Do not automatically enable paid capacity.

## When to revisit a backend

The developer maintains the Google Cloud project, OAuth configuration, consent, verification and quota monitoring. Each user signs in with their own Google account. Their tasks stay in that account. App requests normally share the developer project's quota. Their personal agent uses a separate connection through its host or its own project.

A widget does not require an always-running server. Start with direct API calls and a local cache. Measure agent-to-widget delays with the phone app closed. Consider a hosted service only if a measured requirement warrants it, such as server-driven refresh notifications or an independent activity archive. Even a server cannot guarantee instant WidgetKit refreshes.
