-- CSV / TSV import + export. Imports build a parsed-table structure
-- (rows / cells) suitable for handing to tablature.align(); exports walk
-- a parsed table and emit RFC 4180-friendly text.

local M = {}

local function parse_csv_line(line, delim)
  local cells = {}
  local i, n = 1, #line
  while i <= n do
    local cell, j
    if line:sub(i, i) == '"' then
      cell = ""
      i = i + 1
      while i <= n do
        local ch = line:sub(i, i)
        if ch == '"' then
          if line:sub(i + 1, i + 1) == '"' then
            cell = cell .. '"'
            i = i + 2
          else
            i = i + 1
            break
          end
        else
          cell = cell .. ch
          i = i + 1
        end
      end
      -- skip optional whitespace then delim
      while i <= n and line:sub(i, i) == " " do
        i = i + 1
      end
      if line:sub(i, i) == delim then
        i = i + 1
      end
    else
      j = line:find(delim, i, true) or (n + 1)
      cell = line:sub(i, j - 1)
      i = j + 1
    end
    cells[#cells + 1] = cell
  end
  -- An empty trailing field (line ends with delim) means an extra cell.
  if #line > 0 and line:sub(-1) == delim then
    cells[#cells + 1] = ""
  end
  return cells
end

-- Parse a CSV/TSV string into rows. opts.delim defaults to "," for CSV
-- and "\t" for TSV (use M.parse_tsv).
function M.parse_csv(text, opts)
  opts = opts or {}
  local delim = opts.delim or ","
  local rows = {}
  -- Split on \n but respect \n inside quoted fields.
  local i, n, line, in_quote = 1, #text, "", false
  while i <= n do
    local c = text:sub(i, i)
    if c == '"' then
      in_quote = not in_quote
      line = line .. c
    elseif c == "\n" and not in_quote then
      rows[#rows + 1] = parse_csv_line(line, delim)
      line = ""
    elseif c == "\r" and not in_quote and text:sub(i + 1, i + 1) == "\n" then
      rows[#rows + 1] = parse_csv_line(line, delim)
      line = ""
      i = i + 1
    else
      line = line .. c
    end
    i = i + 1
  end
  if line ~= "" then
    rows[#rows + 1] = parse_csv_line(line, delim)
  end
  return rows
end

function M.parse_tsv(text)
  return M.parse_csv(text, { delim = "\t" })
end

-- Convert a list of {cell, cell, ...} rows into a parsed-table structure
-- compatible with tablature.align().
function M.rows_from_cells(cells_grid, opts)
  opts = opts or {}
  local with_header = opts.header ~= false
  local rows = {}
  for i, row_cells in ipairs(cells_grid) do
    rows[#rows + 1] = { cells = row_cells, sep = false }
    if with_header and i == 1 and #cells_grid > 1 then
      local sep_cells = {}
      for _ = 1, #row_cells do
        sep_cells[#sep_cells + 1] = "-"
      end
      rows[#rows + 1] = { cells = sep_cells, sep = true }
    end
  end
  return rows
end

local function csv_quote(s, delim)
  if s:find('[\n"' .. delim .. "]") then
    return '"' .. s:gsub('"', '""') .. '"'
  end
  return s
end

-- Serialise a parsed-table's rows to CSV/TSV text. Skips separator rows
-- and asciidoc block rows.
function M.to_csv(rows, opts)
  opts = opts or {}
  local delim = opts.delim or ","
  local n_cols = 0
  for _, r in ipairs(rows) do
    if not r.sep and not r.block and #r.cells > n_cols then
      n_cols = #r.cells
    end
  end
  local lines = {}
  for _, r in ipairs(rows) do
    if not r.sep and not r.block then
      local fields = {}
      for c = 1, n_cols do
        fields[c] = csv_quote(r.cells[c] or "", delim)
      end
      lines[#lines + 1] = table.concat(fields, delim)
    end
  end
  return table.concat(lines, "\n")
end

function M.to_tsv(rows)
  return M.to_csv(rows, { delim = "\t" })
end

-- Convert a parsed table from one dialect to another. Returns a list of
-- buffer lines in the target dialect. Multi-line cells (rst-grid only)
-- are flattened with `; ` when the target dialect doesn't support them.
function M.convert(t, target_dialect)
  local target_mod
  local target_supports_multiline = false
  if target_dialect == "rst-grid" then
    target_mod = require("tablature.grid")
    target_supports_multiline = true
  elseif target_dialect == "rst-simple" then
    target_mod = require("tablature.simple")
  else
    target_mod = require("tablature.pipe")
  end

  local function flatten(s)
    if type(s) ~= "string" or not s:find("\n", 1, true) then
      return s
    end
    return (s:gsub("%s*\n%s*", "; "))
  end

  -- Strip dialect-specific row markers when crossing pipe<->grid<->simple.
  local clean_rows = {}
  for _, r in ipairs(t.rows) do
    if not r.block then
      local cells = {}
      for i, v in ipairs(r.cells) do
        cells[i] = target_supports_multiline and v or flatten(v)
      end
      clean_rows[#clean_rows + 1] = {
        cells = cells,
        sep = r.sep,
        header_sep = r.header_sep,
        header = r.header,
      }
    end
  end

  return target_mod.align(clean_rows, t.indent or "", { dialect = target_dialect })
end

return M
