# SpectralAlign

Aligns audio items that contain the same event, the way the audio sync of DaVinci Resolve or Premiere Pro does: a field recorder and the camera audio, a lavalier, two microphones of the same performance, a backup recorder. The offset can be of any size, from a few samples to several minutes. The script compares the spectrogram of each item with that of a reference item, then refines the result on the waveform to the sample. It also checks the polarity and the clock drift between the recordings.

Tools such as Phase Align work on a few milliseconds at most: they correct the phase between microphones that are already in sync. SpectralAlign is meant for the step before, when the recordings are seconds or minutes apart.

![The SpectralAlign window after Calculate](window.png)

## How to use it

Select **two or more audio items**, on any tracks, and run the script. A window opens with the selected items.

1. **Choose the reference.** The first item is the reference by default; click the **Role** cell of another row to make that item the reference. The reference never moves.
2. **Press Calculate.** The script analyses the items one at a time (progress is shown at the bottom) and fills the table. Nothing is moved yet: the table is a preview.
3. **Check the rows to move.** Items with a clear result are checked; uncertain ones are not, so you decide; skipped ones cannot be checked.
4. **Choose the corrections** with the two checkboxes at the top: polarity and clock drift. The Result column shows what will be done to each row.
5. **Press Apply.** The checked items are moved, with the chosen corrections, in a single undo step.

The window stays open: you can change the selection in REAPER and press **Refresh list**, choose another reference, or calculate again. Escape or the close button closes it. The window remembers its position and size, and the two checkboxes keep their state between sessions.

## The table

| Column | Meaning |
| --- | --- |
| Role | Reference or Align. Click to change the reference. |
| Item | Track number and take name. |
| Position | Current position of the item. |
| Offset | Where the item should start, relative to the start of the reference. |
| Conf. | How clearly the spectrogram match stands out: the best match divided by the second best. Below 1.5 the result is uncertain. |
| Corr. | Waveform correlation (0 to 1) at the offset found, the median of the measurements. Below 0.2 the result is uncertain. Two microphones far apart in a reverberant room can correlate as little as 0.3 and still be aligned correctly. |
| Polarity | normal or inverted, compared with the reference. |
| Drift | Clock drift between the recordings: *steady* (shown in milliseconds over the item and in parts per million), *none*, *irregular*, *same pass* or *too short*. See below. |
| Result | OK (with the corrections that Apply will make), Uncertain (with the reasons), Skipped (with the reason), or Applied. |

Hover over a row to read its full result in the status line under the table.

## How the analysis works

1. **Spectrogram stage.** Both items are analysed in 24 frequency bands between 150 Hz and 5 kHz, one frame every 100 ms, and the two spectrograms are compared over their whole length. Each band is normalised and slow level changes are removed, so differences in gain, equalisation and microphone placement matter little. This finds the offset to within a fraction of a frame, whatever its size.
2. **Waveform stage.** Around that offset (±0.3 s) two-second excerpts of the waveforms are cross-correlated at the project sample rate, which gives the offset to the sample.
3. **Polarity and drift.** The waveform stage is repeated at up to eight points along the item, choosing the loudest excerpt in each part. A negative correlation means inverted polarity. The offset of the item is the median of the measurements.

The magnitude spectrogram of a signal and of its inverted copy are identical, so the spectrogram stage finds the offset whatever the polarity. Polarity can only be read on the waveform, which is why it is detected in the second stage.

## Clock drift

Two recorders with separate clocks run at slightly different speeds, so the offset between them grows steadily: typically from a few to a few tens of milliseconds per hour. The script reports a **steady** drift only when the eight measurements lie on a straight line and every step between two measurements goes the same way. With *Correct clock drift* checked, Apply changes the playback rate of the item so that it stays in sync from start to end; this is plain resampling ("Preserve pitch" is turned off for that take, so no time-stretch algorithm is involved), and at these rates the pitch change is far below audibility. With the box unchecked, the item is aligned at its middle, so the error is split between start and end.

The other states:

- **irregular**: the offset varies along the item without a steady trend. This happens with several sources at different distances from the microphones, for example a drum kit recorded with close microphones and overheads: when the snare dominates the offset is one value, when the cymbals dominate it is another. It is not a drift, and nothing is corrected; the item is aligned on the median offset.
- **same pass**: the item has the same position and length as the reference, so it was almost certainly recorded in the same pass, on the same clock. Drift is not checked.
- **none**: less than 0.5 ms over the whole item.
- **too short**: the overlap is too short for eight measurements.

