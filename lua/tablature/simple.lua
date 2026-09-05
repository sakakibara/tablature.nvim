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
-- separator line, measured in display columns. A second `=` line above
-- the last one marks the header. A `-----` line asserts a column span in
-- the row directly above it and groups the columns its runs cover:
--
--   =====  =====  ======
--   Inputs        Output
--   ------------  ------
--   A      B      A or B
--   =====  =====  ======

local U = require("tablature.util")
local M = {}

local display_at, slice = U.display_at, U.slice

-- Line classification

local function is_separator_line(s)
  return s and s:match("^%s*[=][=%s]*[=]%s*$") ~= nil
end

local function is_dash_line(s)
  return s and s:match("^%s*[-][-%s]*[-]%s*$") ~= nil
end

local function is_blank_line(s)
  return s == nil or s == "" or s:match("^%s*$") ~= nil
end

-- A row of empty cells renders as a whitespace-only line, so such a line is
-- a data row while it sits inside the table. A `=` border followed by a
-- blank line closes the table -- except the top border, the one with no
-- other border above it in the same run of non-blank lines.
local function blank_is_inside(buf_lines, i)
  local above = buf_lines[i - 1]
  if above == nil then
    return false
  end
  if not is_separator_line(above) then
    return true
  end
  for k = i - 2, 1, -1 do
    if is_blank_line(buf_lines[k]) then
      break
    end
    if is_separator_line(buf_lines[k]) then
      return false
    end
  end
  return true
end

local function is_potential_data_line(buf_lines, i)
  if buf_lines[i] == nil then
    return false
  end
  if is_blank_line(buf_lines[i]) then
    return blank_is_inside(buf_lines, i)
  end
  return true
end

function M.is_table_line(s)
  return is_separator_line(s) or is_dash_line(s) or false
end

