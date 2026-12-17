# CreateDuckedReverbBus

Creates a reverb bus with ducking from the selected tracks, in one step. The reverb sits on a send bus, followed by ReaComp, which uses the sources themselves as a sidechain key: when the sources play loud the reverb is pushed down, in the quiet passages it opens up again. This keeps the reverb from clouding the loud parts without losing it where it is most needed.

Setting this up by hand takes several windows (track channels, two sends per source, pin connectors, the master send of the bus) and a single wrong channel pair is enough for the ducking to stop working. The script does it the same way every time, in any project, whatever the number of tracks.

## What the script does

Select one or more source tracks and run the script. It:

1. creates a new track called "Ducked reverb" at the end of the project, outside any folder, with **4 channels**;
2. sends only channels 1/2 of the bus to the master, so the key never reaches the mix;
3. adds the reverb (ReaVerbate by default) in the first slot, fully wet, working on channels 1/2 only, so that channels 3/4 pass through it untouched;
4. adds ReaComp after the reverb, with the detector on **Auxiliary Inputs**: main input on channels 1/2, auxiliary input on channels 3/4, output on channels 1/2;
5. from every selected track, creates two post-fader sends to the bus:

| Send | Audio | Level | Purpose |
| --- | --- | --- | --- |
| Reverb | 1/2 → 1/2 | 0 dB | Signal that feeds the reverb |
| Key | 1/2 → 3/4 | 0 dB, MIDI off | Sidechain that drives ReaComp |

Everything is a single undo step.

After running it, set the amount of reverb with the reverb send (or the fader of the bus). This does not change the ducking, which depends only on the key send.

## Installation

Follow the general steps in the [main README](../README.md#installation) to copy `CreateDuckedReverbBus.lua` into the `Scripts` folder and load it in the action list. A toolbar button or a shortcut is handy but not needed.

## Settings

Two settings at the top of the script can be changed with any text editor:

- `REVERB_FX`: the reverb plug-in, written as it appears in the FX browser (part of the name is enough). The default is `ReaVerbate`, which ships with REAPER and needs no impulse response. Any reverb works, for example a convolution reverb you already use. ReaVerb is not a good default: without an impulse response file it produces no sound.
- `BUS_NAME`: the name of the new track.

The script turns the reverb fully wet only if the plug-in has a parameter called "Dry". With other plug-ins, check that the reverb's own mix is set to 100% wet.

## ReaComp settings

ReaComp starts with these values, a reasonable starting point for most material:

| Parameter | Value | Effect |
| --- | --- | --- |
| Detector input | Auxiliary Inputs | The key on channels 3/4 drives the compressor |
| Threshold | −20.1 dB | Level above which the ducking starts |
| Ratio | 4:1 | How far the reverb goes down above the threshold |
| Knee | 6 dB | Gradual onset of the compression |
| Attack | 80 ms | Lets the reverb bloom on the attacks |
| Release | 800 ms | The reverb comes back after the phrase, without pumping |
| Detector high-pass | 150 Hz | Low frequencies don't drive the ducking |
| RMS size | 5 ms | Detector follows the peaks |
| Wet / Dry | 0 dB / −inf | Only the compressed reverb comes out |

The compressor only pushes the reverb down on the peaks: it never raises it in the quiet parts. The reverb level you hear in the quiet passages is simply the level of the reverb send when the compressor is not working. A good order for tuning:

1. Set the reverb send for the amount of reverb you want in the quiet passages.
2. Set the threshold just above the level of the quiet passages: there, the gain reduction meter should show nothing.
3. Set the ratio while listening to the loud passages, until the reverb is held back enough (typically 3 to 6 dB of reduction).
4. Fine-tune attack and release to the phrasing.

## Notes

- **Several sources on one bus.** All selected tracks feed the same reverb, and their keys add up: the ducking follows the overall level, so a loud source also pushes down the reverb of the quieter ones. To have each source drive its own reverb, run the script once per track.
- **A new bus every time.** The script never reuses an existing bus.
- **Testing the ducking.** During playback, mute the key send: the gain reduction of ReaComp must stop completely.
- **Why the bus goes at the end of the project.** Placed right under a folder track, it would become a child of that folder, and the sends from the folder would create a routing loop.

## Compatibility

Developed and tested on REAPER for macOS. The script uses only REAPER's built-in API and the plug-ins that ship with REAPER (ReaComp, ReaVerbate), with no extensions. It should also work on Windows and Linux, but it has not been tested there.

## License

Copyright (C) 2026 Elnath Project

This script is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](../LICENSE).
