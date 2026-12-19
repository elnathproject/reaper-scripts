-- @description Spectral Align: align two items with the same content by comparing their spectrograms
-- @version 1.0
-- @author Elnath Project
-- @license GPL-3.0-or-later
-- @about
--   Select two audio items that contain the same event (for example a field
--   recorder and a camera, or two microphones of the same performance) and
--   run the script. It asks which item is the reference, which stays where
--   it is, then moves the other one so that the two are in sync.
--
--   The search works in three stages:
--     1. band spectrograms of both items, compared over the whole length
--        (finds offsets of any size, to about one analysis hop);
--     2. waveform cross-correlation around that offset, at the project
--        sample rate (sample accuracy);
--     3. the waveform stage is repeated near the start, the middle and the
--        end of the item, to detect polarity inversion and clock drift.
--   If the polarity is inverted or the clocks drift, the script offers to
--   fix it. It asks for confirmation before moving only when the match is
--   uncertain. Everything is a single undo step.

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

-- Largest offset to search, in seconds. 0 = no limit (the whole length).
local MAX_OFFSET_S   = 0

-- Frequency band used by the spectrogram comparison. Leaving out the low
-- end (rumble, handling noise, hum) and the top (hiss) makes the match
-- more robust between different microphones.
local BAND_LOW_HZ    = 150
local BAND_HIGH_HZ   = 5000
local NUM_BANDS      = 24       -- logarithmically spaced bands

-- Spectrogram analysis.
local ANALYSIS_SR    = 11025    -- sample rate of the analysis
local FFT_SIZE       = 1024     -- about 93 ms at 11025 Hz
local HOP_S          = 0.1      -- one spectrogram frame every 100 ms
local DETREND_S      = 3        -- slow level changes removed over this span

-- Waveform stage.
local FINE_SR        = 0        -- 0 = project sample rate
local FINE_WINDOW_S  = 2        -- length of each compared excerpt
local FINE_RANGE_S   = 0.3      -- search range around the spectrogram offset

-- Thresholds.
local CONFIDENCE_MIN = 1.5      -- best peak / second peak of the spectrogram match
local CORR_MIN       = 0.2      -- waveform correlation (0..1) below which the match is uncertain
local DRIFT_MIN_S    = 0.0005   -- total drift over the item below which it is ignored
local DRIFT_TOL_S    = 0.002    -- largest departure of the three measurements from a straight line

------------------------------------------------------------------------

local TITLE = "Spectral Align"
local r = reaper

local function msg(s) r.ShowMessageBox(s, TITLE, 0) end

------------------------------------------------------------------------
-- FFT (iterative radix 2, in place, 1-based arrays)
------------------------------------------------------------------------

local twiddle_cache = {}

local function twiddles(n)
  local t = twiddle_cache[n]
  if t then return t[1], t[2] end
  local c, s = {}, {}
  for k = 0, n // 2 - 1 do
    local a = -2 * math.pi * k / n
    c[k + 1] = math.cos(a)
    s[k + 1] = math.sin(a)
  end
  twiddle_cache[n] = { c, s }
  return c, s
end

-- inverse: conjugate twiddles, no scaling (the caller divides if needed)
local function fft(re, im, n, inverse)
  local j = 0
  for i = 1, n - 1 do
    local bit = n >> 1
    while j & bit ~= 0 do
      j = j ~ bit
      bit = bit >> 1
    end
    j = j ~ bit
    if i < j then
      local a, b = i + 1, j + 1
      re[a], re[b] = re[b], re[a]
      im[a], im[b] = im[b], im[a]
    end
  end
  local tc, ts = twiddles(n)
  local sgn = inverse and -1 or 1
  local len = 2
  while len <= n do
    local half = len >> 1
    local step = n // len
    for i = 1, n, len do
      local t = 1
      for k = 0, half - 1 do
        local wr, wi = tc[t], sgn * ts[t]
        local a = i + k
        local b = a + half
        local br, bi = re[b], im[b]
        local tr = br * wr - bi * wi
        local ti = br * wi + bi * wr
        local ar, ai = re[a], im[a]
        re[b] = ar - tr; im[b] = ai - ti
        re[a] = ar + tr; im[a] = ai + ti
        t = t + step
      end
    end
    len = len << 1
  end
