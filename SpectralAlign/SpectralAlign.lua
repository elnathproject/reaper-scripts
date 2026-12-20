-- @description Spectral Align: align items with the same content by comparing their spectrograms
-- @version 1.2
-- @changelog
--   A window replaces the dialogs: options as checkboxes, a table that
--   previews offset, confidence, correlation, polarity and drift of every
--   item, one checkbox per row, Calculate and Apply buttons.
--   Clock drift is measured at up to eight points and reported only when
--   they follow a straight line; offsets that wander (sources at different
--   distances, as with drum overheads) are no longer taken for drift.
--   Items recorded in the same pass as the reference are not checked for drift.
-- @author Elnath Project
-- @license GPL-3.0-or-later
-- @about
--   Select two or more audio items that contain the same event (a field
--   recorder, a camera, a lavalier, two microphones of the same
--   performance) and run the script. A window lists them: choose the
--   reference, which stays where it is, press Calculate to preview the
--   offset of every other item, then Apply to move the checked ones.
--
--   The search works in three stages:
--     1. band spectrograms of each item and of the reference, compared over
--        the whole length (finds offsets of any size, to about one hop);
--     2. waveform cross-correlation around that offset, at the project
--        sample rate (sample accuracy);
--     3. the waveform stage is repeated at up to eight points along the
--        item, to detect polarity inversion and clock drift.
--   Only REAPER's own API is used: no extension is needed.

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

-- Default of the Max offset field, in seconds. 0 = no limit.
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
local DRIFT_POINTS   = 8        -- measurement points along the item
local DRIFT_MIN_S    = 0.0005   -- total drift over the item below which it is ignored
local DRIFT_LINEARITY = 0.9     -- share of the offset variation a straight line must explain
local DRIFT_TOL_S    = 0.0002   -- largest departure of a measurement from that line,
local DRIFT_TOL_REL  = 0.1      -- or this share of the total drift, if larger
local DRIFT_STEP_NOISE_S = 0.00003 -- measurement noise allowed on each step between points
local JUMP_TOL_S     = 0.02     -- offsets differing more than this: edit or dropout

------------------------------------------------------------------------

local TITLE = "Spectral Align"
local r = reaper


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
local function spectral_offset(fa, na, fb, nb, max_offset)
  local M = next_pow2(na + nb)
  local S_re, S_im = {}, {}
  for i = 1, M do S_re[i] = 0; S_im[i] = 0 end
  for b = 1, NUM_BANDS do
    xcorr_accumulate(S_re, S_im, fa[b], na, fb[b], nb, M)
  end
  local c = xcorr_finish(S_re, S_im, M)

  -- allowed lags: enough overlap, and within max_offset
  local min_overlap = math.max(30, math.floor(0.5 * math.min(na, nb)))
  local function value(k)          -- k = lag in frames
    if k >= 0 then return c[k + 1] else return c[M + k + 1] end
  end
  local kmin, kmax = -(nb - min_overlap), na - min_overlap
  if max_offset and max_offset > 0 then
    local lim = math.floor(max_offset / HOP_S)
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
-- Analysis of one item against the reference
------------------------------------------------------------------------

