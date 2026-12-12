-- @description Multiple selection indicator (lights its toolbar button when 2+ items are selected)
-- @version 1.0
-- @author Elnath Project
-- @license GPL-3.0-or-later
-- @about
--   Runs in the background with no window. The toolbar button it is
--   assigned to lights up when at least THRESHOLD items are selected
--   (default 2) and turns off otherwise.
--   Best started automatically when REAPER opens, via Scripts/__startup.lua.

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

local THRESHOLD = 2 -- number of selected items from which the button lights up

local _, _, sec, cmd = reaper.get_action_context()
local last = -1

local function set_state(state)
  reaper.SetToggleCommandState(sec, cmd, state)
  reaper.RefreshToolbar2(sec, cmd)
end

local function loop()
  local state = (reaper.CountSelectedMediaItems(0) >= THRESHOLD) and 1 or 0
  if state ~= last then -- refresh the toolbar only when the state changes
    set_state(state)
    last = state
  end
  reaper.defer(loop)
end

reaper.atexit(function() set_state(0) end)

loop()