end

local function next_pow2(x)
  local n = 1
  while n < x do n = n << 1 end
  return n
end

-- Cross-correlation of two real sequences x (length nx) and y (length ny):
-- returns c and M, with c[k + 1] = sum_n x[n + k] * y[n] for lag k >= 0,
-- and c[M + k + 1] for lag k < 0.
-- x and y are packed into one complex FFT.
local function xcorr_accumulate(S_re, S_im, x, nx, y, ny, M)
  local zr, zi = {}, {}
  for i = 1, M do
    zr[i] = (i <= nx) and x[i] or 0
    zi[i] = (i <= ny) and y[i] or 0
  end
  fft(zr, zi, M, false)
  for k = 0, M - 1 do
    local p, q = k + 1, ((M - k) % M) + 1
    local ar = 0.5 * (zr[p] + zr[q])     -- X[k]
    local ai = 0.5 * (zi[p] - zi[q])
    local br = 0.5 * (zi[p] + zi[q])     -- Y[k]
    local bi = -0.5 * (zr[p] - zr[q])
    S_re[p] = S_re[p] + ar * br + ai * bi    -- X * conj(Y)
    S_im[p] = S_im[p] + ai * br - ar * bi
  end
end

local function xcorr_finish(S_re, S_im, M)
  fft(S_re, S_im, M, true)
  local c = {}
  for i = 1, M do c[i] = S_re[i] / M end
  return c
end

------------------------------------------------------------------------
-- Reading audio
------------------------------------------------------------------------

local function open_reader(take)
  local acc = r.CreateTakeAudioAccessor(take)
  local src = r.GetMediaItemTake_Source(take)
  local nch = math.max(1, math.min(2, r.GetMediaSourceNumChannels(src)))
  return { acc = acc, nch = nch, bufs = {} }
end

local function close_reader(rd)
  r.DestroyAudioAccessor(rd.acc)
end

-- Reads n mono samples (channels averaged) at sample rate sr, starting at
-- item time t, into the table out (1-based).
local function read_mono(rd, sr, t, n, out)
  local nch = rd.nch
  local key = n * nch
  local buf = rd.bufs[key]
  if not buf then
    buf = r.new_array(key)
    rd.bufs[key] = buf
  end
  buf.clear()
  r.GetAudioAccessorSamples(rd.acc, sr, nch, t, n, buf)
  if nch == 1 then
    for i = 1, n do out[i] = buf[i] end
  else
    for i = 1, n do out[i] = 0.5 * (buf[2 * i - 1] + buf[2 * i]) end
  end
end

------------------------------------------------------------------------
-- Stage 1: band spectrogram
------------------------------------------------------------------------

local function band_map()
  local bins = FFT_SIZE // 2
  local map = {}
  local lo = math.log(BAND_LOW_HZ)
  local hi = math.log(math.min(BAND_HIGH_HZ, ANALYSIS_SR / 2 * 0.98))
  for k = 1, bins - 1 do
    local f = k * ANALYSIS_SR / FFT_SIZE
    if f >= BAND_LOW_HZ and f <= BAND_HIGH_HZ then
      local b = math.floor((math.log(f) - lo) / (hi - lo) * NUM_BANDS) + 1
      if b >= 1 and b <= NUM_BANDS then map[k] = b end
    end
  end
  return map
end

