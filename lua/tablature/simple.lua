-- Simple tables (RST / Pandoc):
--
--   =====  =====  ======
--    col1   col2   col3
--   =====  =====  ======
--    a      b      c
--    d      e      f
--   =====  =====  ======
--
-- Columns are determined by the position of the `=` runs in the first
-- separator line. A `-----` line below the header may sit between the top
-- separator and the first data row to mark the header.

local U = require("tablature.util")
local M = {}

local function is_separator_line(s)
  return s and s:match("^%s*[=][=%s]*[=]%s*$") ~= nil
end

local function is_dash_line(s)
  return s and s:match("^%s*[-][-%s]*[-]%s*$") ~= nil
end

local function is_potential_data_line(s)
  return s and s ~= "" and not s:match("^%s*$")
end

function M.is_table_line(s)
  return is_separator_line(s) or is_dash_line(s) or false
end

local function column_ranges(sep_line)
  local ranges = {}
  local in_run, start = false, 0
  for i = 1, #sep_line + 1 do
    local c = sep_line:sub(i, i)
    if c == "=" then
      if not in_run then
        in_run, start = true, i
      end
    else
      if in_run then
        ranges[#ranges + 1] = { start = start, stop = i - 1 }
        in_run = false
      end
    end
  end
  return ranges
end

local function split_by_ranges(line, ranges)
  local cells = {}
  for i, r in ipairs(ranges) do
    local s, e = r.start, r.stop
    if i == #ranges then
      e = math.max(e, #line)
    end
    cells[#cells + 1] = U.trim(line:sub(s, e))
  end
  return cells
end

function M.parse(buf_lines, line, opts)
  if line < 1 or line > #buf_lines then
    return nil
  end

  -- Walk back to find the start: prior separator line.
  local s = line
  while s > 1 do
    if is_separator_line(buf_lines[s]) then
      break
    end
    if not is_potential_data_line(buf_lines[s]) and not is_dash_line(buf_lines[s]) then
      return nil
    end
    s = s - 1
  end
  if not is_separator_line(buf_lines[s]) then
    return nil
  end

  -- Walk forward: collect every `===` line until we leave the table.
  -- The LAST `===` is the bottom border; intermediate ones are header
  -- separators (RST allows zero or one).
  local seps, e = { s }, nil
  for i = s + 1, #buf_lines do
    local txt = buf_lines[i]
    if is_separator_line(txt) then
      seps[#seps + 1] = i
      e = i
    elseif is_dash_line(txt) or is_potential_data_line(txt) then
      -- still inside the table
    else
      break
    end
  end
  if not e or e == s then
    return nil
  end
  if line < s or line > e then
    return nil
  end

  local mid_seps = {}
  for k = 2, #seps - 1 do
    mid_seps[seps[k]] = true
  end

  local indent = buf_lines[s]:match("^(%s*)") or ""
  local ranges = column_ranges(buf_lines[s])

  local rows = {}
  rows[#rows + 1] = { cells = {}, sep = true, raw = buf_lines[s], top = true }
  for i = s + 1, e - 1 do
    local txt = buf_lines[i]
    if mid_seps[i] or is_dash_line(txt) then
      rows[#rows + 1] = { cells = {}, sep = true, raw = txt, header_sep = true }
    else
      rows[#rows + 1] = {
        cells = split_by_ranges(txt, ranges),
        sep = false,
        raw = txt,
      }
    end
  end
  rows[#rows + 1] = { cells = {}, sep = true, raw = buf_lines[e], bottom = true }

  return {
    start_line = s,
    end_line = e,
    indent = indent,
    rows = rows,
    dialect = opts.dialect or "rst-simple",
    format = "simple",
    col_ranges = ranges,
  }
end

local function col_count_of(rows)
  local cc = 0
  for _, r in ipairs(rows) do
    if not r.sep and #r.cells > cc then
      cc = #r.cells
    end
  end
  return cc > 0 and cc or 1
end

local function widths_of(rows, col_count)
  local widths = {}
  for c = 1, col_count do
    widths[c] = 0
  end
  for _, r in ipairs(rows) do
    if not r.sep then
      for c = 1, col_count do
        local cell = r.cells[c] or ""
        local w = U.display_width(cell)
        if w > widths[c] then
          widths[c] = w
        end
      end
    end
  end
  for c = 1, col_count do
    if widths[c] < 3 then
      widths[c] = 3
    end
  end
  return widths
end

local function emit_separator(widths, col_count, ch)
  local parts = {}
  for c = 1, col_count do
    parts[c] = string.rep(ch, widths[c])
  end
  return table.concat(parts, "  ")
end

local function emit_data(cells, widths, col_count)
  local parts = {}
  for c = 1, col_count do
    parts[c] = U.pad_to(cells[c] or "", widths[c])
  end
  return table.concat(parts, "  ")
end

function M.align(rows, indent, _opts)
  indent = indent or ""
  local col_count = col_count_of(rows)
  local widths = widths_of(rows, col_count)

  local out = {}
  for _, r in ipairs(rows) do
    if r.sep then
      local ch = r.header_sep and "-" or "="
      out[#out + 1] = indent .. emit_separator(widths, col_count, ch)
    else
      out[#out + 1] = indent .. emit_data(r.cells, widths, col_count)
    end
  end
  return out
end

M._is_separator_line = is_separator_line
M._is_dash_line = is_dash_line

return M
