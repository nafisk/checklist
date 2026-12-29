# Checklist product plan

**Keep the Mac app, desktop widget and existing assistant conversation. Improve one everyday interaction at a time, starting with approving a suggestion in chat.** No trial, scorecard or daily check-in is required. Use feedback from ordinary use to choose the next improvement.

Checklist helps you keep promises when your day changes. The assistant can prepare the next step and remember who owes a reply. You decide what goes on the list. You can still plan and finish a day with the assistant offline.

## What a good day looks like

| What you say | What the assistant does |
| --- | --- |
| Plan my day | Read the saved list and permitted sources. Pick up to three priorities, protect meetings and breaks, and prepare useful work such as a reply draft. |
| My day changed | Show what conflicts, what can move and what would slip. Propose only the affected changes. Leave manual edits intact. |
| I did my part | Keep the finished step checked. Record who owes the next action and when to check back in the conversation. Keep that date separate from the deadline. |
| Close the day | Surface open promises, ask about ambiguous carryovers and leave completed work on its original date. |

For example, you send a draft on Monday and need approval by Friday. Check off “Send draft.” At Wednesday’s review, the assistant checks for a response using the sources you allowed. If there’s no reply, it offers a follow-up draft. If it can’t check, it asks. A checkmark never sends a message or moves a meeting.

## One saved plan, three ways to use it

**Mac app.** Plan the day, move tasks between dates, manage checkpoints, review proposals and undo mistakes. Keep one schedule with Timeline and Grouped views. Align times and drag handles on the left, indent only child checkboxes and titles, and keep calendar links on the right. Flexible work gets **Set time**. Breaks reserve time without a checkbox.

**Desktop widget.** Show today first, future dates next and yesterday if space remains. Keep quick checks and collapsible steps available after quitting the editor. Open the relevant task or date for deeper edits. Keep settings in the app.

**Assistant conversation.** Start with the [agent guide](agents.md) and a sample day. Show a compact grouped schedule, optional suggestions with reasons, decisions needing an answer and dismissible updates. The agent decides what to suggest and offers times only when availability is known. Only accepted items become commitments. Follow-ups depend on a scheduled review or the next conversation. The widget cannot run the assistant.

## What works today

The [Mac app](../README.md#installation) owns the private JSON list. A local agent can [stage suggestions](agents.md#suggest-tasks-for-individual-review) or [submit a proposal](agents.md#propose-changes-for-approval). You can already select suggestions, adjust times and approve them in the editor. The [HTML review](../portable/inline-review/README.md) prepares replies. Reloading clears browser edits. The interactive demo saves sample data only.

The [connected review](agents.md#review-in-chat) adds persistent changes in an MCP Apps host. A Mac confirmation protects each write. If you can reach the same T3 conversation from a phone, use it to request changes or review a draft. Keep the Mac editor available whenever chat can only prepare a draft.

## How review should work

### 1. Approve one suggestion in chat

Start with a flexible task. Show its title and date, let the user click **Add** in chat and confirm the change on the Mac. Use the Mac app’s existing save rules. Keep the sample demo isolated.

Show **Saved** only after reading the task back from the active list. A second tap must never duplicate it. If someone edited the list, switched lists or started a new day, show what changed and ask for a fresh review. Cancellation leaves the list untouched. Offer **Undo** without overwriting later edits.

### 2. Approve several suggestions and adjust times

Select any subset, choose an offered time or **No time**, then review the exact changes under **Add 2** or the matching count. Recheck slot expiry and overlaps against the saved schedule before committing the batch. If a slot is no longer valid, keep the selections and ask for a new time. Leave unselected ideas alone.

Keep **Needs your decision** separate. Submit only answered questions. Dismissing a debrief hides the update and leaves related decisions open. Sending a message or changing a calendar event always needs its own authorization.

### 3. Keep chat, the editor and the widget in agreement

After a save or undo, refresh the conversation from the saved list and request a widget refresh. If the connection drops after confirmation, read the list again before offering a retry. Distinguish a verified save from a widget still catching up.

Test the round trip in both directions. Add two suggestions in chat, check one on the widget with the editor closed, then reopen the editor and refresh the chat. Both should show the same two tasks and the latest checkmark. An older chat draft must leave that checkmark intact.

## Outside this roadmap

Leave the existing mobile prototypes in place. No native mobile work, paid Apple membership, new hosting, Google Tasks migration or embedded AI model is needed for these changes.