-- Returns feats[band][frame], energy[frame] and the number of frames.
local function spectrogram(take, length)
  local rd = open_reader(take)
  local N = FFT_SIZE
  local nframes = math.max(1, math.floor(length / HOP_S))
  local map = band_map()
  local win = {}
  for i = 1, N do win[i] = 0.5 - 0.5 * math.cos(2 * math.pi * (i - 1) / N) end

  local feats = {}
  for b = 1, NUM_BANDS do feats[b] = {} end
  local energy = {}
  local x1, x2, zr, zi = {}, {}, {}, {}
  local band = {}

  local f = 1
  while f <= nframes do
    local t1 = (f - 1) * HOP_S
    read_mono(rd, ANALYSIS_SR, t1, N, x1)
    local have2 = f + 1 <= nframes
    if have2 then
      read_mono(rd, ANALYSIS_SR, t1 + HOP_S, N, x2)
    end
    local e1, e2 = 0, 0
    for i = 1, N do
      local a = x1[i]
      local b = have2 and x2[i] or 0
      e1 = e1 + a * a
      e2 = e2 + b * b
      zr[i] = a * win[i]
      zi[i] = b * win[i]
    end
    fft(zr, zi, N, false)
    -- two real spectra from one complex FFT
    for pass = 1, have2 and 2 or 1 do
      for b = 1, NUM_BANDS do band[b] = 0 end
      for k = 1, N // 2 - 1 do
        local bb = map[k]
        if bb then
          local p, q = k + 1, N - k + 1
          local re, im
          if pass == 1 then
            re = 0.5 * (zr[p] + zr[q]); im = 0.5 * (zi[p] - zi[q])
          else
            re = 0.5 * (zi[p] + zi[q]); im = -0.5 * (zr[p] - zr[q])
          end
          band[bb] = band[bb] + re * re + im * im
        end
      end
      local fr = f + pass - 1
      for b = 1, NUM_BANDS do feats[b][fr] = math.log(band[b] + 1e-10) end
      energy[fr] = (pass == 1) and e1 or e2
    end
    f = f + 2
  end
  close_reader(rd)

  -- Per band: remove slow level changes (moving average over DETREND_S),
  -- then scale to unit variance. This makes the comparison insensitive to
  -- gain and equalisation differences between the two recordings.
  local half = math.max(1, math.floor(DETREND_S / HOP_S / 2))
  for b = 1, NUM_BANDS do
    local v = feats[b]
    local pre = { [0] = 0 }
    for i = 1, nframes do pre[i] = pre[i - 1] + v[i] end
    local out = {}
    local sum, sum2 = 0, 0
    for i = 1, nframes do
      local lo, hi = math.max(1, i - half), math.min(nframes, i + half)
      local d = v[i] - (pre[hi] - pre[lo - 1]) / (hi - lo + 1)
      out[i] = d
      sum = sum + d
      sum2 = sum2 + d * d
    end
    local mean = sum / nframes
    local sd = math.sqrt(math.max(sum2 / nframes - mean * mean, 1e-12))
    for i = 1, nframes do out[i] = (out[i] - mean) / sd end
    feats[b] = out
  end
  return feats, energy, nframes
end

-- Lag (in frames, fractional) such that frame n of B matches frame n + lag
-- of A, with the confidence ratio.
local function spectral_offset(fa, na, fb, nb)
  local M = next_pow2(na + nb)
  local S_re, S_im = {}, {}
  for i = 1, M do S_re[i] = 0; S_im[i] = 0 end
  for b = 1, NUM_BANDS do
    xcorr_accumulate(S_re, S_im, fa[b], na, fb[b], nb, M)
  end
  local c = xcorr_finish(S_re, S_im, M)

  -- allowed lags: enough overlap, and within MAX_OFFSET_S
  local min_overlap = math.max(30, math.floor(0.5 * math.min(na, nb)))
  local function value(k)          -- k = lag in frames
    if k >= 0 then return c[k + 1] else return c[M + k + 1] end
  end
  local kmin, kmax = -(nb - min_overlap), na - min_overlap
  if MAX_OFFSET_S > 0 then
    local lim = math.floor(MAX_OFFSET_S / HOP_S)
    kmin = math.max(kmin, -lim)
    kmax = math.min(kmax, lim)
  end
  if kmin > kmax then return nil end

  local best, bestk = -math.huge, kmin
  for k = kmin, kmax do
    local v = value(k)
    if v > best then best, bestk = v, k end
  end
  local second = -math.huge
  for k = kmin, kmax do
    if math.abs(k - bestk) > 5 then
      local v = value(k)
      if v > second then second = v end
    end
  end
  local conf = (second > 0) and best / second or math.huge

  -- parabolic interpolation around the peak
  local frac = 0
  if bestk > kmin and bestk < kmax then
    local y0, y1, y2 = value(bestk - 1), best, value(bestk + 1)
    local den = y0 - 2 * y1 + y2
    if den < 0 then frac = 0.5 * (y0 - y2) / den end
  end
  return bestk + frac, conf
