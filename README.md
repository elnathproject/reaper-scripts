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

### 6. Optional: start a script automatically when REAPER opens

Some scripts run in the background and do their job only while they are running: MultiSelectionIndicator and SelectedItemsCounter. If you don't start them automatically, you have to run them from the action list every time you open REAPER.

REAPER has a built-in way to do this. Every time it opens, it looks in the `Scripts` folder for a file named exactly **`__startup.lua`** and runs it. You only need to put in that file one line for each script you want to start.

#### Step A. Copy the script's command ID

1. Open **Actions › Show action list…**.
2. Type part of the script name in the **Filter** box, for example `MultiSelection`.
3. **Right-click** the script and choose **Copy selected action command ID**.

The ID is now in the clipboard. It is a long code that starts with `_RS`, for example `_RS7f3a9c…`. REAPER computes it from the script's file name and folder, so it stays the same as long as you don't rename or move the file.

#### Step B. Prepare the line to add

This is the line, with a placeholder in place of the ID:

```lua
reaper.Main_OnCommand(reaper.NamedCommandLookup("_RSxxxxxxxxxxxxxxxx"), 0)
```

Replace `_RSxxxxxxxxxxxxxxxx` with the ID you copied, keeping the quotes. Nothing else in the line changes. If the copied ID doesn't start with an underscore, add one in front of `RS`.

To start two scripts, write two lines, one per ID:

```lua
reaper.Main_OnCommand(reaper.NamedCommandLookup("_RS1111111111111111"), 0)
reaper.Main_OnCommand(reaper.NamedCommandLookup("_RS2222222222222222"), 0)
```

#### Step C. Put the line in `__startup.lua`

First check whether the file already exists: choose **Options › Show REAPER resource path in explorer/finder…** and open the `Scripts` folder.

- **If `__startup.lua` is already there**, open it with a text editor and add your line at the end, on a new line. Don't delete the lines already in it: other scripts or extensions may have put them there.
- **If it isn't there**, create it as described below for your system.

The file must be **plain text**, named exactly `__startup.lua`: two underscores at the start, the word `startup`, the extension `.lua`, nothing else.

**macOS, with TextEdit**

1. Open **TextEdit** and create a new document.
2. Choose **Format › Make Plain Text** (Shift+Cmd+T). Don't skip this: by default TextEdit saves rich text (RTF), which REAPER can't read.
3. Paste your line.
4. Choose **File › Save**, go to the `Scripts` folder, type the name `__startup.lua` and save. If TextEdit asks which extension to use, choose **Use .lua**. If the save dialog shows the option "If no extension is provided, use .txt", untick it.
5. In Finder, select the file and choose **File › Get Info**: under **Name & Extension** the name must be `__startup.lua`, not `__startup.lua.txt` or `__startup.lua.rtf`.

**macOS, with Terminal (alternative)**

This command adds the line at the end of `__startup.lua` and creates the file if it doesn't exist. Replace the ID before pressing Return:

```sh
printf '\nreaper.Main_OnCommand(reaper.NamedCommandLookup("_RSxxxxxxxxxxxxxxxx"), 0)\n' >> ~/Library/Application\ Support/REAPER/Scripts/__startup.lua
```

It uses `>>`, which appends: run it once per script and it never erases what the file already contains. The `\n` at the start puts the line on a new line even if the file doesn't end with one; an empty line in the file is harmless.

**Windows, with Notepad**

1. Open **Notepad** and paste your line.
2. Choose **File › Save as**, go to the `Scripts` folder, set **Save as type** to **All files (\*.\*)** and type the name `__startup.lua`. With the default type, Notepad saves `__startup.lua.txt`.
3. In File Explorer, turn on **View › File name extensions** to check that the name is `__startup.lua`.

**Linux**

Create `~/.config/REAPER/Scripts/__startup.lua` with any text editor (gedit, Kate, nano…) and paste your line.

#### Step D. Check that it works

1. Quit REAPER and open it again.
2. Test the script. For MultiSelectionIndicator, select two items: the toolbar button lights up. For SelectedItemsCounter, the counter window appears.

If nothing happens, check in this order:

- **The file name.** It must be `__startup.lua`, with two underscores and no hidden `.txt` or `.rtf` extension.
- **The folder.** The file must be directly in `Scripts`, not in a subfolder.
- **The ID.** It must match the one in the action list exactly, quotes included. Copy it again and compare.
- **The file content.** Open it: if you see formatting codes such as `{\rtf1`, the file was saved as rich text. Recreate it as plain text.
- **The script file.** If you renamed or moved the `.lua` file after loading it, its ID changed: load it again (step 3), copy the new ID and update the line.

## A related setting: trimming several items at once

Dragging the edge of a selected item moves the edges of **all** selected items: that is REAPER's default ("Move edge (relative edge edit)"). To trim only the item under the mouse, hold the modifier key while dragging ("Move edge ignoring selection/grouping"): **Cmd** on macOS, **Ctrl** on Windows and Linux. To make this the default:

1. Open the preferences (Cmd+, on macOS, from the **REAPER** menu; Ctrl+P on Windows and Linux, from the **Options** menu) and go to **Editing Behavior › Mouse Modifiers**.
2. Choose the context **Media item edge**, **left drag**.
3. Double-click the **Default** row (or right-click it) and choose **Move edge ignoring selection/grouping**.
4. Assign the previous behaviour, **Move edge (relative edge edit)**, to the row of the modifier key (Cmd on macOS, Ctrl on Windows and Linux), so that the two actions swap places and you still have it when you need it.
5. Click **OK**.

From then on, a plain drag on an item edge trims only that item; modifier + drag moves the edges of all selected items, as before. The new default also ignores item grouping: grouped items no longer follow the edge you drag unless you hold the modifier key.

## Compatibility

Developed on REAPER for macOS. The scripts use only REAPER's built-in API, with no extensions (SWS and js_ReaScriptAPI are not needed), so they should also work on Windows and Linux; they have not been tested there.

## License

Copyright (C) 2026 Elnath Project

These scripts are free software: you can redistribute them and/or modify them under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](LICENSE).
