# MultiSelectionIndicator

A warning light for multiple selections. The script runs in the background, with no window, and lights up its own toolbar button whenever two or more media items are selected. With zero or one item the button is off.

A toolbar button cannot display a number: in REAPER it has a fixed icon or text and only an on/off state. If you want to see the actual count, use [SelectedItemsCounter](../SelectedItemsCounter/) as well.

## Installation

1. Follow the general steps in the [main README](../README.md#installation) to copy `MultiSelectionIndicator.lua` into the `Scripts` folder and load it in the action list.
2. Add it to a toolbar (step 4 of the general instructions). A short text label such as `MULTI` works well: choose **Edit** in the Customize toolbar window.
3. Start it automatically when REAPER opens, with `__startup.lua` (step 6 of the general instructions). Otherwise you have to run it from the action list every time you open REAPER.

To check that it works, run it once from the action list and select two items: the button lights up.

## Settings

Open the script in a text editor and change the value at the top:

```lua
local THRESHOLD = 2 -- number of selected items from which the button lights up
```

## Notes

- The button is a light, not a switch: don't click it. Clicking a running background script makes REAPER ask whether to terminate it. If you do stop it, the light goes off until you run the script again.
- The script checks the selection continuously but updates the toolbar only when the state changes, so it doesn't add any noticeable load.