local function runs_of(line, ch)
  local out = {}
  local in_run, start = false, 0
  for i = 1, #line + 1 do
    if line:sub(i, i) == ch then
      if not in_run then
        in_run, start = true, i
      end
    elseif in_run then
      out[#out + 1] = { start = display_at(line, start), stop = display_at(line, i) - 1 }
      in_run = false
    end
  end
  return out
end

local function column_ranges(sep_line)
  return runs_of(sep_line, "=")
end

-- Group the canonical columns by the `-` runs that underline them.
-- Returns col_spans[c] = width of the group starting at c, 0 for the
-- columns that group covers. Columns no run reaches keep a span of 1.
local function dash_spans(dash_line, ranges)
  local spans = {}
  for c = 1, #ranges do
    spans[c] = 1
  end
  for _, run in ipairs(runs_of(dash_line, "-")) do
    local first, last
    for c = 1, #ranges do
      if ranges[c].start >= run.start and ranges[c].start <= run.stop then
        first = first or c
        last = c
      end
    end
    if first then
      spans[first] = last - first + 1
      for c = first + 1, last do
        spans[c] = 0
      end
    end
  end
  return spans
end

-- Partition the whole line: every display column belongs to exactly one
-- cell, so nothing between two `=` runs is dropped.
local function split_by_ranges(line, ranges, col_spans)
  local cells = {}
  local n = #ranges
  local c = 1
  while c <= n do
    local span = math.max((col_spans and col_spans[c]) or 1, 1)
    local j = math.min(c + span, n + 1)
    local a = (c == 1) and 1 or ranges[c].start
    local b = ranges[j] and (ranges[j].start - 1) or math.huge
    cells[c] = U.trim(slice(line, a, b))
    for k = c + 1, j - 1 do
      cells[k] = ""
    end
    c = j
  end
  return cells
end

function M.parse(buf_lines, line, opts)
  if line < 1 or line > #buf_lines then
    return nil
  end
  buf_lines = U.expand_tabs_lines(buf_lines)

  -- Walk back to find the start: prior separator line.
  local s = line
  while s > 1 do
    if is_separator_line(buf_lines[s]) then
      break
    end
    if not is_potential_data_line(buf_lines, s) then
      return nil
    end
    s = s - 1
  end
  if not is_separator_line(buf_lines[s]) then
    return nil
  end

  -- That `===` may be the header separator rather than the top border, so
  -- keep climbing while a band of data lines with another `===` above it
  -- continues.
  while s > 2 do
    local k = s - 1
    while k > 1 and is_potential_data_line(buf_lines, k) and not is_separator_line(buf_lines[k]) do
      k = k - 1
    end
    if k < s - 1 and is_separator_line(buf_lines[k]) then
      s = k
    else
      break
    end
  end

  -- Walk forward: collect every `===` line until we leave the table.
  -- The LAST `===` is the bottom border; intermediate ones are header
  -- separators (RST allows zero or one). A dash line always satisfies
  -- is_potential_data_line, so it keeps the walk inside the table.
  local seps, e = { s }, nil
  for i = s + 1, #buf_lines do
    local txt = buf_lines[i]
    if is_separator_line(txt) then
      seps[#seps + 1] = i
      e = i
      if i == #buf_lines or is_blank_line(buf_lines[i + 1]) then
        break
      end
    elseif not is_potential_data_line(buf_lines, i) then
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
  rows[#rows + 1] = {
    cells = {},
    sep = true,
    raw = buf_lines[s],
    top = true,
    sep_char = "=",
    first_line = s,
    last_line = s,
  }
  for i = s + 1, e - 1 do
    local txt = buf_lines[i]
    if mid_seps[i] then
      rows[#rows + 1] = {
        cells = {},
        sep = true,
        raw = txt,
        header_sep = true,
        sep_char = "=",
        first_line = i,
        last_line = i,
      }
    elseif is_dash_line(txt) then
      rows[#rows + 1] = {
        cells = {},
        sep = true,
        raw = txt,
        sep_char = "-",
        col_spans = dash_spans(txt, ranges),
        first_line = i,
        last_line = i,
      }
    else
      local below = buf_lines[i + 1]
      local spans = nil
      if below and i + 1 < e and is_dash_line(below) then
        spans = dash_spans(below, ranges)
      end
      rows[#rows + 1] = {
        cells = split_by_ranges(txt, ranges, spans),
        col_spans = spans,
        sep = false,
        raw = txt,
        first_line = i,
        last_line = i,
      }
    end
  end
  rows[#rows + 1] = {
    cells = {},
    sep = true,
    raw = buf_lines[e],
    bottom = true,
    sep_char = "=",
    first_line = e,
    last_line = e,
  }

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
    if r.col_spans and #r.col_spans > cc then
      cc = #r.col_spans
    end
  end
  return cc > 0 and cc or 1
end

local function span_width(widths, col_count, c, span)
  local w = widths[c]
  for k = c + 1, math.min(c + span - 1, col_count) do
    w = w + widths[k] + 2
  end
  return w
end

local function widths_of(rows, col_count)
  local widths = {}
  for c = 1, col_count do
    widths[c] = 0
  end
  for _, r in ipairs(rows) do
    if not r.sep then
      for c = 1, col_count do
        local span = math.max((r.col_spans and r.col_spans[c]) or 1, 1)
        if span == 1 then
          local w = U.display_width(r.cells[c] or "")
          if w > widths[c] then
            widths[c] = w
          end
        end
      end
    end
  end
  for c = 1, col_count do
    if widths[c] < 3 then
      widths[c] = 3
    end
  end
  -- Spanning cells force a minimum total width across the columns they cover.
  for _, r in ipairs(rows) do
    if not r.sep then
      for c = 1, col_count do
        local span = math.max((r.col_spans and r.col_spans[c]) or 1, 1)
        if span > 1 then
          local needed = U.display_width(r.cells[c] or "")
          local current = span_width(widths, col_count, c, span)
          if current < needed then
            local k = math.min(c + span - 1, col_count)
            widths[k] = widths[k] + (needed - current)
          end
        end
      end
    end
  end
  return widths
end

local function emit_separator(widths, col_count, ch, col_spans)
  local parts = {}
  local c = 1
  while c <= col_count do
    local span = math.max((col_spans and col_spans[c]) or 1, 1)
    parts[#parts + 1] = string.rep(ch, span_width(widths, col_count, c, span))
    c = c + span
  end
  return table.concat(parts, "  ")
end

local function emit_data(cells, widths, col_count, col_spans)
  local parts = {}
  local c = 1
  while c <= col_count do
    local span = math.max((col_spans and col_spans[c]) or 1, 1)
    parts[#parts + 1] = U.pad_to(cells[c] or "", span_width(widths, col_count, c, span))
    c = c + span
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
      out[#out + 1] = indent .. emit_separator(widths, col_count, r.sep_char or "=", r.col_spans)
    else
      out[#out + 1] = indent .. emit_data(r.cells, widths, col_count, r.col_spans)
    end
  end
  return out
end

M._is_separator_line = is_separator_line
M._is_dash_line = is_dash_line
M._is_potential_data_line = is_potential_data_line

return M
