-- Grid tables (RST / Pandoc grid format):
--
--   +------+------+
--   | col1 | col2 |
--   +======+======+
--   | a    | b    |
--   |      | b'   |   <-- multi-line cell continuation
--   +------+------+
--   | spans both  |   <-- col-spanning cell (no inner `|`)
--   +------+------+
--   | c    | d    |
--   +      +------+   <-- row-spanning cell (blank border segment)
--   |      | e    |
--   +------+------+
--   | f    | g    |
--   +------+ still |   <-- row-spanning cell carrying its own text
--   | h    | g     |
--   +------+-------+
--
-- Border rows have `+` corners with `-` (or `=` for header sep) cells.
-- Data rows are pipe-delimited. Multi-line cells are stored as `\n`-joined
-- strings; spans are tracked per-row via col_spans[c] and the
-- `spanned_from[c]` map of column → source row index.
--
-- Column boundaries are display columns, not byte offsets, so a cell
-- holding wide or combining characters stays in its own column.

local U = require("tablature.util")
local M = {}

local byte_at, display_at, slice, char_at = U.byte_at, U.display_at, U.slice, U.char_at

-- Line classification

local function is_border_line(s)
  if not s then
    return false
  end
  -- A row-span border whose every segment is open carries no rule at all,
  -- so the only `+`-anchored run to turn away is one of nothing but `+`,
  -- which is a section underline.
  local edge = s:match("^%s*(%+[%-=+ ]*%+)")
  if not edge or not edge:find("[-= ]") then
    return false
  end
  if s:match("^%s*%+[%-=+ ]*%+%s*$") then
    return true
  end
  -- A row-spanning cell replaces its top border with its own text.
  return s:match("^%s*%+[%-=+ ]*%+.*|%s*$") ~= nil
end

local function is_data_line(s)
  return s and s:match("^%s*|") ~= nil and not is_border_line(s)
end

function M.is_table_line(s)
  return is_border_line(s) or is_data_line(s)
end

