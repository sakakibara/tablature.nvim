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
--   +      +------+   <-- row-spanning cell (no `+` on left side of mid-border)
--   |      | e    |
--   +------+------+
--
-- Border rows have `+` corners with `-` (or `=` for header sep) cells.
-- Data rows are pipe-delimited. Multi-line cells are stored as `\n`-joined
-- strings; spans are tracked per-row via col_spans[c] and the
-- `spanned_from[c]` map of column → source row index.

local U = require("tablature.util")
local M = {}

local function is_border_line(s)
  return s and s:match("^%s*%+[%-=+]+%+%s*$") ~= nil
end

local function is_data_line(s)
  return s and s:match("^%s*|") ~= nil and not is_border_line(s)
end

function M.is_table_line(s)
  return is_border_line(s) or is_data_line(s)
end

-- Column boundaries are determined by the canonical (first) border line:
-- positions of every `+` in that line, 1-based.
local function plus_positions(border)
  local out = {}
  for i = 1, #border do
    if border:sub(i, i) == "+" then
      out[#out + 1] = i
    end
  end
  return out
end

local function split_border_cells_by_canonical(border, canonical_pluses)
  local cells = {}
  for i = 1, #canonical_pluses - 1 do
    local s, e = canonical_pluses[i] + 1, canonical_pluses[i + 1] - 1
    cells[i] = (s <= e) and border:sub(s, e) or ""
  end
  return cells
end

-- For a border row, return col_spans[i] = how many canonical columns the
-- segment starting at column i spans (i.e., how many `+` are missing
-- between this `+` and the next existing one).
local function border_col_spans(border, canonical_pluses)
  local n = #canonical_pluses - 1
  local has_plus = {}
  for i = 1, n + 1 do
    has_plus[i] = (border:sub(canonical_pluses[i], canonical_pluses[i]) == "+")
  end
  local spans = {}
  local i = 1
  while i <= n do
    if has_plus[i] then
      local j = i + 1
      while j <= n + 1 and not has_plus[j] do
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

local function data_pipe_positions(line, canonical_pluses)
  local out = {}
  for _, p in ipairs(canonical_pluses) do
    if line:sub(p, p) == "|" then
      out[#out + 1] = p
    end
  end
  return out
end

local function split_data_by_canonical(line, canonical_pluses)
  local n = #canonical_pluses - 1
  local cells = {}
  local col_spans = {}
  local i = 1
  while i <= n do
    if line:sub(canonical_pluses[i], canonical_pluses[i]) ~= "|" then
      cells[i] = ""
      col_spans[i] = 0
      i = i + 1
    else
      local j = i + 1
      while j <= n + 1 and line:sub(canonical_pluses[j], canonical_pluses[j]) ~= "|" do
        j = j + 1
      end
      local span = j - i
      local s = canonical_pluses[i] + 1
      local e = (canonical_pluses[j] or (#line + 1)) - 1
      if s <= e then
        cells[i] = U.trim(line:sub(s, e))
      else
        cells[i] = ""
      end
      col_spans[i] = span
      for k = i + 1, j - 1 do
        cells[k] = ""
        col_spans[k] = 0
      end
      i = j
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
      local n = 0
      for j = 1, #buf_lines[i] do
        if buf_lines[i]:sub(j, j) == "+" then
          n = n + 1
        end
      end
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
      local is_header = txt:find("=", 1, true) ~= nil
      rows[#rows + 1] = {
        cells = cells,
        sep = true,
        raw = txt,
        header_sep = is_header,
        col_spans = col_spans,
      }
    else
      local cells, col_spans = split_data_by_canonical(txt, canonical_pluses)
      pending = pending or { cells = {}, col_spans = {}, sep = false, height = 0, raw_lines = {} }
      pending.raw_lines[#pending.raw_lines + 1] = txt
      combine_cells(pending, cells, col_spans)
    end
  end
  flush_pending()

  -- Resolve row-spans: a border with col_spans[c] = 0 means the column
  -- boundary above is missing → the cell from the previous data row
  -- continues. Mark spanned_from on the next data row.
  for i, r in ipairs(rows) do
    if r.sep and i > 1 and i < #rows then
      for c = 1, n_cols do
        if r.col_spans and r.col_spans[c] == 0 and rows[i - 1] and not rows[i - 1].sep then
          local nxt = rows[i + 1]
          if nxt and not nxt.sep then
            nxt.spanned_from = nxt.spanned_from or {}
            nxt.spanned_from[c] = i - 1
          end
        end
      end
    end
  end

  return {
    start_line = s,
    end_line = e,
    indent = indent,
    rows = rows,
    dialect = opts.dialect or "rst-grid",
    format = "grid",
    col_count = n_cols,
  }
end

local function widths_of(rows, n_cols)
  local widths = {}
  for c = 1, n_cols do
    widths[c] = 0
  end
  for _, r in ipairs(rows) do
    if not r.sep then
      for c = 1, n_cols do
        local span = (r.col_spans and r.col_spans[c]) or 1
        if span >= 1 then
          local content = r.cells[c] or ""
          for line in (content .. "\n"):gmatch("([^\n]*)\n") do
            local w = U.display_width(line)
            if span == 1 then
              if w > widths[c] then
                widths[c] = w
              end
            end
          end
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
    if not r.sep then
      for c = 1, n_cols do
        local span = (r.col_spans and r.col_spans[c]) or 1
        if span > 1 then
          local content = r.cells[c] or ""
          local needed = 0
          for line in (content .. "\n"):gmatch("([^\n]*)\n") do
            local w = U.display_width(line)
            if w > needed then
              needed = w
            end
          end
          local current = 0
          for k = c, c + span - 1 do
            current = current + widths[k]
          end
          current = current + 3 * (span - 1)
          if current < needed then
            local extra = needed - current
            widths[c + span - 1] = widths[c + span - 1] + extra
          end
        end
      end
    end
  end
  return widths
end

local function emit_border_line(rows, idx, widths, n_cols, indent, ch)
  local r = rows[idx]
  local col_spans = r.col_spans or {}
  local out = indent .. "+"
  local c = 1
  while c <= n_cols do
    local span_count = 1
    -- A cell that spans across columns in this border row has col_spans[c] > 1
    if col_spans[c] and col_spans[c] > 1 then
      span_count = col_spans[c]
    end
    local seg_w = widths[c] + 2
    for k = c + 1, c + span_count - 1 do
      seg_w = seg_w + widths[k] + 3
    end
    -- header_sep determines the fill char (= or -)
    local fill = ch
    out = out .. string.rep(fill, seg_w)
    -- Determine if the next column boundary is `+` (cell ends here) or `-`
    -- (cell row-spans below). If col_spans[c+span_count]==0 it means the
    -- cell ABOVE here spans down, so this border position has no `+`.
    local next_idx = c + span_count
    local has_plus = true
    if next_idx <= n_cols then
      if col_spans[next_idx] == 0 then
        has_plus = false
      end
    end
    if next_idx > n_cols then
      out = out .. "+" -- right edge always has +
    elseif has_plus then
      out = out .. "+"
    else
      out = out .. fill
    end
    c = c + span_count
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
    local n = 1
    for _ in (content .. "\n"):gmatch("([^\n]*)\n") do
      n = n + 0
    end
    -- count line breaks + 1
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
      local span = (r.col_spans and r.col_spans[c]) or 1
      local seg_w = widths[c]
      for k = c + 1, c + span - 1 do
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
  local n_cols = nil
  for _, r in ipairs(rows) do
    if r.col_spans then
      n_cols = math.max(n_cols or 0, #r.col_spans)
    end
    if r.cells then
      n_cols = math.max(n_cols or 0, #r.cells)
    end
  end
  n_cols = n_cols or 1
  local widths = widths_of(rows, n_cols)

  local out = {}
  if not rows[1] or not rows[1].sep then
    out[#out + 1] = emit_simple_border(widths, n_cols, "-", indent)
  end
  for i, r in ipairs(rows) do
    if r.sep then
      local ch = r.header_sep and "=" or "-"
      if r.col_spans then
        out[#out + 1] = emit_border_line(rows, i, widths, n_cols, indent, ch)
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
