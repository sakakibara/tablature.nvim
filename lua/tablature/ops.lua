-- Pure transforms over a parsed table's `rows`. Each function mutates a
-- shallow clone or the input list in place and returns it; the public
-- buffer-aware versions in init.lua call parse → op → align → set_lines.

local M = {}

local function clone_row(r)
  local cells = {}
  for i, c in ipairs(r.cells) do
    cells[i] = c
  end
  return {
    cells = cells,
    sep = r.sep,
    raw = r.raw,
    block = r.block,
    header = r.header,
    header_sep = r.header_sep,
    top = r.top,
    bottom = r.bottom,
  }
end

local function clone_rows(rows)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = clone_row(r)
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

function M.delete_row(rows, idx)
  if rows[idx] and (rows[idx].sep or rows[idx].block) then
    return rows
  end
  local out = clone_rows(rows)
  table.remove(out, idx)
  return out
end

function M.move_row_up(rows, idx)
  local prev = next_data_index(rows, idx, -1)
  if not prev then
    return nil
  end
  local out = clone_rows(rows)
  out[idx], out[prev] = out[prev], out[idx]
  return out
end

function M.move_row_down(rows, idx)
  local nxt = next_data_index(rows, idx, 1)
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

-- Sort data rows in [from..to] by `col`. Header rows and separator rows
-- are kept in place; only contiguous runs of data rows between them are
-- sorted. dir = "asc" | "desc". mode = "auto" | "numeric" | "alpha".
function M.sort(rows, col, dir, mode)
  dir = dir or "asc"
  mode = mode or "auto"
  local out = clone_rows(rows)
  local i = 1
  while i <= #out do
    if out[i].sep or out[i].block then
      i = i + 1
    else
      local j = i
      while out[j + 1] and not out[j + 1].sep and not out[j + 1].block do
        j = j + 1
      end
      if j > i then
        local slice = {}
        for k = i, j do
          slice[#slice + 1] = out[k]
        end
        local use_numeric = (mode == "numeric")
          or (mode == "auto" and detect_numeric_column(slice, col))
        table.sort(slice, function(a, b)
          local ca, cb = a.cells[col] or "", b.cells[col] or ""
          if use_numeric then
            return compare_numeric(ca, cb, dir)
          end
          return compare_alpha(ca, cb, dir)
        end)
        for k = 1, #slice do
          out[i + k - 1] = slice[k]
        end
      end
      i = j + 1
    end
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
