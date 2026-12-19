# reaper-scripts

Lua ReaScripts for [REAPER](https://www.reaper.fm/) by Elnath Project. Each script lives in its own folder with its own README.

## Scripts

| Script | What it does |
|---|---|
| [DeleteItemsWithConfirmation](DeleteItemsWithConfirmation/) | Deletes the selected items, but asks for confirmation when more than one is selected. Meant to replace the Delete key. |
| [MultiSelectionIndicator](MultiSelectionIndicator/) | Lights up its toolbar button whenever two or more items are selected. |
| [SelectedItemsCounter](SelectedItemsCounter/) | A small dockable window showing how many items are selected; it turns red from two items up. |
| [CreateDuckedReverbBus](CreateDuckedReverbBus/) | Creates a reverb bus with ducking from the selected tracks: the reverb is pushed down when the sources play loud and opens up in the quiet passages. |
| [SpectralAlign](SpectralAlign/) | Aligns the selected items to a reference item chosen from a menu, when they contain the same event (for example a field recorder, the camera audio and a lavalier), by comparing their spectrograms, then refines each offset to the sample on the waveform. Detects inverted polarity and clock drift and offers to correct them; items with nothing in common with the reference are skipped. |

The first three scripts address one problem: REAPER doesn't show how many items are selected, and it doesn't warn you before deleting or trimming several of them at once. On a small laptop screen it is easy to think one item is selected when there are more, and to delete or trim all of them. The three scripts work independently: install one, two or all three.

## Installation

The steps below apply to every script in this repository. Each script's README adds what is specific to it.

### 1. Download the script

Open the script's folder on GitHub, click the `.lua` file, then the download button ("Download raw file"). Alternatively, download the whole repository with **Code › Download ZIP** and unzip it.

### 2. Put it in REAPER's Scripts folder

In REAPER, choose **Options › Show REAPER resource path in explorer/finder…**. Open the `Scripts` folder there (create it if it doesn't exist) and copy the `.lua` file into it.

The resource folder is usually:

- macOS: `~/Library/Application Support/REAPER/` (the Library folder is hidden in Finder: use **Go › Go to Folder…** and paste the path)
- Windows: `%APPDATA%\REAPER\`
- Linux: `~/.config/REAPER/`

Keeping scripts in `Scripts` is a convention, not a requirement: REAPER can load a script from any folder, but if you move the file afterwards, the action stops working.

### 3. Load it as an action

1. Open **Actions › Show action list…**.
2. Click **New action… › Load ReaScript…** and choose the `.lua` file.
3. The script now appears in the action list as `Script: <name>.lua`. To run it, select it and click **Run**, or double-click it.

### 4. Optional: add it to a toolbar

1. Right-click an empty part of a toolbar and choose **Customize toolbar…**.
2. Pick the toolbar in the drop-down menu at the top (for example "Main toolbar").
3. In the "Customized toolbar" list, select the entry after which the new button should go.
4. Click **Add…** (bottom left), type part of the script name in the filter, select the script and confirm.
5. With the new entry selected, click **Edit** to choose an icon or a text label.
6. Click **OK**.

### 5. Optional: assign a keyboard shortcut

In the action list, select the script and click **Add…** under "Shortcuts for selected action", then press the key. If the key is already used, REAPER asks whether to replace the existing assignment.

### 6. Optional: start a script when REAPER opens

Scripts that run in the background (MultiSelectionIndicator, SelectedItemsCounter) can start automatically:

1. In the action list, right-click the script and choose **Copy selected action command ID**. The ID looks like `_RS` followed by a long string of characters.
2. In the `Scripts` folder, create a plain text file named `__startup.lua` (two underscores), or open it if it already exists.
3. Add one line per script, pasting the ID between the quotes:

   ```lua
   reaper.Main_OnCommand(reaper.NamedCommandLookup("_RSxxxxxxxxxxxxxxxx"), 0)
   ```

4. Restart REAPER. It runs `__startup.lua` every time it opens.

## A related setting: trimming several items at once

Dragging the edge of a selected item moves the edges of **all** selected items: that is REAPER's default ("Move edge (relative edge edit)"). To trim only the item under the mouse, hold Ctrl while dragging ("Move edge ignoring selection/grouping"). To make this the default:

1. Open **Preferences › Editing Behavior › Mouse Modifiers**.
2. Choose the context **Media item edge**, **left drag**.
3. Set **Default action** to **Move edge ignoring selection/grouping**, and assign the previous behaviour to a modifier key so you still have it when you need it.

## Compatibility

Developed on REAPER for macOS. The scripts use only REAPER's built-in API, with no extensions (SWS and js_ReaScriptAPI are not needed), so they should also work on Windows and Linux; they have not been tested there.

## License

Copyright (C) 2026 Elnath Project

These scripts are free software: you can redistribute them and/or modify them under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](LICENSE).
