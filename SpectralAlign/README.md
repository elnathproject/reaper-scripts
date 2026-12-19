# SpectralAlign

Aligns two audio items that contain the same event, the way the audio sync of DaVinci Resolve or Premiere Pro does: a field recorder and the camera audio, two microphones of the same performance, a backup recorder. The offset can be of any size, from a few samples to several minutes. The script compares the spectrograms of the two items, then refines the result on the waveform to the sample. It also checks the polarity and the clock drift between the two recordings.

Tools such as Phase Align work on a few milliseconds at most: they correct the phase between microphones that are already in sync. SpectralAlign is meant for the step before, when the two recordings are seconds or minutes apart.

## What the script does

Select **exactly two audio items** and run the script.

1. It asks which item is the **reference**. The reference never moves; the other item is moved to match it. The dialog shows the take name and the track number of both items: **Yes** picks the first one, **No** the second, **Cancel** stops.
2. **Spectrogram stage.** It analyses both items in 24 frequency bands between 150 Hz and 5 kHz, one frame every 100 ms, and compares the two spectrograms over their whole length. Each band is normalised and slow level changes are removed, so differences in gain, equalisation and microphone placement matter little. This finds the offset to within a fraction of a frame.
3. **Waveform stage.** Around that offset (±0.3 s) it cross-correlates two-second excerpts of the waveforms at the project sample rate, which gives the offset to the sample.
4. **Polarity and drift.** The waveform stage is repeated near the start, the middle and the end of the item, choosing the loudest excerpt in each part. If the correlation is negative, one recording has inverted polarity. If the offset changes steadily from start to end, the clocks of the two recorders drift.
5. It moves the item. Everything is a single undo step, named after the distance the item was moved.

The magnitude spectrogram of a signal and of its inverted copy are identical, so the spectrogram stage finds the offset whatever the polarity. Polarity can only be read on the waveform, which is why it is detected in the second stage.

## Questions the script may ask

- **Uncertain result.** When the spectrogram match is not clear-cut, the waveforms correlate weakly, or the offset changes irregularly along the item, the script shows the offset and the reasons and asks whether to move the item anyway. When the result is clear it moves the item without asking.
- **Inverted polarity.** It offers to invert the polarity of the item it moves.
- **Clock drift.** It shows the drift (in milliseconds over the length of the item and in parts per million) and offers to correct it by changing the playback rate of the item it moves. The correction is plain resampling: "Preserve pitch" is turned off for that take, so no time-stretch algorithm is involved; at these rates the pitch change is far below audibility. If you decline, the item is aligned at its middle, so the error is split between start and end.

An irregular offset usually means that one of the recordings has a cut or a dropout. In that case split the item at the cut and align the parts separately.

## Installation

Follow the general steps in the [main README](../README.md#installation) to copy `SpectralAlign.lua` into the `Scripts` folder and load it in the action list. A toolbar button or a shortcut is handy but not needed.

## Settings

The settings at the top of the script can be changed with any text editor. The defaults suit most material; the first three are the ones worth knowing.

| Setting | Default | Use |
| --- | --- | --- |
| `MAX_OFFSET_S` | 0 | Largest offset to search, in seconds; 0 searches the whole length. A limit helps with repetitive material (a loop, a steady rhythm), where several offsets look alike. |
| `BAND_LOW_HZ`, `BAND_HIGH_HZ` | 150, 5000 | Frequency band of the spectrogram comparison. Leaving out rumble, hum and hiss makes different microphones easier to compare. |
| `CONFIDENCE_MIN` | 1.5 | Ratio between the best and the second-best spectrogram match below which the script asks before moving. |
| `CORR_MIN` | 0.2 | Waveform correlation (0 to 1) below which the script asks before moving. Two microphones far apart in a reverberant room can correlate as little as 0.3 and still be aligned correctly. |
| `FINE_SR` | 0 | Sample rate of the waveform stage; 0 uses the project sample rate. |
| `FINE_WINDOW_S`, `FINE_RANGE_S` | 2, 0.3 | Length of the compared excerpts and search range of the waveform stage. |
| `DRIFT_MIN_S` | 0.0005 | Total drift over the item below which it is ignored. |
| `DRIFT_TOL_S` | 0.002 | How far the three measurements may stray from a straight line before the offset is considered irregular. |
| `ANALYSIS_SR`, `FFT_SIZE`, `HOP_S`, `NUM_BANDS`, `DETREND_S` | 11025, 1024, 0.1, 24, 3 | Spectrogram analysis. Better left alone. |

## Notes

- **Speed.** The analysis runs inside REAPER's Lua interpreter and REAPER does not respond while it works. In tests with simulated audio the script took about 1 second for items of two or three minutes and 2 seconds for items of six minutes; it grows roughly in proportion to the length, so an hour of audio takes a few tens of seconds.
- **What is compared.** The script reads each take through REAPER's audio accessor, from the start of the item to its end, mixing stereo takes to mono. Whether take FX and the take polarity switch reach the accessor has not been checked yet: if a take already has its polarity inverted, check the polarity question against what you hear.
- **Overlap.** The two items must have at least a few seconds of the same event in common: at least half of the shorter item has to overlap the other.
- **Before the project start.** If the aligned item would start before 0, the script stops and says so. Move both items to the right and run it again.
- **Other items do not follow.** Only the selected item moves, even if it is grouped with others (for example with its video). Move the rest by hand, or group the items after aligning them.
- **Microphone distance.** Two microphones at different distances from the source receive it at different times, and the script aligns them as they are. For close miking, finish with a phase alignment tool if you want the microphones in phase.

## Compatibility

Written for REAPER 6 and 7. The script uses only REAPER's built-in API (audio accessors), with no extensions: SWS, js_ReaScriptAPI and ReaImGui are not needed. It was tested outside REAPER, in Lua 5.4 against a simulated REAPER API with synthetic speech-like recordings: offsets of up to a minute in both directions, different equalisation, reverberation and noise, inverted polarity, 40 ppm clock drift, and two unrelated items. It has not yet been tested inside REAPER.

## License

Copyright (C) 2026 Elnath Project

This script is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](../LICENSE).
