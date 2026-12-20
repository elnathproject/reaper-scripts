# SelectedItemsCounter

A small window that shows how many media items are selected. The background is grey with zero or one item and turns red from two items up. The text scales with the height of the window, so the counter can be reduced to a thin strip.

The window can be docked anywhere in REAPER's dockers. Script windows have no docking command of their own, so the counter provides one: **right-click** it to open a menu listing the existing dockers (with their number and position: bottom, left, top, right, floating) plus **Floating window**. The current position is ticked. The counter remembers where it was and reopens there.

## Installation

1. Follow the general steps in the [main README](../README.md#installation) to copy `SelectedItemsCounter.lua` into the `Scripts` folder and load it in the action list.
2. Run it. On first run it opens in docker 1, usually at the bottom of the main window.
3. Right-click the counter to move it to another docker or make it a floating window.
4. Optionally add it to a toolbar (step 4 of the general instructions): the button opens the counter and stays lit while the counter is open. Or start it automatically when REAPER opens, with `__startup.lua`: see [step 6 of the general instructions](../README.md#6-optional-start-a-script-automatically-when-reaper-opens).

## Placing the counter

- **Next to other docked windows.** A docker with several windows shows them as tabs, one at a time. To see the counter side by side with another docked window (for example the Mixer), drag the counter's tab onto the left or right edge of that window: REAPER splits the docker. If the counter becomes a tab instead, try again, releasing closer to the edge. Then drag the divider to give the counter only the room it needs.
- **Next to the transport.** In its default position the transport is part of the main window and doesn't accept other windows beside it. The counter can sit next to the transport only if the transport is docked too (right-click the transport › **Dock transport in Docker**) and the docker is split as described above.
- **Thin strip.** Reduce the docker's height to a minimum: the text shrinks with it.

## Settings

Open the script in a text editor and change the value at the top:

```lua
local THRESHOLD = 2 -- the counter turns red from this number of items
```

## Notes

- The counter redraws only when the number of selected items or the window size changes.
- The docking position is saved with REAPER's extended state (section `ElnathProject_SelectedItemsCounter`), so it survives restarts.