end

------------------------------------------------------------------------
-- Stage 2: waveform cross-correlation around a given offset
------------------------------------------------------------------------

-- B excerpt starts at item time tb; returns refined lag (seconds) and the
-- signed normalised correlation at the peak.
local function fine_offset(rdA, rdB, sr, tb, lag)
  local nb = math.floor(FINE_WINDOW_S * sr)
  local nr = math.floor(FINE_RANGE_S * sr)
  local na = nb + 2 * nr
  local ta = tb + lag - nr / sr
  local a, b = {}, {}
  read_mono(rdA, sr, ta, na, a)
  read_mono(rdB, sr, tb, nb, b)
  local ma, mb = 0, 0
  for i = 1, na do ma = ma + a[i] end
  for i = 1, nb do mb = mb + b[i] end
  ma, mb = ma / na, mb / nb
  local eb = 0
  for i = 1, na do a[i] = a[i] - ma end
  for i = 1, nb do b[i] = b[i] - mb; eb = eb + b[i] * b[i] end
  if eb <= 0 then return nil end

  local M = next_pow2(na + nb)
  local S_re, S_im = {}, {}
  for i = 1, M do S_re[i] = 0; S_im[i] = 0 end
  xcorr_accumulate(S_re, S_im, a, na, b, nb, M)
  local c = xcorr_finish(S_re, S_im, M)

  -- energy of A under the sliding window
  local pre = { [0] = 0 }
  for i = 1, na do pre[i] = pre[i - 1] + a[i] * a[i] end
  local rho = {}
  local nlags = na - nb
  for j = 0, nlags do
    local ea = pre[j + nb] - pre[j]
    rho[j] = (ea > 0) and c[j + 1] / math.sqrt(ea * eb) or 0
  end
  local bestj, besta = 0, -1
  for j = 0, nlags do
    local v = math.abs(rho[j])
    if v > besta then besta, bestj = v, j end
  end
  local s = (rho[bestj] < 0) and -1 or 1
  local frac = 0
  if bestj > 0 and bestj < nlags then
    local y0, y1, y2 = s * rho[bestj - 1], s * rho[bestj], s * rho[bestj + 1]
    local den = y0 - 2 * y1 + y2
    if den < 0 then frac = 0.5 * (y0 - y2) / den end
  end
  return lag - nr / sr + (bestj + frac) / sr, rho[bestj]
end

------------------------------------------------------------------------
-- Main
------------------------------------------------------------------------

