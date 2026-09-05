-- CSV / TSV import + export. Imports build a parsed-table structure
-- (rows / cells) suitable for handing to tablature.align(); exports walk
-- a parsed table and emit RFC 4180-friendly text.

local U = require("tablature.util")

local M = {}

-- Parse a CSV/TSV string into rows. opts.delim defaults to "," for CSV
-- and "\t" for TSV (use M.parse_tsv).
--
-- Records and fields come off the same scan, so the two layers cannot
-- disagree about where a quoted field is: a quote only opens one when it
-- is the field's first character, and a newline only ends a record
-- outside one. That leaves an inches mark in an unquoted field literal.
function M.parse_csv(text, opts)
  opts = opts or {}
  local delim = opts.delim or ","
  local rows = {}
  local i, n = 1, #text

  local function eol_len()
    local c = text:sub(i, i)
    if c == "\r" and text:sub(i + 1, i + 1) == "\n" then
      return 2
    end
    return c == "\n" and 1 or 0
  end

  while i <= n do
    local row = {}
    if eol_len() == 0 then
      while true do
        local parts = {}
        if text:sub(i, i) == '"' then
          i = i + 1
          while i <= n do
            local q = text:find('"', i, true)
            if not q then
              parts[#parts + 1] = text:sub(i)
              i = n + 1
              break
            end
            parts[#parts + 1] = text:sub(i, q - 1)
            if text:sub(q + 1, q + 1) == '"' then
              parts[#parts + 1] = '"'
              i = q + 2
            else
              i = q + 1
              break
            end
          end
        end
        local from = i
        while i <= n and text:sub(i, i) ~= delim and eol_len() == 0 do
          i = i + 1
        end
        parts[#parts + 1] = text:sub(from, i - 1)
        row[#row + 1] = table.concat(parts)
        if text:sub(i, i) == delim then
          i = i + 1
        else
          break
        end
      end
    end
    rows[#rows + 1] = row
    i = i + eol_len()
  end
  return rows
end

function M.parse_tsv(text)
  return M.parse_csv(text, { delim = "\t" })
end

local function supports_multiline(dialect)
  return dialect == "rst-grid"
end

local function supports_spans(dialect)
  return dialect == "rst-grid" or dialect == "rst-simple"
end

local function spans_columns(r)
  if not r.col_spans then
    return false
  end
  for _, sp in pairs(r.col_spans) do
    if sp > 1 then
      return true
    end
  end
  return false
end

local function flatten(s)
  if type(s) ~= "string" or not s:find("\n", 1, true) then
    return s
  end
  return (s:gsub("%s*\n%s*", "; "))
end

-- Every dialect marks a header its own way: org and markdown with a rule
-- row, rst-grid with a `+===+` border, rst-simple with a border line, jira
-- by doubling the pipes on the row itself, asciidoc not at all. `data` is
-- the data rows in order and `seps[i]` says a rule follows row i, carrying
-- the source's own border row where there is one.
local function build_rows(data, seps, dialect)
  local first_sep
  for i = 1, #data do
    if seps[i] and not first_sep then
      first_sep = i
    end
  end
  local ml = supports_multiline(dialect)
  local spans = supports_spans(dialect)
  -- Markdown and rst-simple can only mark the header. A rule drawn between
  -- two body rows reads back as a row of dashes there, so only org and
  -- rst-grid keep the source's interior rules.
  local interior_rules = dialect == "org" or dialect == "any" or dialect == "rst-grid"
  local function data_row(src)
    local r = U.deep_copy(src)
    r.sep = false
    r.block = nil
    r.header = nil
    if not ml then
      for i, v in ipairs(r.cells) do
        r.cells[i] = flatten(v)
      end
    end
    if not spans then
      r.col_spans = nil
    end
    return r
  end

  local rows = {}
  if dialect == "jira" then
    for i, row in ipairs(data) do
      local r = data_row(row)
      r.header = first_sep ~= nil and i <= first_sep
      rows[i] = r
    end
    return rows
  end
  if dialect == "asciidoc" then
    rows[1] = { cells = {}, sep = true, block = true }
    for _, row in ipairs(data) do
      rows[#rows + 1] = data_row(row)
    end
    rows[#rows + 1] = { cells = {}, sep = true, block = true }
    return rows
  end
  if dialect == "rst-simple" then
    rows[1] = { cells = {}, sep = true, top = true, sep_char = "=" }
  end
  for i, row in ipairs(data) do
    local r = data_row(row)
    rows[#rows + 1] = r
    -- A simple table encodes a row's column grouping in the `-` rule drawn
    -- under it; without one the cell is re-read split at a column boundary.
    if dialect == "rst-simple" and spans_columns(r) then
      rows[#rows + 1] = {
        cells = {},
        sep = true,
        sep_char = "-",
        col_spans = U.deep_copy(r.col_spans),
      }
    end
    -- Markdown's delimiter is not a rule that can sit wherever the source
    -- drew one: it belongs on line two, and a table without it is a
    -- paragraph.
    if dialect == "markdown" then
      if i == 1 then
        local sep_cells = {}
        for c = 1, #r.cells do
          sep_cells[c] = "---"
        end
        rows[#rows + 1] = { cells = sep_cells, sep = true, header_sep = true }
      end
    else
      local src_sep = seps[i]
      if src_sep and i < #data and (interior_rules or i == first_sep) then
        local b
        -- A grid border whose segments are not all rules is where a cell
        -- spanning rows is recorded, so it crosses over as it stands.
        if spans and type(src_sep) == "table" and src_sep.seg_kind then
          b = U.deep_copy(src_sep)
          b.sep = true
        else
          local sep_cells = {}
          for c = 1, #r.cells do
            sep_cells[c] = "-"
          end
          b = {
            cells = sep_cells,
            sep = true,
            sep_char = (dialect == "rst-simple") and "=" or nil,
          }
        end
        b.header_sep = (i == first_sep) or nil
        rows[#rows + 1] = b
      end
    end
  end
  if dialect == "rst-simple" then
    rows[#rows + 1] = { cells = {}, sep = true, bottom = true, sep_char = "=" }
  end
  return rows
end

-- Convert a list of {cell, cell, ...} rows into a parsed-table structure
-- compatible with tablature.align(). opts.dialect names the target so the
-- header is marked the way that dialect marks one.
function M.rows_from_cells(cells_grid, opts)
  opts = opts or {}
  local seps = {}
  if opts.header ~= false and #cells_grid > 1 then
    seps[1] = true
  end
  local data = {}
  for i, cells in ipairs(cells_grid) do
    data[i] = { cells = cells }
  end
  return build_rows(data, seps, opts.dialect)
end

local function csv_quote(s, delim)
  if s:find('[\r\n"' .. delim .. "]") then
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
  if target_dialect == "rst-grid" then
    target_mod = require("tablature.grid")
  elseif target_dialect == "rst-simple" then
    target_mod = require("tablature.simple")
  else
    target_mod = require("tablature.pipe")
  end

  -- The source's own borders and block delimiters are structure, not
  -- content: only the rules between data rows survive the crossing, and
  -- they are re-emitted in the target's idiom.
  local data, seps, header_rows = {}, {}, nil
  for _, r in ipairs(t.rows) do
    if not r.block then
      if r.sep then
        if #data > 0 then
          seps[#data] = r
        end
      else
        data[#data + 1] = r
        if r.header then
          header_rows = #data
        end
      end
    end
  end
  if not next(seps) and header_rows then
    seps[header_rows] = true
  end

  local rows = build_rows(data, seps, target_dialect)
  return target_mod.align(rows, t.indent or "", { dialect = target_dialect })
end

return M