If the measurements differ by more than 20 ms, the result is marked uncertain: one of the recordings probably has a cut or a dropout. Split the item at the cut and align the parts separately.

## Items with nothing in common with the reference

An item can only be aligned if it recorded at least a few seconds of the same event as the reference; where the items sit in the project does not matter. When both the spectrogram match and the waveform correlation are weak, the item most likely shares nothing with the reference, and it is skipped. To align it, choose as reference another item it does share audio with and calculate again. For example, with A, B and C where C has nothing in common with A: align B to A, then make B the reference and align C.

## Installation

Follow the general steps in the [main README](../README.md#installation) to copy `SpectralAlign.lua` into the `Scripts` folder and load it in the action list. A toolbar button or a shortcut is handy but not needed.

## Settings

The **Max offset** field at the top right limits the search, in seconds (no limit by default). A limit helps with repetitive material (a loop, a steady rhythm), where several offsets look alike. The other settings are at the top of the script and can be changed with any text editor; the defaults suit most material.

| Setting | Default | Use |
| --- | --- | --- |
| `BAND_LOW_HZ`, `BAND_HIGH_HZ` | 150, 5000 | Frequency band of the spectrogram comparison. Leaving out rumble, hum and hiss makes different microphones easier to compare. |
| `CONFIDENCE_MIN` | 1.5 | Conf. below which the result is uncertain. |
| `CORR_MIN` | 0.2 | Corr. below which the result is uncertain. |
| `FINE_SR` | 0 | Sample rate of the waveform stage; 0 uses the project sample rate. |
| `FINE_WINDOW_S`, `FINE_RANGE_S` | 2, 0.3 | Length of the compared excerpts and search range of the waveform stage. |
| `DRIFT_POINTS` | 8 | Measurement points along the item. |
| `DRIFT_MIN_S` | 0.0005 | Total drift over the item below which it is ignored. |
| `DRIFT_LINEARITY`, `DRIFT_TOL_S`, `DRIFT_TOL_REL`, `DRIFT_STEP_NOISE_S` | 0.9, 0.0002, 0.1, 0.00003 | How closely the measurements must follow a straight line to count as a steady drift. |
| `JUMP_TOL_S` | 0.02 | Spread of the measurements above which the result is uncertain (edit or dropout). |
| `ANALYSIS_SR`, `FFT_SIZE`, `HOP_S`, `NUM_BANDS`, `DETREND_S` | 11025, 1024, 0.1, 24, 3 | Spectrogram analysis. Better left alone. |

## Notes

- **Speed.** The analysis runs inside REAPER's Lua interpreter. In tests with simulated audio it took about 2 seconds for two items of two or three minutes, 3 seconds for two items of six minutes and 6 seconds for four items of three to five minutes; it grows roughly in proportion to the length. REAPER does not respond while an item is being analysed; between items the window shows the progress.
- **What is compared.** The script reads each take through REAPER's audio accessor, from the start of the item to its end, mixing stereo takes to mono. In the tests inside REAPER the Polarity column matched what was heard. Whether take FX are part of what the accessor reads has not been checked.
- **Overlap.** In the spectrogram stage at least half of the shorter of the two (reference or item) has to overlap the other.
- **Before the project start.** If an aligned item would start before 0, Apply stops and says so. Move all items to the right and calculate again.
- **Edits after Calculate.** The offsets are measured on the items as they are when you press Calculate. If you trim or move an item afterwards, calculate again.
- **Unselected items do not follow.** Only the listed items move, even if they are grouped with others (for example with their video). Move the rest by hand, or group the items after aligning them.
- **Microphone distance.** Two microphones at different distances from the source receive it at different times, and the script aligns them as they are. For close miking, finish with a phase alignment tool if you want the microphones in phase.

## Compatibility

Written for REAPER 6 and 7. The script uses only REAPER's built-in API (audio accessors and the gfx window), with no extensions: SWS, js_ReaScriptAPI and ReaImGui are not needed. It was tested outside REAPER, in Lua 5.4 against a simulated REAPER API that drives the window with simulated clicks, using synthetic recordings: speech-like material with offsets of up to a minute in both directions, different equalisation, reverberation and noise, inverted polarity, 30 and 40 ppm clock drift, unrelated items, four items aligned to one reference, and a drum kit recorded with a close microphone and overheads. It was then tested inside REAPER on macOS with real recordings, including a drum kit recorded with a close microphone and overheads. The picture above was drawn from the script's own drawing commands, so its font may differ from the one REAPER uses.

## License

Copyright (C) 2026 Elnath Project

This script is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](../LICENSE).
