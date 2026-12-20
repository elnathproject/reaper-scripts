# MultiSelectionIndicator

A warning light for multiple selections. The script runs in the background, with no window, and lights up its own toolbar button whenever two or more media items are selected. With zero or one item the button is off.

A toolbar button cannot display a number: in REAPER it has a fixed icon or text and only an on/off state. If you want to see the actual count, use [SelectedItemsCounter](../SelectedItemsCounter/) as well.

## Installation

1. Follow the general steps in the [main README](../README.md#installation) to copy `MultiSelectionIndicator.lua` into the `Scripts` folder and load it in the action list.
2. Add it to a toolbar (step 4 of the general instructions). A short text label such as `MULTI` works well: choose **Edit** in the Customize toolbar window.
3. **Make it start automatically when REAPER opens.** This step matters: the light works only while the script is running, and REAPER doesn't restart scripts by itself. In short:
   1. In the action list, right-click `Script: MultiSelectionIndicator.lua` and choose **Copy selected action command ID**.
   2. In REAPER's `Scripts` folder, open the plain text file `__startup.lua`, or create it if it doesn't exist.
   3. Add this line at the end, replacing the placeholder with the ID you copied:

      ```lua
      reaper.Main_OnCommand(reaper.NamedCommandLookup("_RSxxxxxxxxxxxxxxxx"), 0)
      ```

   4. Restart REAPER.

   Step 6 of the [general instructions](../README.md#6-optional-start-a-script-automatically-when-reaper-opens) explains each of these steps in detail, with how to create a plain text file on macOS, Windows and Linux, and what to check if the script doesn't start.

To check that it works, run it once from the action list and select two items: the button lights up.

## Settings

Open the script in a text editor and change the value at the top:

```lua
local THRESHOLD = 2 -- number of selected items from which the button lights up
```

## Notes

- The button is a light, not a switch: don't click it. Clicking a running background script makes REAPER ask whether to terminate it. If you do stop it, the light goes off until you run the script again.
- The script checks the selection continuously but updates the toolbar only when the state changes, so it doesn't add any noticeable load.