local function item_label(item)
  local take = r.GetActiveTake(item)
  local _, name = r.GetSetMediaItemTakeInfo_String(take, "P_NAME", "", false)
  local tr = r.GetMediaItem_Track(item)
  local tnum = math.floor(r.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER"))
  if name == "" then name = "(unnamed)" end
  return string.format("%d: %s", tnum, name)
end

local function fmt_s(x) return string.format("%+.4f s", x) end
local function fmt_ms(x) return string.format("%.2f ms", x * 1000) end

local function project_srate()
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
  return sr
end

-- Reference data: take, position, length, spectrogram.
local function analyse_reference(item)
  local A = { item = item, take = r.GetActiveTake(item) }
  A.pos = r.GetMediaItemInfo_Value(item, "D_POSITION")
  A.len = r.GetMediaItemInfo_Value(item, "D_LENGTH")
  A.f, A.e, A.n = spectrogram(A.take, A.len)
  return A
end

-- Compares item `mov` with the reference A. Returns a result table:
--   skip        reason the item cannot be aligned (nothing else is set)
--   offset      offset to apply without drift correction (seconds)
--   drift       drift rate (0 when none); drift_offset: offset at the item
--               start when the drift is corrected
--   drift_state "steady", "none", "irregular", "same pass", "too short"
--   inverted    polarity inverted compared with the reference
--   uncertain   true when a check is weak; why: list of reasons
local function analyse(A, mov, sr, max_offset)
  local res = {}
  local takeB = r.GetActiveTake(mov)
  local lenB = r.GetMediaItemInfo_Value(mov, "D_LENGTH")
  local posB = r.GetMediaItemInfo_Value(mov, "D_POSITION")
  res.len = lenB

  local fb, eB, nb = spectrogram(takeB, lenB)
  if nb < 40 then
    res.skip = "too short (at least 4 s)"
    return res
  end
  local klag, conf = spectral_offset(A.f, A.n, fb, nb, max_offset)
  if not klag then
    res.skip = "no offset within the Max offset limit"
    return res
  end
  local coarse = klag * HOP_S
  res.conf = conf

  -- Excerpts of B where both items have audio: the span is cut into
  -- equal parts and the loudest excerpt of each part is measured.
  local margin = FINE_RANGE_S + 0.05
  local zlo = math.max(0, -coarse + margin)
  local zhi = math.min(lenB, A.len - coarse - margin) - FINE_WINDOW_S
  if zhi <= zlo then
    res.skip = "nothing in common with the reference"
    return res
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
  local span = zhi - zlo
  local npts = math.min(DRIFT_POINTS, math.floor(span / (1.5 * FINE_WINDOW_S)))
  local starts = {}
  if npts >= 4 then
    local part = span / npts
    for i = 0, npts - 1 do
      starts[#starts + 1] = loudest(zlo + i * part, zlo + (i + 1) * part)
    end
  else
    starts[1] = loudest(zlo, zhi)
  end

  local rdA, rdB = open_reader(A.take), open_reader(takeB)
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
    res.skip = "silent where it overlaps the reference"
    return res
  end

  -- Polarity and correlation strength (median of the measurements, so
  -- that one quiet excerpt does not decide)
  local neg, abs = 0, {}
  for _, p in ipairs(pts) do
    if p.rho < 0 then neg = neg + 1 end
    abs[#abs + 1] = math.abs(p.rho)
  end
  table.sort(abs)
  local corr = abs[(#abs + 1) // 2]
  res.corr = corr
  res.inverted = neg * 2 > #pts

  -- Offset: median of the measurements
  local lags = {}
  for _, p in ipairs(pts) do lags[#lags + 1] = p.lag end
  table.sort(lags)
  local n = #lags
  local median = (n % 2 == 1) and lags[(n + 1) // 2] or 0.5 * (lags[n // 2] + lags[n // 2 + 1])
  res.offset = median
  res.drift = 0

  -- Drift: straight line through the measurements. A real clock drift
  -- gives a steady trend; offsets that wander up and down come from
  -- sources at different distances from the microphones (a drum kit, an
  -- ensemble) and are not a drift.
  local jump = false
  if math.abs(posB - A.pos) < 0.001 and math.abs(lenB - A.len) < 0.001 then
    res.drift_state = "same pass"
  elseif #pts < 4 then
    res.drift_state = "too short"
  else
    local mt, ml = 0, 0
    for _, p in ipairs(pts) do mt = mt + p.t; ml = ml + p.lag end
    mt, ml = mt / #pts, ml / #pts
    local sxy, sxx, syy = 0, 0, 0
    for _, p in ipairs(pts) do
      sxy = sxy + (p.t - mt) * (p.lag - ml)
      sxx = sxx + (p.t - mt) ^ 2
      syy = syy + (p.lag - ml) ^ 2
    end
    local d = (sxx > 0) and sxy / sxx or 0
    local resid = 0
    for _, p in ipairs(pts) do
      resid = math.max(resid, math.abs(p.lag - (ml + d * (p.t - mt))))
    end
    local r2 = (syy > 0) and (sxy * sxy) / (sxx * syy) or 0
    local total = math.abs(d * lenB)
    -- A clock drift advances at every step; offsets that stay put and then
    -- jump (one source dominating, then another) are not a drift.
    local steps_ok = true
    for k = 2, #pts do
      local step = pts[k].lag - pts[k - 1].lag
      local expected = d * (pts[k].t - pts[k - 1].t)
      if math.abs(step - expected) > DRIFT_STEP_NOISE_S
         and step * (d >= 0 and 1 or -1) < 0.25 * math.abs(expected) then
        steps_ok = false
      end
    end
    if lags[n] - lags[1] > JUMP_TOL_S then
      jump = true
      res.drift_state = "irregular"
    elseif total < DRIFT_MIN_S then
      res.drift_state = "none"
    elseif steps_ok and r2 >= DRIFT_LINEARITY
           and resid <= math.max(DRIFT_TOL_S, DRIFT_TOL_REL * total) then
      res.drift_state = "steady"
      res.drift = d
      res.drift_offset = ml - d * mt             -- offset at the item start
      -- without correction the item is aligned at its middle
      res.offset = ml + d * (lenB / 2 - mt)
    else
      res.drift_state = "irregular"
    end
    res.spread = lags[n] - lags[1]
    res.resid, res.r2 = resid, r2
  end
  res.points = pts

  -- Weak on both counts: most likely nothing in common with the reference.
  if conf < CONFIDENCE_MIN and corr < CORR_MIN then
    res.skip = string.format("no clear match (confidence %.2f, correlation %.2f)", conf, corr)
    return res
  end
  local why = {}
  if conf < CONFIDENCE_MIN then
    why[#why + 1] = string.format("spectrogram match not clear-cut (%.2f)", conf)
  end
  if corr < CORR_MIN then
    why[#why + 1] = string.format("weak waveform correlation (%.2f)", corr)
  end
  if jump then
    why[#why + 1] = string.format("offset jumps by %s along the item (edit or dropout?)", fmt_ms(res.spread))
  end
  res.why = why
  res.uncertain = #why > 0
  return res
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------

local EXT = "ElnathProject_SpectralAlign"

local ui = {
  rows = {},            -- { item, label, include, res }
  ref = 1,
  opt_polarity = r.GetExtState(EXT, "polarity") ~= "0",
  opt_drift = r.GetExtState(EXT, "drift") ~= "0",
  max_offset = MAX_OFFSET_S,
  status = "",
  job = nil,            -- analysis in progress
  scroll = 0,
  hot = {},             -- clickable areas of the last frame
  prev_cap = 0,
}

local function clear_results()
  for _, row in ipairs(ui.rows) do row.res = nil; row.include = false; row.applied = false end
end

local function load_selection()
  ui.rows = {}
  for i = 0, r.CountSelectedMediaItems(0) - 1 do
    local it = r.GetSelectedMediaItem(0, i)
    local take = r.GetActiveTake(it)
    if take and not r.TakeIsMIDI(take) then
      ui.rows[#ui.rows + 1] = { item = it, label = item_label(it), include = false }
    end
  end
  ui.ref = 1
  ui.scroll = 0
  if #ui.rows < 2 then
    ui.status = "Select at least two audio items, then press Refresh list."
  else
    ui.status = "Click the Role cell of a row to choose the reference, then press Calculate."
  end
end

local function valid(item)
  return r.ValidatePtr2(0, item, "MediaItem*")
end

local function start_job()
  if #ui.rows < 2 then return end
  for _, row in ipairs(ui.rows) do
    if not valid(row.item) then
      ui.status = "An item of the list no longer exists: press Refresh list."
      return
    end
  end
  clear_results()
  ui.job = { step = 0, sr = project_srate() }
  ui.status = "Analysing the reference..."
end

-- One step per frame, so that the window shows the progress.
local function run_job_step()
  local job = ui.job
  if job.step == 0 then
    job.A = analyse_reference(ui.rows[ui.ref].item)
    if job.A.n < 40 then
      ui.job = nil
      ui.status = "The reference is too short to be analysed (at least 4 s)."
      return
    end
    job.step = 1
  else
    local i = job.step
    if i ~= ui.ref then
      local row = ui.rows[i]
      local ok, res = pcall(analyse, job.A, row.item, job.sr, ui.max_offset)
      if not ok then res = { skip = "error: " .. tostring(res) } end
      row.res = res
      row.include = not res.skip and not res.uncertain
    end
    job.step = i + 1
  end
  -- status for the next step
  local nxt = job.step
  if nxt == ui.ref then nxt = nxt + 1 end
  if nxt > #ui.rows then
    ui.job = nil
    local ok, unc, skip = 0, 0, 0
    for i, row in ipairs(ui.rows) do
      if i ~= ui.ref and row.res then
        if row.res.skip then skip = skip + 1
        elseif row.res.uncertain then unc = unc + 1
        else ok = ok + 1 end
      end
    end
    ui.status = string.format("Done: %d OK, %d uncertain, %d skipped. Check the rows to move, then press Apply.", ok, unc, skip)
  else
    if job.step ~= nxt then job.step = nxt end
    ui.status = string.format("Analysing %s ...", ui.rows[nxt].label)
  end
end

local function apply()
  local A = ui.rows[ui.ref]
  if not valid(A.item) then
    ui.status = "The reference no longer exists: press Refresh list."
    return
  end
  local posA = r.GetMediaItemInfo_Value(A.item, "D_POSITION")
  local todo = {}
  for i, row in ipairs(ui.rows) do
    if i ~= ui.ref and row.include and row.res and not row.res.skip and not row.applied then
      if not valid(row.item) then
        ui.status = "An item of the list no longer exists: press Refresh list."
        return
      end
      local res = row.res
      local fix = ui.opt_drift and res.drift_state == "steady"
      local newpos = posA + (fix and res.drift_offset or res.offset)
      if newpos < 0 then
        ui.status = row.label .. " would start before the project start: move the items to the right and calculate again."
        return
      end
      todo[#todo + 1] = { row = row, newpos = newpos, fix = fix, invert = ui.opt_polarity and res.inverted }
    end
  end
  if #todo == 0 then
    ui.status = "No row is checked."
    return
  end
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  for _, t in ipairs(todo) do
    local it = t.row.item
    local take = r.GetActiveTake(it)
    r.SetMediaItemInfo_Value(it, "D_POSITION", t.newpos)
    if t.fix then
      local rate = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
      r.SetMediaItemTakeInfo_Value(take, "B_PPITCH", 0)
      r.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE", rate / (1 + t.row.res.drift))
      r.SetMediaItemInfo_Value(it, "D_LENGTH", t.row.res.len * (1 + t.row.res.drift))
    end
    if t.invert then
      local vol = r.GetMediaItemTakeInfo_Value(take, "D_VOL")
      r.SetMediaItemTakeInfo_Value(take, "D_VOL", -vol)
    end
    t.row.applied = true
    t.row.include = false
  end
  r.PreventUIRefresh(-1)
  r.UpdateArrange()
  r.Undo_EndBlock(string.format("Spectral Align: %d item%s aligned", #todo, #todo == 1 and "" or "s"), -1)
  ui.status = string.format("%d item%s aligned (one undo step).", #todo, #todo == 1 and "" or "s")
end

------------------------------------------------------------------------
-- Drawing

local S = 1                                  -- HiDPI scale
local COL = {
  bg     = { 0.80, 0.80, 0.81 },
  panel  = { 0.93, 0.93, 0.93 },
  header = { 0.87, 0.87, 0.88 },
  refrow = { 1.00, 1.00, 1.00 },
  grid   = { 0.74, 0.74, 0.75 },
  text   = { 0.10, 0.10, 0.10 },
  dim    = { 0.45, 0.45, 0.45 },
  ok     = { 0.10, 0.45, 0.20 },
  warn   = { 0.70, 0.38, 0.00 },
  button = { 0.97, 0.97, 0.97 },
  press  = { 0.85, 0.88, 0.95 },
}

local function setc(c, a) gfx.set(c[1], c[2], c[3], a or 1) end

local function rect(x, y, w, h, c, fill)
  setc(c)
  gfx.rect(x, y, w, h, fill == false and 0 or 1)
end

local function fit(str, w)
  if gfx.measurestr(str) <= w then return str end
  while #str > 1 and gfx.measurestr(str .. "...") > w do
    str = str:sub(1, -2)
  end
  return str .. "..."
end

local function text(str, x, y, w, h, c, align)
  setc(c or COL.text)
  str = fit(str, w)
  local tw, th = gfx.measurestr(str)
  if align == "right" then gfx.x = x + w - tw
  elseif align == "center" then gfx.x = x + (w - tw) / 2
  else gfx.x = x end
  gfx.y = y + (h - th) / 2
  gfx.drawstr(str)
end

local function hot(name, x, y, w, h, data)
  ui.hot[#ui.hot + 1] = { name = name, x = x, y = y, w = w, h = h, data = data }
end

local function checkbox(name, x, y, label, on, enabled, data)
  local b = math.floor(14 * S)
  local yy = y + (math.floor(22 * S) - b) // 2
  rect(x, yy, b, b, enabled == false and COL.header or COL.button)
  rect(x, yy, b, b, COL.dim, false)
  if on then
    setc(enabled == false and COL.dim or COL.text)
    gfx.line(x + 3 * S, yy + b / 2, x + b / 2 - 1, yy + b - 4 * S)
    gfx.line(x + b / 2 - 1, yy + b - 4 * S, x + b - 3 * S, yy + 3 * S)
    gfx.line(x + 3 * S, yy + b / 2 + 1, x + b / 2 - 1, yy + b - 3 * S)
    gfx.line(x + b / 2 - 1, yy + b - 3 * S, x + b - 3 * S, yy + 4 * S)
  end
  local w = b
  if label then
    local lw = gfx.measurestr(label)
    text(label, x + b + 6 * S, y, lw + 2, 22 * S, enabled == false and COL.dim or COL.text)
    w = b + 6 * S + lw
  end
  if enabled ~= false then hot(name, x, y, w, 22 * S, data) end
  return w
end

local function button(name, x, y, w, label, enabled)
  local h = math.floor(26 * S)
  rect(x, y, w, h, enabled and COL.button or COL.header)
  rect(x, y, w, h, COL.grid, false)
  text(label, x, y, w, h, enabled and COL.text or COL.dim, "center")
  if enabled then hot(name, x, y, w, h) end
end

local function drift_text(res)
  local st = res.drift_state
  if st == "steady" then
    return string.format("%s (%.1f ppm)", fmt_ms(math.abs(res.drift * res.len)), res.drift * 1e6)
  elseif st == "irregular" and res.spread then
    return "irregular, " .. fmt_ms(res.spread)
  end
  return st or ""
end

local function result_text(i, row)
  if i == ui.ref then return "", COL.dim end
  if row.applied then return "Applied", COL.ok end
  local res = row.res
  if not res then return "", COL.dim end
  if res.skip then return "Skipped: " .. res.skip, COL.dim end
  if res.uncertain then return "Uncertain: " .. table.concat(res.why, "; "), COL.warn end
  local notes = {}
  if res.inverted then notes[#notes + 1] = ui.opt_polarity and "polarity inverted" or "polarity left inverted" end
  if res.drift_state == "steady" then notes[#notes + 1] = ui.opt_drift and "drift corrected" or "drift left, aligned at the middle" end
  if res.drift_state == "irregular" then notes[#notes + 1] = "sources at different distances?" end
  local s = "OK"
  if #notes > 0 then s = s .. ": " .. table.concat(notes, ", ") end
  return s, COL.ok
end

local function draw()
  ui.hot = {}
  local W, H = gfx.w, gfx.h
  local pad = math.floor(10 * S)
  rect(0, 0, W, H, COL.bg)

  -- options
  local y = pad
  local x = pad
  x = x + checkbox("opt_polarity", x, y, "Correct polarity", ui.opt_polarity) + 24 * S
  x = x + checkbox("opt_drift", x, y, "Correct clock drift (playback rate)", ui.opt_drift) + 24 * S
  local mo = ui.max_offset > 0 and string.format("%g s", ui.max_offset) or "no limit"
  local lab = "Max offset:"
  local bw = math.floor(90 * S)
  local lw = gfx.measurestr(lab)
  text(lab, W - pad - bw - lw - 8 * S, y, lw + 2, 22 * S)
  rect(W - pad - bw, y, bw, 22 * S, COL.button)
  rect(W - pad - bw, y, bw, 22 * S, COL.grid, false)
  text(mo, W - pad - bw + 6 * S, y, bw - 12 * S, 22 * S)
  if not ui.job then hot("max_offset", W - pad - bw, y, bw, 22 * S) end

  -- table
  local ty = y + 34 * S
  local th = H - ty - 72 * S
  local rh = math.floor(22 * S)
  rect(pad, ty, W - 2 * pad, th, COL.panel)
  local cols = {
    { key = "chk",  w = 26 },
    { key = "role", w = 84,  title = "Role" },
    { key = "item", w = 0,   title = "Item (track: take)", flex = 1 },
    { key = "pos",  w = 100, title = "Position", align = "right" },
    { key = "off",  w = 96,  title = "Offset", align = "right" },
    { key = "conf", w = 52,  title = "Conf.", align = "right" },
    { key = "corr", w = 52,  title = "Corr.", align = "right" },
    { key = "pol",  w = 72,  title = "Polarity" },
    { key = "dri",  w = 165, title = "Drift" },
    { key = "res",  w = 0,   title = "Result", flex = 1.6 },
  }
  local fixed = 0
  local flex = 0
  for _, c in ipairs(cols) do fixed = fixed + c.w * S; flex = flex + (c.flex or 0) end
  local free = math.max(0, (W - 2 * pad) - fixed)
  local cx = pad
  for _, c in ipairs(cols) do
    c.x = cx
    c.pw = c.w * S + (c.flex and math.max(60 * S, free * c.flex / flex) or 0)
    cx = cx + c.pw
  end
  -- header
  rect(pad, ty, W - 2 * pad, rh, COL.header)
  for _, c in ipairs(cols) do
    if c.title then text(c.title, c.x + 6 * S, ty, c.pw - 12 * S, rh, COL.text, c.align) end
    setc(COL.grid)
    gfx.line(c.x, ty, c.x, ty + th - 1)
  end
  -- rows
  local visible = math.max(1, math.floor((th - rh) / rh))
  ui.scroll = math.max(0, math.min(ui.scroll, #ui.rows - visible))
  local hover_row
  for vi = 1, math.min(visible, #ui.rows - ui.scroll) do
    local i = vi + ui.scroll
    local row = ui.rows[i]
    local ry = ty + vi * rh
    if i == ui.ref then rect(pad + 1, ry, W - 2 * pad - 2, rh, COL.refrow) end
    setc(COL.grid)
    gfx.line(pad, ry + rh, W - pad - 1, ry + rh)
    if gfx.mouse_y >= ry and gfx.mouse_y < ry + rh and gfx.mouse_x > pad and gfx.mouse_x < W - pad then
      hover_row = i
    end
    local res = row.res
    for _, c in ipairs(cols) do
      local tx, tw = c.x + 6 * S, c.pw - 12 * S
      local k = c.key
      if k == "chk" then
        if i ~= ui.ref and res and not res.skip and not row.applied then
          checkbox("row_include", c.x + 6 * S, ry, nil, row.include, not ui.job, i)
        end
      elseif k == "role" then
        text(i == ui.ref and "Reference" or "Align", tx, ry, tw, rh, i == ui.ref and COL.text or COL.dim)
        if not ui.job and i ~= ui.ref then hot("set_ref", c.x, ry, c.pw, rh, i) end
      elseif k == "item" then
        text(row.label, tx, ry, tw, rh)
      elseif k == "pos" then
        local p = valid(row.item) and r.GetMediaItemInfo_Value(row.item, "D_POSITION") or 0
        text(r.format_timestr_pos(p, "", -1), tx, ry, tw, rh, COL.text, "right")
      elseif i ~= ui.ref and res and not res.skip then
        if k == "off" then
          text(fmt_s(res.offset), tx, ry, tw, rh, COL.text, "right")
        elseif k == "conf" then
          text(res.conf == math.huge and "high" or string.format("%.2f", res.conf), tx, ry, tw, rh, COL.text, "right")
        elseif k == "corr" then
          text(string.format("%.2f", res.corr), tx, ry, tw, rh, COL.text, "right")
        elseif k == "pol" then
          text(res.inverted and "inverted" or "normal", tx, ry, tw, rh, res.inverted and COL.warn or COL.text)
        elseif k == "dri" then
          text(drift_text(res), tx, ry, tw, rh, res.drift_state == "steady" and COL.warn or COL.text)
        end
      end
      if k == "res" then
        local s, col = result_text(i, row)
        text(s, tx, ry, tw, rh, col)
      end
    end
  end
  rect(pad, ty, W - 2 * pad, th, COL.grid, false)
  if #ui.rows > visible then hot("scroll", pad, ty, W - 2 * pad, th) end

  -- hint line: full result of the row under the mouse, otherwise the status
  local hy = ty + th + 6 * S
  local hint = ui.status
  if hover_row and not ui.job then
    local s = result_text(hover_row, ui.rows[hover_row])
    if s ~= "" then hint = ui.rows[hover_row].label .. ": " .. s end
  end
  text(hint, pad, hy, W - 2 * pad, 20 * S, COL.text)

  -- buttons
  local by = H - pad - 26 * S
  local bwid = math.floor(110 * S)
  button("refresh", pad, by, bwid, "Refresh list", not ui.job)
  button("apply", W - pad - bwid, by, bwid, "Apply", not ui.job)
  button("calculate", W - pad - 2 * bwid - 10 * S, by, bwid, "Calculate", not ui.job and #ui.rows >= 2)
end

------------------------------------------------------------------------
-- Mouse and main loop

local function click(h)
  local n = h.name
  if n == "opt_polarity" then
    ui.opt_polarity = not ui.opt_polarity
    r.SetExtState(EXT, "polarity", ui.opt_polarity and "1" or "0", true)
  elseif n == "opt_drift" then
    ui.opt_drift = not ui.opt_drift
    r.SetExtState(EXT, "drift", ui.opt_drift and "1" or "0", true)
  elseif n == "max_offset" then
    local ok, v = r.GetUserInputs(TITLE, 1, "Max offset in seconds (0 = no limit):", tostring(ui.max_offset))
    v = tonumber(ok and v or "")
    if v and v >= 0 and v ~= ui.max_offset then
      ui.max_offset = v
      clear_results()
      ui.status = "Max offset changed: press Calculate."
    end
  elseif n == "set_ref" then
    ui.ref = h.data
    clear_results()
    ui.status = "Reference: " .. ui.rows[ui.ref].label .. ". Press Calculate."
  elseif n == "row_include" then
    local row = ui.rows[h.data]
    row.include = not row.include
  elseif n == "refresh" then
    load_selection()
  elseif n == "calculate" then
    start_job()
  elseif n == "apply" then
    apply()
  end
end

local function handle_mouse()
  local cap = gfx.mouse_cap
  local down = cap & 1 == 1 and ui.prev_cap & 1 == 0
  ui.prev_cap = cap
  if gfx.mouse_wheel ~= 0 then
    ui.scroll = ui.scroll + (gfx.mouse_wheel > 0 and -1 or 1)
    gfx.mouse_wheel = 0
  end
  if not down then return end
  local mx, my = gfx.mouse_x, gfx.mouse_y
  for k = #ui.hot, 1, -1 do                 -- last drawn wins
    local h = ui.hot[k]
    if h.name ~= "scroll" and mx >= h.x and mx < h.x + h.w and my >= h.y and my < h.y + h.h then
      click(h)
      return
    end
  end
end

local function set_font()
  gfx.setfont(1, "Arial", math.floor(14 * S))
end

local function loop()
  local ch = gfx.getchar()
  if ch < 0 or ch == 27 then
    local _, x, y, w, h = gfx.dock(-1, 0, 0, 0, 0)
    r.SetExtState(EXT, "win", string.format("%d %d %d %d", x, y, w, h), true)
    gfx.quit()
    return
  end
  if (gfx.ext_retina or 1) ~= S then
    S = gfx.ext_retina or 1
    set_font()
  end
  if ui.job then
    draw()
    gfx.update()
    run_job_step()
    ui.prev_cap = gfx.mouse_cap            -- clicks during the analysis are ignored
  else
    handle_mouse()
  end
  draw()
  gfx.update()
  r.defer(loop)
end

local function main()
  load_selection()
  local w, h, x, y = 1160, 340, nil, nil
  local saved = r.GetExtState(EXT, "win")
  if saved ~= "" then
    local a, b, c, d = saved:match("(-?%d+) (-?%d+) (%d+) (%d+)")
    if a then x, y, w, h = tonumber(a), tonumber(b), tonumber(c), tonumber(d) end
  end
  if not x then
    local mx, my = r.GetMousePosition()
    x, y = mx - w // 2, my - h // 2
  end
  gfx.ext_retina = 1
  gfx.init(TITLE, w, h, 0, x, y)
  S = gfx.ext_retina or 1
  set_font()
  if rawget(_G, "SPECTRAL_ALIGN_TEST") then
    SPECTRAL_ALIGN_TEST.ui = ui
  end
  loop()
end

main()
