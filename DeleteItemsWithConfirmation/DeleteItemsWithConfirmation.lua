-- @description Delete selected items, asking for confirmation if more than one is selected
-- @version 1.0
-- @author Elnath Project
-- @license GPL-3.0-or-later
-- @about
--   Replacement for REAPER's default Delete key action,
--   "Edit: Remove items/tracks/envelope points (depending on focus)" (40697).
--   When the focus is on media items and two or more are selected, it asks
--   for confirmation and shows how many items are about to be deleted.
--   In every other case it runs the native action unchanged, so tracks,
--   envelope points and razor edits are deleted exactly as before.
--   Assign it to the Delete key in place of the native action.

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

local REMOVE_DEPENDING_ON_FOCUS = 40697 -- Edit: Remove items/tracks/envelope points (depending on focus)
local REMOVE_ITEMS = 40006              -- Item: Remove items

-- Safety check: if this REAPER version gives 40697 another name,
-- fall back to removing items only.
local ok, name = pcall(reaper.kbd_getTextFromCmd, REMOVE_DEPENDING_ON_FOCUS, 0)
local action = (ok and type(name) == "string" and name:find("Remove items/tracks", 1, true))
               and REMOVE_DEPENDING_ON_FOCUS or REMOVE_ITEMS

-- GetCursorContext: 0 = tracks, 1 = items, 2 = envelopes
local n = reaper.CountSelectedMediaItems(0)

if reaper.GetCursorContext() == 1 and n > 1 then
  local answer = reaper.ShowMessageBox(
    "You are about to delete " .. n .. " selected items.\nContinue?",
    "Warning: multiple selection", 4) -- 4 = Yes/No
  if answer ~= 6 then return end -- 6 = Yes
end

reaper.Main_OnCommand(action, 0) -- creates its own undo point
