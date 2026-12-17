-- @description Create a ducked reverb bus from the selected tracks
-- @version 1.0
-- @author Elnath Project
-- @license GPL-3.0-or-later
-- @about
--   Creates a new 4-channel reverb bus at the end of the project, with a
--   reverb followed by ReaComp set up for ducking (sidechain on channels 3/4).
--   From every selected track it creates two post-fader sends:
--     reverb send  1/2 -> 1/2  (0 dB, set the level by hand)
--     key send     1/2 -> 3/4  (0 dB, MIDI off)
--   The reverb is pushed down when the sources play loud and opens up
--   again in the quiet passages. The bus sends only channels 1/2 to the
--   master. The reverb plug-in can be changed in REVERB_FX below.

--[[
  Copyright (C) 2026 Elnath Project

  This program is free software: you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation, either version 3 of the License, or
  (at your option) any later version.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program. If not, see <https://www.gnu.org/licenses/>.
]]

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------

-- Reverb plug-in, as it appears in the FX browser (part of the name is
-- enough). ReaVerbate ships with REAPER and needs no impulse response.
local REVERB_FX = "ReaVerbate"

-- Name of the new bus.
local BUS_NAME = "Ducked reverb"

-- ReaComp with the ducking settings: detector on Auxiliary Inputs,
-- threshold -20.1 dB, ratio 4:1, knee 6 dB, attack 80 ms, release 800 ms,
-- detector high-pass 150 Hz, RMS size 5 ms, wet 0 dB, dry -inf.
local REACOMP_STATE = [[
BYPASS 0 0
<VST "VST: ReaComp (Cockos)" reacomp.vst.dylib 0 "" 1919247213<5653547265636D726561636F6D700000> ""
  bWNlcu9e7f4EAAAAAQAAAAAAAAACAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAAAQAAAAAAAAACAAAAAAAAAFwAAAAAAAAAAAAQAA==
  776t3g3wrd5lj8o9ED74PArXIz4K1yM+AAAAAAAAAAAAAIA/j8L1O4zU8ToAAAAAnNEHMwAAgD8AAAAAzcxMPdv5fj4AAAAAAAAAAAAAgD4AAAAAAAAAAAAAAAA=
  AAAQAAAA
>
WAK 0 0
]]

------------------------------------------------------------------------

local function msg(s) reaper.ShowMessageBox(s, "Ducked reverb bus", 0) end

local n_sel = reaper.CountSelectedTracks(0)
if n_sel == 0 then
  msg("Select at least one source track.")
  return
end
local sources = {}
for i = 0, n_sel - 1 do
  sources[#sources + 1] = reaper.GetSelectedTrack(0, i)
end

reaper.Undo_BeginBlock()
reaper.PreventUIRefresh(1)

-- 1. New bus at the end of the project, outside any folder.
--    (Placed right under a folder track, it would become a child of that
--    folder and the sends would create a routing loop.)
local idx = reaper.CountTracks(0)
reaper.InsertTrackAtIndex(idx, false)
local bus = reaper.GetTrack(0, idx)
reaper.GetSetMediaTrackInfo_String(bus, "P_NAME", BUS_NAME, true)
reaper.SetMediaTrackInfo_Value(bus, "I_FOLDERDEPTH", 0)
reaper.SetMediaTrackInfo_Value(bus, "I_NCHAN", 4)          -- 4 channels
reaper.SetMediaTrackInfo_Value(bus, "B_MAINSEND", 1)
reaper.SetMediaTrackInfo_Value(bus, "C_MAINSEND_OFFS", 0)  -- master send 1-2
reaper.SetMediaTrackInfo_Value(bus, "C_MAINSEND_NCH", 2)   -- two channels only

-- 2. ReaComp, written into the track state chunk.
local _, chunk = reaper.GetTrackStateChunk(bus, "", false)
local head = chunk:match("^(.*)>%s*$")
local fxblock = "<FXCHAIN\nSHOW 0\nLASTSEL 0\nDOCKED 0\n" .. REACOMP_STATE .. ">\n"
if not head or not reaper.SetTrackStateChunk(bus, head .. fxblock .. ">\n", false) then
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Create ducked reverb bus (failed)", -1)
  msg("Could not add ReaComp to the new track.")
  return
end

-- 3. Reverb in the first slot, before ReaComp.
local rev = reaper.TrackFX_AddByName(bus, REVERB_FX, false, -1000)

local function find_fx(name)
  for i = 0, reaper.TrackFX_GetCount(bus) - 1 do
    local _, fxname = reaper.TrackFX_GetFXName(bus, i, "")
    if fxname:find(name, 1, true) then return i end
  end
  return -1
end

if rev >= 0 then
  -- Fully wet: if the plug-in has a parameter called "Dry", turn it down.
  for p = 0, reaper.TrackFX_GetNumParams(bus, rev) - 1 do
    local _, pname = reaper.TrackFX_GetParamName(bus, rev, p, "")
    if pname:lower() == "dry" then
      reaper.TrackFX_SetParamNormalized(bus, rev, p, 0)
    end
  end
  -- Channels 3/4 must pass through the reverb untouched.
  for pin = 2, 3 do
    reaper.TrackFX_SetPinMappings(bus, rev, 0, pin, 0, 0)  -- inputs
    reaper.TrackFX_SetPinMappings(bus, rev, 1, pin, 0, 0)  -- outputs
  end
end

-- 4. ReaComp pins: main input 1/2, auxiliary input 3/4, output 1/2.
local comp = find_fx("ReaComp")
if comp >= 0 then
  reaper.TrackFX_SetPinMappings(bus, comp, 0, 0, 1, 0)
  reaper.TrackFX_SetPinMappings(bus, comp, 0, 1, 2, 0)
  reaper.TrackFX_SetPinMappings(bus, comp, 0, 2, 4, 0)  -- aux L <- channel 3
  reaper.TrackFX_SetPinMappings(bus, comp, 0, 3, 8, 0)  -- aux R <- channel 4
end

-- 5. Two sends from every source track.
for _, src in ipairs(sources) do
  local s1 = reaper.CreateTrackSend(src, bus)            -- reverb
  reaper.SetTrackSendInfo_Value(src, 0, s1, "I_SRCCHAN", 0)
  reaper.SetTrackSendInfo_Value(src, 0, s1, "I_DSTCHAN", 0)
  reaper.SetTrackSendInfo_Value(src, 0, s1, "I_SENDMODE", 0)
  reaper.SetTrackSendInfo_Value(src, 0, s1, "D_VOL", 1.0)

  local s2 = reaper.CreateTrackSend(src, bus)            -- key
  reaper.SetTrackSendInfo_Value(src, 0, s2, "I_SRCCHAN", 0)
  reaper.SetTrackSendInfo_Value(src, 0, s2, "I_DSTCHAN", 2)
  reaper.SetTrackSendInfo_Value(src, 0, s2, "I_SENDMODE", 0)
  reaper.SetTrackSendInfo_Value(src, 0, s2, "D_VOL", 1.0)
  reaper.SetTrackSendInfo_Value(src, 0, s2, "I_MIDIFLAGS", 31)  -- MIDI off
end

reaper.PreventUIRefresh(-1)
reaper.TrackList_AdjustWindows(false)
reaper.Undo_EndBlock("Create ducked reverb bus", -1)

local warn = ""
if rev < 0 then
  warn = warn .. "\nReverb \"" .. REVERB_FX .. "\" not found: add a reverb before ReaComp by hand."
end
if comp < 0 then warn = warn .. "\nReaComp not found on the new track." end
if warn ~= "" then msg("Bus created, but:" .. warn) end
