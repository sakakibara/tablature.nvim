local M = {}

function M.trim(s)
  return (s and s:match("^%s*(.-)%s*$")) or ""
end

-- ASCII fast-path: printable-ASCII strings have display width == byte
-- length, skipping a host call into Vim's wcwidth tables. Big speedup on
-- code-heavy tables where most cells are plain ASCII. Controls are outside
-- the range because a TAB advances to the next tab stop and the rest
-- render as a two-column `^X`.
local function is_printable_ascii(s)
  return s:find("[^\32-\126]") == nil
end

-- `strdisplaywidth` is window-dependent: for a prefix that crosses the
-- window width it adds a cell for a double-width character that would
-- straddle the edge, so the same table aligns differently in a 60-column
-- window than in a 120-column one. `nvim_strwidth` measures the text
-- alone, but before Neovim 0.13 counts as one cell each control character
-- that renders as a two-column `^X`; `s` never holds a tab here, so `%c` is
-- exactly that set.
-- nvim 0.12: delete when 0.12 leaves the range.
local controls_undercounted
local function cells_of(s)
  if not (vim and vim.api and vim.api.nvim_strwidth) then
    return #s
  end
  local w = vim.api.nvim_strwidth(s)
  if controls_undercounted == nil then
    controls_undercounted = vim.api.nvim_strwidth("\1") == 1
  end
  if controls_undercounted then
    local i = s:find("%c")
    while i do
      w = w + 1
      i = s:find("%c", i + 1)
    end
  end
  return w
end

local function tabstop()
  local ts = vim and vim.o and vim.o.tabstop
  if type(ts) == "number" and ts > 0 then
    return ts
  end
  return 8
end

-- Width of `s` rendered starting at display column `col`; a tab's width
-- depends on where it starts.
local function width_from(s, col)
  if is_printable_ascii(s) then
    return #s
  end
  if not s:find("\t", 1, true) then
    return cells_of(s)
  end
  local ts = tabstop()
  local w, i = 0, 1
  while true do
    local j = s:find("\t", i, true)
    if not j then
      return w + cells_of(s:sub(i))
    end
    w = w + cells_of(s:sub(i, j - 1))
    w = w + ts - (col + w) % ts
    i = j + 1
  end
end

function M.display_width(s)
  if not s or s == "" then
    return 0
  end
  return width_from(s, 0)
end

-- A tab is a stop-relative advance, so a cell holding one has no width of
-- its own and an rst table never settles. The character is ambiguous in
-- the format too -- docutils reads it at a stop of 8 and pandoc at 4 --
-- so expanding it at 8 removes the ambiguity for both.
local RST_TABSTOP = 8