-- Column boundaries are determined by the canonical (first widest) border
-- line: the display column of every `+` in it, 1-based.
local function plus_positions(border)
  local out = {}
  for i = 1, #border do
    if border:sub(i, i) == "+" then
      out[#out + 1] = display_at(border, i)
    end
  end
  return out
end

local function split_border_cells_by_canonical(border, cols)
  local cells = {}
  for i = 1, #cols - 1 do
    cells[i] = slice(border, cols[i] + 1, cols[i + 1] - 1)
  end
  return cells
end

-- Classify each border segment: a `-`/`=` rule, a blank segment, or the
-- text of a cell that spans down across this border.
local function border_segments(border, cols)
  local kind, text = {}, {}
  for c = 1, #cols - 1 do
    local seg = slice(border, cols[c] + 1, cols[c + 1] - 1)
    if seg == "" or seg:match("^[-=]+$") then
      kind[c] = "rule"
    elseif seg:match("^%s*$") then
      kind[c] = "open"
    else
      kind[c] = "text"
      text[c] = U.trim(seg)
    end
  end
  return kind, text
end

-- For a border row, return col_spans[i] = how many canonical columns the
-- segment starting at column i spans (i.e., how many boundaries are
-- missing between this one and the next existing one).
local function border_col_spans(border, cols)
  local n = #cols - 1
  local has = {}
  for i = 1, n + 1 do
    local ch = char_at(border, cols[i])
    has[i] = (ch == "+" or ch == "|")
  end
  has[n + 1] = true
  local spans = {}
  local i = 1
  while i <= n do
    if has[i] then
      local j = i + 1
      while j <= n + 1 and not has[j] do
        j = j + 1
      end
      spans[i] = j - i
      i = j
    else
      spans[i] = 0
      i = i + 1
    end
  end
  return spans
end

local function split_data_by_canonical(line, canonical_cols)
  local n = #canonical_cols - 1
  -- Re-anchor to this line's own left edge so a row indented differently
  -- from the canonical border still lines up with the column grid.
  local shift = 0
  local first_pipe = line:find("|", 1, true)
  if first_pipe then
    shift = display_at(line, first_pipe) - canonical_cols[1]
  end
  local cols = {}
  for k = 1, n + 1 do
    cols[k] = canonical_cols[k] + shift
  end

  -- A row whose right edge does not land on the grid is ragged: its last
  -- cell runs to end of line so nothing past the grid is dropped.
  local ragged = char_at(line, cols[n + 1]) ~= "|"

  local cells, col_spans = {}, {}
  local i = 1
  while i <= n do
    local j = i + 1
    while j <= n and char_at(line, cols[j]) ~= "|" do
      j = j + 1
    end
    if j > n and ragged then
      cells[i] = U.trim((slice(line, cols[i] + 1, math.huge):gsub("|%s*$", "")))
    else
      cells[i] = U.trim(slice(line, cols[i] + 1, cols[j] - 1))
    end
    col_spans[i] = j - i
    for k = i + 1, j - 1 do
      cells[k] = ""
      col_spans[k] = 0
    end
    i = j
  end

  -- Cells past the right edge of the grid widen the table rather than
  -- being dropped.
  if not ragged then
    local from = cols[n + 1] + 1
    local p = byte_at(line, from)
    local c = n
    while true do
      local q = line:find("|", p, true)
      if not q then
        break
      end
      local at = display_at(line, q)
      c = c + 1
      cells[c] = U.trim(slice(line, from, at - 1))
      col_spans[c] = 1
      from = at + 1
      p = q + 1
    end
    local tail = U.trim(slice(line, from, math.huge))
    if tail ~= "" then
      cells[c + 1] = tail
      col_spans[c + 1] = 1
    end
  end

  return cells, col_spans
end

local function combine_cells(acc, cells, col_spans)
  -- The first physical line in a logical row sets the col-span layout;
  -- later lines just append text to the existing cells.
  if not acc.col_spans_set then
    acc.col_spans = {}
    for c, sp in pairs(col_spans) do
      acc.col_spans[c] = sp
    end
    acc.col_spans_set = true
  end
  for c = 1, #col_spans do
    if (acc.col_spans[c] or 0) > 0 then
      local content = cells[c] or ""
      acc.cells[c] = acc.cells[c] and (acc.cells[c] .. "\n" .. content) or content
    end
  end
  acc.height = (acc.height or 0) + 1
end

local function find_canonical_border(buf_lines, s, e)
  -- Pick the border with the most `+`s; that's the canonical column grid.
  local best, best_n = nil, -1
  for i = s, e do
    if is_border_line(buf_lines[i]) then
      local _, n = buf_lines[i]:gsub("%+", "")
      if n > best_n then
        best_n = n
        best = i
      end
    end
  end
  return best
end

function M.parse(buf_lines, line, opts)
  if line < 1 or line > #buf_lines then
    return nil
  end
  buf_lines = U.expand_tabs_lines(buf_lines)
  if not M.is_table_line(buf_lines[line]) then
    return nil
  end

  local s = line
  while s > 1 and M.is_table_line(buf_lines[s - 1]) do
    s = s - 1
  end
  local e = line
  while e < #buf_lines and M.is_table_line(buf_lines[e + 1]) do
    e = e + 1
  end

  local indent = buf_lines[s]:match("^(%s*)") or ""
  local canon_idx = find_canonical_border(buf_lines, s, e)
  if not canon_idx then
    return nil
  end
  local canonical_pluses = plus_positions(buf_lines[canon_idx])
  if #canonical_pluses < 2 then
    return nil
  end
  local n_cols = #canonical_pluses - 1

  local rows = {}
  local pending = nil
  local function flush_pending()
    if pending then
      for c = 1, n_cols do
        pending.cells[c] = pending.cells[c] or ""
        pending.col_spans[c] = pending.col_spans[c] or 1
      end
      rows[#rows + 1] = pending
      pending = nil
    end
  end

  for i = s, e do
    local txt = buf_lines[i]
    if is_border_line(txt) then
      flush_pending()
      local cells = split_border_cells_by_canonical(txt, canonical_pluses)
      local col_spans = border_col_spans(txt, canonical_pluses)
      local kind, text = border_segments(txt, canonical_pluses)
      local is_header = false
      for c = 1, n_cols do
        if kind[c] == "rule" and cells[c]:find("=", 1, true) then
          is_header = true
        end
      end
      rows[#rows + 1] = {
        cells = cells,
        sep = true,
        raw = txt,
        header_sep = is_header,
        col_spans = col_spans,
        seg_kind = kind,
        seg_text = text,
        first_line = i,
        last_line = i,
      }
    else
      local cells, col_spans = split_data_by_canonical(txt, canonical_pluses)
      pending = pending
        or { cells = {}, col_spans = {}, sep = false, height = 0, raw_lines = {}, first_line = i }
      pending.raw_lines[#pending.raw_lines + 1] = txt
      pending.last_line = i
      combine_cells(pending, cells, col_spans)
    end
  end
  flush_pending()

  -- Resolve row-spans: a border segment that is blank or carries the
  -- cell's own text means the cell from the previous data row continues.
  -- Mark spanned_from on the next data row.
  for i, r in ipairs(rows) do
    if r.sep and i > 1 and i < #rows then
      for c = 1, n_cols do
        if r.seg_kind and r.seg_kind[c] ~= "rule" and rows[i - 1] and not rows[i - 1].sep then
          local nxt = rows[i + 1]
          if nxt and not nxt.sep then
            nxt.spanned_from = nxt.spanned_from or {}
            nxt.spanned_from[c] = i - 1
          end
        end
      end
    end
  end

  local col_count = n_cols
  for _, r in ipairs(rows) do
    if not r.sep then
      col_count = math.max(col_count, #r.cells, #r.col_spans)
    end
  end

  return {
    start_line = s,
    end_line = e,
    indent = indent,
    rows = rows,
    dialect = opts.dialect or "rst-grid",
    format = "grid",
    col_count = col_count,
  }
end

-- Content a row contributes to column `c`: a data row's cell, or the text
-- a row-spanning cell carries on a border row. nil when the row has none.
local function width_content(r, c)
  if r.sep then
    if r.seg_kind and r.seg_kind[c] == "text" then
      return (r.seg_text and r.seg_text[c]) or ""
    end
    return nil
  end
  return r.cells[c] or ""
end

local function max_line_width(content)
  local w = 0
  for ln in (content .. "\n"):gmatch("([^\n]*)\n") do
    local lw = U.display_width(ln)
    if lw > w then
      w = lw
    end
  end
  return w
end

local function widths_of(rows, n_cols)
  local widths = {}
  for c = 1, n_cols do
    widths[c] = 0
  end
  for _, r in ipairs(rows) do
    for c = 1, n_cols do
      local span = (r.col_spans and r.col_spans[c]) or 1
      local content = span == 1 and width_content(r, c) or nil
      if content then
        local w = max_line_width(content)
        if w > widths[c] then
          widths[c] = w
        end
      end
    end
  end
  for c = 1, n_cols do
    if widths[c] < 1 then
      widths[c] = 1
    end
  end
  -- Second pass: spanning cells force minimum widths across spans.
  for _, r in ipairs(rows) do
    for c = 1, n_cols do
      local span = (r.col_spans and r.col_spans[c]) or 1
      local content = span > 1 and width_content(r, c) or nil
      if content then
        local needed = max_line_width(content)
        local current = 0
        for k = c, math.min(c + span - 1, n_cols) do
          current = current + widths[k]
        end
        current = current + 3 * (span - 1)
        if current < needed then
          local k = math.min(c + span - 1, n_cols)
          widths[k] = widths[k] + (needed - current)
        end
      end
    end
  end
  return widths
end

local function emit_border_line(r, widths, n_cols, indent, ch)
  local col_spans = r.col_spans or {}
  local kinds = r.seg_kind or {}
  local texts = r.seg_text or {}
  local out = indent
  local c = 1
  while c <= n_cols do
    local span_count = 1
    if col_spans[c] and col_spans[c] > 1 then
      span_count = math.min(col_spans[c], n_cols - c + 1)
    end
    local seg_w = widths[c] + 2
    for k = c + 1, c + span_count - 1 do
      seg_w = seg_w + widths[k] + 3
    end
    local kind = kinds[c] or "rule"
    if c == 1 then
      out = out .. ((kind == "text") and "|" or "+")
    end
    if kind == "open" then
      out = out .. string.rep(" ", seg_w)
    elseif kind == "text" then
      out = out .. " " .. U.pad_to(texts[c] or "", seg_w - 2) .. " "
    else
      out = out .. string.rep(ch, seg_w)
    end
    local next_idx = c + span_count
    if kind == "text" then
      out = out .. "|"
    elseif next_idx <= n_cols and kinds[next_idx] ~= "text" and col_spans[next_idx] == 0 then
      out = out .. ch
    else
      out = out .. "+"
    end
    c = next_idx
  end
  return out
end

local function emit_simple_border(widths, n_cols, ch, indent)
  local parts = {}
  for c = 1, n_cols do
    parts[c] = string.rep(ch, widths[c] + 2)
  end
  return indent .. "+" .. table.concat(parts, "+") .. "+"
end

local function cell_lines(content, count)
  local lines = {}
  for line in (content .. "\n"):gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  while #lines < count do
    lines[#lines + 1] = ""
  end
  return lines
end

local function logical_row_height(r)
  local h = 1
  for _, content in pairs(r.cells) do
    local count = 1
    for _ in content:gmatch("\n") do
      count = count + 1
    end
    if count > h then
      h = count
    end
  end
  return h
end

local function emit_data_block(r, widths, n_cols, indent)
  local height = logical_row_height(r)
  local cell_text = {}
  for c = 1, n_cols do
    cell_text[c] = cell_lines(r.cells[c] or "", height)
  end
  local out = {}
  for line_i = 1, height do
    local s = indent .. "|"
    local c = 1
    while c <= n_cols do
      local span = math.max((r.col_spans and r.col_spans[c]) or 1, 1)
      local seg_w = widths[c]
      for k = c + 1, math.min(c + span - 1, n_cols) do
        seg_w = seg_w + widths[k] + 3
      end
      local content = cell_text[c][line_i] or ""
      s = s .. " " .. U.pad_to(content, seg_w) .. " |"
      c = c + span
    end
    out[#out + 1] = s
  end
  return out
end

function M.align(rows, indent, opts)
  indent = indent or ""
  if #rows == 0 then
    return {}
  end
  local n_cols = nil
  for _, r in ipairs(rows) do
    if r.col_spans then
      n_cols = math.max(n_cols or 0, #r.col_spans)
    end
    if r.cells then
      n_cols = math.max(n_cols or 0, #r.cells)
    end
  end
  if not n_cols or n_cols < 1 then
    n_cols = 1
  end
  local widths = widths_of(rows, n_cols)

  local out = {}
  if not rows[1] or not rows[1].sep then
    out[#out + 1] = emit_simple_border(widths, n_cols, "-", indent)
  end
  for i, r in ipairs(rows) do
    if r.sep then
      local ch = r.header_sep and "=" or "-"
      if r.col_spans then
        out[#out + 1] = emit_border_line(r, widths, n_cols, indent, ch)
      else
        out[#out + 1] = emit_simple_border(widths, n_cols, ch, indent)
      end
    else
      if i > 1 and rows[i - 1] and not rows[i - 1].sep then
        out[#out + 1] = emit_simple_border(widths, n_cols, "-", indent)
      end
      for _, ln in ipairs(emit_data_block(r, widths, n_cols, indent)) do
        out[#out + 1] = ln
      end
    end
  end
  if rows[#rows] and not rows[#rows].sep then
    out[#out + 1] = emit_simple_border(widths, n_cols, "-", indent)
  end
  return out
end

M._is_border_line = is_border_line

return M