local function item_label(item)
  local take = r.GetActiveTake(item)
  local _, name = r.GetSetMediaItemTakeInfo_String(take, "P_NAME", "", false)
  local tr = r.GetMediaItem_Track(item)
  local tnum = math.floor(r.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER"))
  if name == "" then name = "(unnamed)" end
  return string.format("\"%s\" (track %d)", name, tnum)
end

local function fmt_s(x) return string.format("%+.4f s", x) end
local function fmt_ms(x) return string.format("%.2f ms", x * 1000) end

local function main()
  if r.CountSelectedMediaItems(0) ~= 2 then
    msg("Select exactly two audio items: the reference and the item to align.")
    return
  end
  local items = { r.GetSelectedMediaItem(0, 0), r.GetSelectedMediaItem(0, 1) }
  for _, it in ipairs(items) do
    local take = r.GetActiveTake(it)
    if not take or r.TakeIsMIDI(take) then
      msg("Both items must be audio items.")
      return
    end
  end

  local answer = r.ShowMessageBox(
    "Which item is the reference? It will not move.\n\n" ..
    "Yes:  " .. item_label(items[1]) .. "\n" ..
    "No:   " .. item_label(items[2]),
    TITLE, 3)
  if answer == 2 then return end                 -- Cancel
  local ref, mov = items[1], items[2]
  if answer == 7 then ref, mov = items[2], items[1] end

  local takeA, takeB = r.GetActiveTake(ref), r.GetActiveTake(mov)
  local posA = r.GetMediaItemInfo_Value(ref, "D_POSITION")
  local lenA = r.GetMediaItemInfo_Value(ref, "D_LENGTH")
  local lenB = r.GetMediaItemInfo_Value(mov, "D_LENGTH")

  local sr = FINE_SR
  if sr <= 0 then
    -- PROJECT_SRATE is 0 when the project does not force its own rate:
    -- then use the rate of the audio device, or 48 kHz.
    sr = r.GetSetProjectInfo(0, "PROJECT_SRATE", 0, false)
    if not sr or sr <= 0 then
      local _, dev = r.GetAudioDeviceInfo("SRATE", "")
      sr = tonumber(dev) or 48000
    end
  end

  -- Stage 1
  local fa, eA, na = spectrogram(takeA, lenA)
  local fb, eB, nb = spectrogram(takeB, lenB)
  if na < 40 or nb < 40 then
    msg("The items are too short to be analysed (at least 4 seconds each).")
    return
  end
  local klag, conf = spectral_offset(fa, na, fb, nb)
  if not klag then
    msg("No offset fits within the search limit (MAX_OFFSET_S).")
    return
  end
  local coarse = klag * HOP_S

  -- Stage 2 and 3: excerpts of B where both items have audio, chosen
  -- where B is loudest, near the start, the middle and the end.
  local margin = FINE_RANGE_S + 0.05
  local zlo = math.max(0, -coarse + margin)
  local zhi = math.min(lenB, lenA - coarse - margin) - FINE_WINDOW_S
  if zhi <= zlo then
    msg("The two items overlap too little to be compared.")
    return
  end
  local wf = math.max(1, math.floor(FINE_WINDOW_S / HOP_S))
  local preE = { [0] = 0 }
  for i = 1, nb do preE[i] = preE[i - 1] + eB[i] end
  local function loudest(t0, t1)
    local f0 = math.max(1, math.floor(t0 / HOP_S) + 1)
    local f1 = math.min(nb - wf + 1, math.floor(t1 / HOP_S) + 1)
    local bestf, beste = f0, -1
    for fr = f0, math.max(f0, f1) do
      local e = preE[math.min(nb, fr + wf - 1)] - preE[fr - 1]
      if e > beste then beste, bestf = e, fr end
    end
    return math.max(t0, math.min(t1, (bestf - 1) * HOP_S))
  end

  local starts = {}
  local span = zhi - zlo
  if span >= 4.5 * FINE_WINDOW_S then
    local third = span / 3
    for i = 0, 2 do
      starts[#starts + 1] = loudest(zlo + i * third, zlo + (i + 1) * third)
    end
  else
    starts[1] = loudest(zlo, zhi)
  end

  local rdA, rdB = open_reader(takeA), open_reader(takeB)
  local pts = {}
  for _, tb in ipairs(starts) do
    local lag, rho = fine_offset(rdA, rdB, sr, tb, coarse)
    if lag then
      pts[#pts + 1] = { t = tb + FINE_WINDOW_S / 2, lag = lag, rho = rho }
    end
  end
  close_reader(rdA)
  close_reader(rdB)
  if #pts == 0 then
    msg("The item to align is silent where the two items overlap.")
    return
  end

  -- Polarity and correlation strength
  local neg, minabs = 0, math.huge
  for _, p in ipairs(pts) do
    if p.rho < 0 then neg = neg + 1 end
    minabs = math.min(minabs, math.abs(p.rho))
  end
  local inverted = neg * 2 > #pts

  -- Drift: straight line through the measurements
  local offset = pts[1].lag
  local drift_rate, drift_ok, linear = 0, false, true
  if #pts >= 3 then
    local lags = { pts[1].lag, pts[2].lag, pts[3].lag }
    table.sort(lags)
    offset = lags[2]                             -- median
    local mt, ml = 0, 0
    for _, p in ipairs(pts) do mt = mt + p.t; ml = ml + p.lag end
    mt, ml = mt / #pts, ml / #pts
    local sxy, sxx = 0, 0
    for _, p in ipairs(pts) do
      sxy = sxy + (p.t - mt) * (p.lag - ml)
      sxx = sxx + (p.t - mt) ^ 2
    end
    local d = (sxx > 0) and sxy / sxx or 0
    local resid = 0
    for _, p in ipairs(pts) do
      resid = math.max(resid, math.abs(p.lag - (ml + d * (p.t - mt))))
    end
    if resid > DRIFT_TOL_S then
      linear = false
    elseif math.abs(d * lenB) >= DRIFT_MIN_S then
      drift_rate = d
      drift_ok = true
      offset = ml - d * mt                       -- offset at the item start
    end
  end

  local uncertain = conf < CONFIDENCE_MIN or minabs < CORR_MIN or not linear

  -- Questions
  local newpos = posA + offset
  if uncertain then
    local why = {}
    if conf < CONFIDENCE_MIN then
      why[#why + 1] = string.format("- the spectrogram match is not clear-cut (confidence %.2f, needs %.2f)", conf, CONFIDENCE_MIN)
    end
    if minabs < CORR_MIN then
      why[#why + 1] = string.format("- the waveforms correlate weakly (%.2f, needs %.2f)", minabs, CORR_MIN)
    end
    if not linear then
      why[#why + 1] = "- the offset changes irregularly along the item (an edit or a dropout in one recording?)"
    end
    local a = r.ShowMessageBox(
      "Offset found: " .. fmt_s(offset) .. "\n\nThe result is uncertain:\n" ..
      table.concat(why, "\n") .. "\n\nMove the item anyway?", TITLE, 4)
    if a ~= 6 then return end
  end

  local do_invert = false
  if inverted then
    do_invert = r.ShowMessageBox(
      "The item to align has inverted polarity compared with the reference.\n\n" ..
      "Invert its polarity?", TITLE, 4) == 6
  end

  local do_drift = false
  if drift_ok then
    do_drift = r.ShowMessageBox(
      string.format("The clocks of the two recordings drift: %s over %.1f minutes (%.1f ppm).\n\n" ..
        "Correct it by changing the playback rate of the item to align?\n" ..
        "(Pure resampling: pitch is not preserved, so no stretching artefacts.\n" ..
        "At this rate the pitch change is inaudible.)",
        fmt_ms(math.abs(drift_rate * lenB)), lenB / 60, drift_rate * 1e6),
      TITLE, 4) == 6
    if not do_drift then
      newpos = posA + pts[2].lag                 -- best single offset: the middle
    end
  end

  if newpos < 0 then
    msg("The aligned item would start before the beginning of the project (" ..
        fmt_s(newpos) .. "). Move both items to the right and run the script again.")
    return
  end

  -- Apply
  local oldpos = r.GetMediaItemInfo_Value(mov, "D_POSITION")
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  r.SetMediaItemInfo_Value(mov, "D_POSITION", newpos)
  if do_drift then
    local rate = r.GetMediaItemTakeInfo_Value(takeB, "D_PLAYRATE")
    r.SetMediaItemTakeInfo_Value(takeB, "B_PPITCH", 0)
    r.SetMediaItemTakeInfo_Value(takeB, "D_PLAYRATE", rate / (1 + drift_rate))
    r.SetMediaItemInfo_Value(mov, "D_LENGTH", lenB * (1 + drift_rate))
  end
  if do_invert then
    local vol = r.GetMediaItemTakeInfo_Value(takeB, "D_VOL")
    r.SetMediaItemTakeInfo_Value(takeB, "D_VOL", -vol)
  end
  r.PreventUIRefresh(-1)
  r.UpdateArrange()
  r.Undo_EndBlock("Spectral Align: item moved by " .. fmt_s(newpos - oldpos), -1)
end

main()