local function expand_tabs(s)
  if not s or not s:find("\t", 1, true) then
    return s
  end
  local out, col, i = {}, 0, 1
  while true do
    local j = s:find("\t", i, true)
    if not j then
      out[#out + 1] = s:sub(i)
      break
    end
    local seg = s:sub(i, j - 1)
    out[#out + 1] = seg
    col = col + width_from(seg, col)
    local pad = RST_TABSTOP - col % RST_TABSTOP
    out[#out + 1] = string.rep(" ", pad)
    col = col + pad
    i = j + 1
  end
  return table.concat(out)
end

function M.expand_tabs_lines(lines)
  local out
  for i = 1, #lines do
    local l = lines[i]
    if l and l:find("\t", 1, true) then
      if not out then
        out = {}
        for k = 1, #lines do
          out[k] = lines[k]
        end
      end
      out[i] = expand_tabs(l)
    end
  end
  return out or lines
end

function M.pad_to(s, w)
  local d = w - M.display_width(s)
  if d <= 0 then
    return s
  end
  return s .. string.rep(" ", d)
end

function M.pad_left(s, w)
  local d = w - M.display_width(s)
  if d <= 0 then
    return s
  end
  return string.rep(" ", d) .. s
end

function M.pad_center(s, w)
  local d = w - M.display_width(s)
  if d <= 0 then
    return s
  end
  local left = math.floor(d / 2)
  return string.rep(" ", left) .. s .. string.rep(" ", d - left)
end

function M.pad_aligned(s, w, align)
  if align == "r" then
    return M.pad_left(s, w)
  elseif align == "c" then
    return M.pad_center(s, w)
  end
  return M.pad_to(s, w)
end

-- Display-column addressing

-- Every probe and slice on a line asks this first, so the scan is memoised
-- on the line itself; Lua interns strings, so the key compare is a pointer
-- compare.
local line_key, line_ascii, line_starts, line_prefix
local function is_ascii(s)
  if s ~= line_key then
    line_key = s
    line_ascii = is_printable_ascii(s)
    line_starts, line_prefix = nil, nil
  end
  return line_ascii
end

local function char_starts(s)
  local out, i = {}, 1
  while i <= #s do
    out[#out + 1] = i
    local b = s:byte(i)
    if b >= 0xF0 then
      i = i + 4
    elseif b >= 0xE0 then
      i = i + 3
    elseif b >= 0xC0 then
      i = i + 2
    else
      i = i + 1
    end
  end
  out[#out + 1] = #s + 1
  return out
end

-- Char starts of the memoised line plus the display width of the prefix
-- ending at each of them. Combining marks, ZWJ sequences and flag pairs
-- make a per-character width sum wrong, so each prefix is measured from
-- `anchor`, the latest character that did measure the same alone as it did
-- in context and so is known to start a cluster of its own.
local function prefix_widths(s)
  if not line_starts then
    local starts = char_starts(s)
    local prefix = { 0 }
    local anchor, anchor_w = 1, 0
    for k = 2, #starts do
      local from, w_prev = starts[k - 1], prefix[k - 1]
      local alone = w_prev + width_from(s:sub(from, starts[k] - 1), w_prev)
      local w = alone
      if anchor ~= from then
        w = anchor_w + width_from(s:sub(anchor, starts[k] - 1), anchor_w)
      end
      prefix[k] = w
      if w == alone then
        anchor, anchor_w = from, w_prev
      end
    end
    line_starts, line_prefix = starts, prefix
  end
  return line_starts, line_prefix
end

-- Byte index at which display column `d` begins. A character straddling
-- `d` reports the byte after it, so a character is never cut in half and
-- never lands in two cells.
function M.byte_at(s, d)
  if d <= 1 then
    return 1
  end
  if is_ascii(s) then
    return math.min(d, #s + 1)
  end
  local starts, prefix = prefix_widths(s)
  local lo, hi = 1, #starts
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if prefix[mid] >= d - 1 then
      hi = mid
    else
      lo = mid + 1
    end
  end
  return starts[lo]
end

function M.display_at(s, i)
  if is_ascii(s) then
    return i
  end
  local starts, prefix = prefix_widths(s)
  local lo, hi = 1, #starts
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    if starts[mid] <= i then
      lo = mid
    else
      hi = mid - 1
    end
  end
  if starts[lo] == i then
    return prefix[lo] + 1
  end
  return M.display_width(s:sub(1, i - 1)) + 1
end

function M.slice(s, a, b)
  local x = M.byte_at(s, a)
  local y = M.byte_at(s, b + 1) - 1
  if x > y then
    return ""
  end
  return s:sub(x, y)
end

function M.char_at(s, d)
  local i = M.byte_at(s, d)
  if i > #s or M.display_at(s, i) ~= d then
    return ""
  end
  local b = s:byte(i)
  local n = 1
  if b >= 0xF0 then
    n = 4
  elseif b >= 0xE0 then
    n = 3
  elseif b >= 0xC0 then
    n = 2
  end
  return s:sub(i, i + n - 1)
end

-- Total copy: a field a parser starts recording cannot be silently
-- dropped by a structural operation.
function M.deep_copy(v)
  if type(v) ~= "table" then
    return v
  end
  local out = {}
  for k, val in pairs(v) do
    out[k] = M.deep_copy(val)
  end
  return out
end

return M
