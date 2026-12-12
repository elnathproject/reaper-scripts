-- @description Selected items counter (dockable)
-- @version 1.0
-- @author Elnath Project
-- @license GPL-3.0-or-later
-- @about
--   Small window showing how many media items are selected: grey with 0-1
--   items, red from THRESHOLD items up (default 2). The text scales with the
--   window height, so it also works as a thin strip.
--   Right-click the counter for a menu listing the existing dockers (number
--   and position) plus "Floating window". The window reopens where it was
--   last placed. If the script is on a toolbar button, the button stays lit
--   while the counter is open.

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

local THRESHOLD = 2
local SECTION = "ElnathProject_SelectedItemsCounter"
local TITLE = "Selected items"
local POSITIONS = { [0] = "bottom", [1] = "left", [2] = "top",
                    [3] = "right", [4] = "floating" }

local _, _, sec, cmd = reaper.get_action_context()
reaper.SetToggleCommandState(sec, cmd, 1)
reaper.RefreshToolbar2(sec, cmd)

-- Saved dock state; on first run the window goes into docker 1.
local dock = tonumber(reaper.GetExtState(SECTION, "dock")) or 1
gfx.init(TITLE, 140, 28, dock)
gfx.clear = -1 -- keep the frame between updates: redraw only when needed

local last_n, last_w, last_h = -1, -1, -1
local right_was_down = false

local function save_dock()
  reaper.SetExtState(SECTION, "dock", tostring(gfx.dock(-1)), true)
end

local function draw(n)
  if n >= THRESHOLD then gfx.set(0.75, 0.15, 0.15) else gfx.set(0.22, 0.22, 0.22) end
  gfx.rect(0, 0, gfx.w, gfx.h, 1)
  -- font size follows the window height, so a thin strip still reads well
  local size = math.max(10, math.min(40, math.floor(gfx.h * 0.7)))
  gfx.setfont(1, "Arial", size, string.byte("b"))
  gfx.set(1, 1, 1)
  local txt = n .. (n == 1 and " item" or " items")
  local w, h = gfx.measurestr(txt)
  gfx.x = math.floor((gfx.w - w) / 2)
  gfx.y = math.floor((gfx.h - h) / 2)
  gfx.drawstr(txt)
end

-- gfx.dock state: bit 0 = docked, bits 8-11 = docker index.
-- Written with arithmetic instead of bitwise operators for older Lua versions.
local function dock_menu()
  local current = gfx.dock(-1)
  local docked = current % 2 == 1
  local current_index = math.floor(current / 256) % 16

  local labels, values = {}, {}
  for i = 0, 15 do
    local pos = reaper.DockGetPosition(i)
    if pos and pos >= 0 then
      local check = (docked and current_index == i) and "!" or ""
      labels[#labels + 1] = check .. "Docker " .. (i + 1) .. " (" .. (POSITIONS[pos] or "?") .. ")"
      values[#values + 1] = 1 + i * 256
    end
  end
  labels[#labels + 1] = (docked and "" or "!") .. "Floating window"
  values[#values + 1] = 0

  gfx.x, gfx.y = gfx.mouse_x, gfx.mouse_y
  local choice = gfx.showmenu(table.concat(labels, "|"))
  if choice > 0 then
    gfx.dock(values[choice])
    save_dock()
    last_n = -1 -- force a redraw in the new place
  end
end

local function loop()
  local right_down = gfx.mouse_cap % 4 >= 2
  if right_down and not right_was_down then dock_menu() end
  right_was_down = right_down

  local n = reaper.CountSelectedMediaItems(0)
  -- redraw only when the count or the window size changes
  if n ~= last_n or gfx.w ~= last_w or gfx.h ~= last_h then
    draw(n)
    last_n, last_w, last_h = n, gfx.w, gfx.h
  end
  gfx.update()
  if gfx.getchar() >= 0 then reaper.defer(loop) end
end

reaper.atexit(function()
  save_dock()
  reaper.SetToggleCommandState(sec, cmd, 0)
  reaper.RefreshToolbar2(sec, cmd)
  gfx.quit()
end)

loop()
