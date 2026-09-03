-- Pure transforms over a parsed table's `rows`. Each function mutates a
-- deep clone or the input list in place and returns it; the public
-- buffer-aware versions in init.lua call parse → op → align → set_lines.

local U = require("tablature.util")

local M = {}

local function clone_rows(rows)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = U.deep_copy(r)
  end
  return out
end

local function col_count(rows)
  local cc = 0
  for _, r in ipairs(rows) do
    if not r.sep and not r.block and #r.cells > cc then
      cc = #r.cells
    end
  end
  return cc > 0 and cc or 1
end

local function empty_data_row(cc)
  local cells = {}
  for _ = 1, cc do
    cells[#cells + 1] = ""
  end
  return { cells = cells, sep = false }
end

local function next_data_index(rows, from, dir)
  local i = from + dir
  while rows[i] do
    if not rows[i].sep and not rows[i].block then
      return i
    end
    i = i + dir
  end
  return nil
end

-- Grid and simple draw a separator as a border between rows rather than as
-- a row in its own right.
local function borders_between_rows(dialect)
  return dialect == "rst-grid" or dialect == "rst-simple"
end

-- Org treats a horizontal rule as an ordinary line, so `org-table-move-row`
-- swaps with whatever sits next to it. Every other dialect pins its rules
-- and borders to fixed places: markdown's delimiter must follow the header,
-- an asciidoc `|===` bounds the table, and grid / simple borders are drawn
-- between rows rather than being rows, so those are stepped over instead.
local function move_target(rows, idx, dir, dialect)
  local cur, nxt = rows[idx], rows[idx + dir]
  if not cur or cur.block then
    return nil
  end
  if borders_between_rows(dialect) then
    return next_data_index(rows, idx, dir)
  end
  if not nxt or nxt.block then
    return nil
  end
  if dialect and dialect ~= "org" and dialect ~= "any" and (cur.sep or nxt.sep) then
    return nil
  end
  return idx + dir
end

function M.insert_row_below(rows, idx)
  local out = clone_rows(rows)
  table.insert(out, idx + 1, empty_data_row(col_count(rows)))
  return out
end

function M.insert_row_above(rows, idx)
  local out = clone_rows(rows)
  table.insert(out, idx, empty_data_row(col_count(rows)))
  return out
end

-- A border that rules every column, as opposed to one carrying a span's
-- open or text segments.
local function is_full_rule(r)
  if r.seg_kind then
    for _, k in ipairs(r.seg_kind) do
      if k ~= "rule" then
        return false
      end
    end
  end
  return true
end

-- Removing a row can leave two borders touching. Pandoc reads a doubled
-- border as an extra empty row, and reads a table that is nothing but a
-- border as a paragraph.
local function collapse_borders(rows, at)
  local a, b = rows[at - 1], rows[at]
  if not a or not b or not a.sep or not b.sep then
    return
  end
  -- A simple table's `-` rule groups the columns of the row above it, so
  -- it goes with that row rather than standing between two rows.
  if a.sep_char == "-" or b.sep_char == "-" then
    return
  end
  local keep = is_full_rule(a) and a or (is_full_rule(b) and b or a)
  keep.header_sep = a.header_sep or b.header_sep or nil
  keep.top = a.top or b.top or nil
  keep.bottom = a.bottom or b.bottom or nil
  rows[at - 1] = keep
  table.remove(rows, at)
  for _, r in ipairs(rows) do
    if not r.sep then
      return
    end
  end
  for i = #rows, 1, -1 do
    rows[i] = nil
  end
end

function M.delete_row(rows, idx, dialect)
  if rows[idx] and (rows[idx].sep or rows[idx].block) then
    return rows
  end
  local out = clone_rows(rows)
  table.remove(out, idx)
  if borders_between_rows(dialect) then
    collapse_borders(out, idx)
  end
  return out
end

function M.move_row_up(rows, idx, dialect)
  local prev = move_target(rows, idx, -1, dialect)
  if not prev then
    return nil
  end
  local out = clone_rows(rows)
  out[idx], out[prev] = out[prev], out[idx]
  return out
end

function M.move_row_down(rows, idx, dialect)
  local nxt = move_target(rows, idx, 1, dialect)
  if not nxt then
    return nil
  end
  local out = clone_rows(rows)
  out[idx], out[nxt] = out[nxt], out[idx]
  return out
end

local function insert_column(rows, col)
  local out = clone_rows(rows)
  for _, r in ipairs(out) do
    if r.block then
      -- skip
    else
      table.insert(r.cells, col, "")
    end
  end
  return out
end

function M.insert_column_right(rows, col)
  return insert_column(rows, col + 1)
end

function M.insert_column_left(rows, col)
  return insert_column(rows, col)
end

function M.delete_column(rows, col)
  local out = clone_rows(rows)
  for _, r in ipairs(out) do
    if not r.block and r.cells[col] then
      table.remove(r.cells, col)
    end
  end
  return out
end

local function swap_columns(rows, a, b)
  local out = clone_rows(rows)
  for _, r in ipairs(out) do
    if not r.block and r.cells[a] and r.cells[b] then
      r.cells[a], r.cells[b] = r.cells[b], r.cells[a]
    end
  end
  return out
end

function M.move_column_left(rows, col)
  if col <= 1 then
    return nil
  end
  return swap_columns(rows, col, col - 1)
end

function M.move_column_right(rows, col)
  if col >= col_count(rows) then
    return nil
  end
  return swap_columns(rows, col, col + 1)
end

local function looks_numeric(s)
  if s == "" then
    return false
  end
  return s:match("^%s*%-?[%d%.,]+%s*$") ~= nil
end

local function compare_alpha(a, b, dir)
  if dir == "desc" then
    a, b = b, a
  end
  return (a or "") < (b or "")
end

local function compare_numeric(a, b, dir)
  local sa = ((a or ""):gsub(",", ""))
  local sb = ((b or ""):gsub(",", ""))
  local na = tonumber(sa)
  local nb = tonumber(sb)
  -- A NaN compares false both ways, which breaks `table.sort`'s ordering
  -- contract and can make it walk off the slice.
  if na ~= na then
    na = nil
  end
  if nb ~= nb then
    nb = nil
  end
  if not na and not nb then
    return false
  end
  if not na then
    return false
  end
  if not nb then
    return true
  end
  if dir == "desc" then
    return na > nb
  end
  return na < nb
end

local function detect_numeric_column(data, col)
  local n_total, n_numeric = 0, 0
  for _, r in ipairs(data) do
    local cell = r.cells[col] or ""
    if cell ~= "" then
      n_total = n_total + 1
      if looks_numeric(cell) then
        n_numeric = n_numeric + 1
      end
    end
  end
  return n_total > 0 and (n_numeric / n_total) >= 0.5
end

-- Sort by `col` the one contiguous run of data rows that contains row
-- `idx`, the way `org-table-sort-lines` narrows to the region between the
-- nearest horizontal rules. Rows outside that run keep their positions.
-- Returns nil when `idx` is not a data row. dir = "asc" | "desc".
-- mode = "auto" | "numeric" | "alpha".
function M.sort(rows, col, dir, mode, idx)
  dir = dir or "asc"
  mode = mode or "auto"
  idx = idx or 1
  if not rows[idx] or rows[idx].sep or rows[idx].block then
    return nil
  end
  local from, to = idx, idx
  while rows[from - 1] and not rows[from - 1].sep and not rows[from - 1].block do
    from = from - 1
  end
  while rows[to + 1] and not rows[to + 1].sep and not rows[to + 1].block do
    to = to + 1
  end
  local out = clone_rows(rows)
  if to == from then
    return out
  end
  local slice = {}
  for k = from, to do
    slice[#slice + 1] = out[k]
  end
  local use_numeric = (mode == "numeric") or (mode == "auto" and detect_numeric_column(slice, col))
  table.sort(slice, function(a, b)
    local ca, cb = a.cells[col] or "", b.cells[col] or ""
    if use_numeric then
      return compare_numeric(ca, cb, dir)
    end
    return compare_alpha(ca, cb, dir)
  end)
  for k = 1, #slice do
    out[from + k - 1] = slice[k]
  end
  return out
end

-- Promote/demote a row to/from a "header" position. The exact effect
-- depends on dialect:
--   org / markdown — insert/remove a separator row immediately after.
--   jira           — flip the row's `header` flag (`||...||` rendering).
--   rst-grid       — insert/remove a `+===+...` border immediately after
--                    (re-marking the existing border as header_sep).
--   rst-simple     — insert/remove a `-----` dash row immediately after.
--   asciidoc       — no-op (asciidoc tables use `[%header]` block opts).
function M.promote_to_header(rows, idx, dialect)
  local out = clone_rows(rows)
  local r = out[idx]
  if not r or r.sep or r.block then
    return rows
  end
  if dialect == "jira" then
    r.header = true
    return out
  end
  if dialect == "asciidoc" then
    return rows
  end
  if dialect == "rst-grid" then
    -- The next row should be a border. Mark it as header_sep.
    local nxt = out[idx + 1]
    if nxt and nxt.sep then
      nxt.header_sep = true
    end
    return out
  end
  if dialect == "rst-simple" then
    -- Insert a dash-line separator immediately after.
    local nxt = out[idx + 1]
    if not (nxt and nxt.sep and nxt.header_sep) then
      table.insert(out, idx + 1, { cells = {}, sep = true, header_sep = true })
    end
    return out
  end
  -- pipe (org/markdown/any): insert a separator row.
  local cc = col_count(rows)
  local sep_cells = {}
  for _ = 1, cc do
    sep_cells[#sep_cells + 1] = (dialect == "markdown") and "---" or "-"
  end
  if not (out[idx + 1] and out[idx + 1].sep) then
    table.insert(out, idx + 1, { cells = sep_cells, sep = true })
  end
  return out
end

function M.demote_from_header(rows, idx, dialect)
  local out = clone_rows(rows)
  local r = out[idx]
  if not r then
    return rows
  end
  if dialect == "jira" then
    r.header = false
    return out
  end
  if dialect == "asciidoc" then
    return rows
  end
  if dialect == "rst-grid" then
    local nxt = out[idx + 1]
    if nxt and nxt.sep then
      nxt.header_sep = false
    end
    return out
  end
  if dialect == "rst-simple" then
    local nxt = out[idx + 1]
    if nxt and nxt.sep and nxt.header_sep then
      table.remove(out, idx + 1)
    end
    return out
  end
  -- pipe: drop the separator row immediately after.
  local nxt = out[idx + 1]
  if nxt and nxt.sep then
    table.remove(out, idx + 1)
  end
  return out
end

return M
