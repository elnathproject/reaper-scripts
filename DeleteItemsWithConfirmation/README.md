# DeleteItemsWithConfirmation

A safer Delete key. By default REAPER's Delete key runs **Edit: Remove items/tracks/envelope points (depending on focus)**: it deletes whatever is selected in the area that has the focus, with no warning, even when several items are selected. This script runs the same action, but first asks for confirmation when the focus is on media items and two or more are selected.

- Focus on items, 0 or 1 item selected: the native action runs at once, as before.
- Focus on items, 2 or more items selected: a dialog asks "You are about to delete N selected items. Continue?". **Yes** deletes them, **No** leaves everything as it was.
- Focus on tracks or envelopes: the native action runs at once, as before. Tracks, envelope points and razor edits are deleted exactly as with the default Delete key.

The deletion is a normal REAPER edit and can be undone with **Edit › Undo** (Cmd+Z on macOS, Ctrl+Z on Windows and Linux).

## Installation

Follow the general steps in the [main README](../README.md#installation) to copy `DeleteItemsWithConfirmation.lua` into the `Scripts` folder and load it in the action list. Then assign it to the Delete key, so that it replaces the native action:

1. In **Actions › Show action list…**, select `Script: DeleteItemsWithConfirmation.lua`.
2. Under "Shortcuts for selected action", click **Add…** and press the Delete key (on a Mac keyboard, the key labelled ⌫ or "delete").
3. REAPER says that the key is already assigned to another action and asks whether to replace the assignment: confirm.

From now on, the Delete key in the arrange view goes through the script. The native actions remain in the action list and in the menus, where they still delete without asking. To go back, assign the Delete key to "Edit: Remove items/tracks/envelope points (depending on focus)" again.

## Notes

- The focus follows your last click: clicking an item gives the focus to items, clicking a track panel gives it to tracks.
- The script looks up the native action by its command ID (40697) and checks its name when it runs. If a REAPER version ever gives that ID a different name, the script falls back to **Item: Remove items** (40006), which removes selected items only.
- When razor edit areas are present and two or more items are also selected, the dialog appears with the number of selected items, even though the native action may remove the razor areas instead.
- The confirmation threshold is fixed at two items. To change it, edit `n > 1` in the script.
