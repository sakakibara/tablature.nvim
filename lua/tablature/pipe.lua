-- Pipe tables: org, markdown / GFM / Pandoc-pipe, asciidoc, jira.
--
-- Shared structure:
--   | cell | cell |
--
-- Per-dialect quirks:
--   org        — separator rows are `|---+---|`. Column alignment follows
--                Emacs `org-table-align`: an `<l>` / `<r>` / `<c>` marker
--                cell fixes its column, otherwise a column right-aligns
--                when at least `org-table-number-fraction` of its
--                non-empty cells match `org-table-number-regexp`.
--   markdown   — separator row is `|---|`. Cells `:--`, `--:`, `:--:` in
--                the separator row set per-column alignment.
--   asciidoc   — pipe cells, but `|===` lines mark block boundaries and
--                are skipped; tables typically lack a separator row.
--   jira       — header rows use `||header||` instead of `|header|`. No
--                separator row. Mixing `||` and `|` rows is allowed.

local U = require("tablature.util")
local M = {}

local function is_pipe_line(s)
  return s and s:match("^%s*[|]") ~= nil
end

local function is_asciidoc_block(s)
  return s and s:match("^%s*|===+%s*$") ~= nil
end

-- Org is excluded: `org-table-align` reads `|===` as a data row holding the
-- cell `===`, and the org path matches Emacs byte for byte.
local function is_block_dialect(dialect)
  return dialect == "asciidoc" or dialect == "any"
end

local function is_jira_header(s)
  return s and s:match("^%s*||") ~= nil
end

-- Byte-level split — faster than gmatch on long lines because it avoids
-- pattern compilation per-call and keeps everything in tight numeric
-- loops that LuaJIT compiles well.
local PIPE = string.byte("|")
local BACKSLASH = string.byte("\\")

-- GFM escapes a literal pipe as `\|`, so a `|` counts as a delimiter only
-- when an even number of backslashes precedes it. Org has no such escape.
local function escaped_at(s, i)
  local n = 0
  local j = i - 1
  while j >= 1 and s:byte(j) == BACKSLASH do
    n = n + 1
    j = j - 1
  end
  return n % 2 == 1
end

local function split_pipe_cells(body, escapes)
  local cells = {}
  local n = #body
  local start = 1
  for i = 1, n do
    if body:byte(i) == PIPE and not (escapes and escaped_at(body, i)) then
      cells[#cells + 1] = U.trim(body:sub(start, i - 1))
      start = i + 1
    end
  end
  cells[#cells + 1] = U.trim(body:sub(start, n))
  return cells
end

local function has_pipe_escapes(dialect)
  return dialect == "markdown" or dialect == "any"
end

local function split_jira_cells(body)
  local cells = {}
  local n = #body
  local start = 1
  local i = 1
  while i <= n do
    if body:byte(i) == PIPE and body:byte(i + 1) == PIPE then
      cells[#cells + 1] = U.trim(body:sub(start, i - 1))
      start = i + 2
      i = i + 2
    else
      i = i + 1
    end
  end
  cells[#cells + 1] = U.trim(body:sub(start, n))
  return cells
end

local function strip_outer_pipes(txt, double, escapes)
  if double then
    return (txt:gsub("^%s*||", ""):gsub("||%s*$", ""))
  end
  local s = (txt:gsub("^%s*|", ""))
  if escapes then
    local head = s:match("^(.-)|%s*$")
    if head and escaped_at(s, #head + 1) then
      return s
    end
  end
  return (s:gsub("|%s*$", ""))
end

-- Org decides positionally, the way `org-table-to-lisp` does: a row is a
-- rule iff the character right after the leading `|` is `-`, so `| - |` is
-- a data cell there.
local function is_org_rule(txt)
  return txt:match("^%s*|%-") ~= nil
end

-- GFM has exactly one delimiter row and it follows the header, so the
-- content test only applies at that one position; anywhere else `| - | - |`
-- is data.
local function is_md_delimiter(cells)
  local has_dash = false
  for _, c in ipairs(cells) do
    if c ~= "" then
      if c:match("^:?%-+:?$") then
        has_dash = true
      else
        return false
      end
    end
  end
  return has_dash
end

local function is_separator_row(txt, cells, dialect, delim_pos)
  if dialect == "jira" or dialect == "asciidoc" then
    return false
  end
  if dialect == "org" then
    return is_org_rule(txt)
  end
  if dialect == "any" and is_org_rule(txt) then
    return true
  end
  return delim_pos and is_md_delimiter(cells)
end

local function alignment_from_org_marker_row(rows)
  if #rows < 2 then
    return nil
  end
  local r2 = rows[2]
  if r2.sep then
    return nil
  end
  local markers, has_marker = {}, false
  for i, c in ipairs(r2.cells) do
    if c == "" then
      markers[i] = "l"
    elseif c == "<l>" then
      markers[i] = "l"
      has_marker = true
    elseif c == "<r>" then
      markers[i] = "r"
      has_marker = true
    elseif c == "<c>" then
      markers[i] = "c"
      has_marker = true
    else
      return nil
    end
  end
  if not has_marker then
    return nil
  end
  return markers
end

-- Emacs `org-table-number-regexp`, split into the alternatives Lua
-- patterns can express. Emacs matches it with `case-fold-search` on, so
-- the letters accept either case.
local ORG_NUMBER_PATTERNS = {
  "^[<>]?[-+^.0-9]*%d[-+^.0-9eEdDxX()%%:]*$",
  "^[<>]?[-+]?0[xX][%x.]+$",
  "^[<>]?[-+]?%d+#[0-9a-zA-Z.]+$",
  "^[nN][aA][nN]$",
  "^[-+uU]?[iI][nN][fF]$",
}

local ORG_NUMBER_FRACTION = 0.5

local function is_org_number(cell)
  for _, p in ipairs(ORG_NUMBER_PATTERNS) do
    if cell:match(p) then
      return true
    end
  end
  return false
end

local function alignment_from_org_columns(rows, col_count)
  local markers = {}
  for c = 1, col_count do
    local fixed, numbers, non_empty = nil, 0, 0
    for _, r in ipairs(rows) do
      if not r.sep and not r.block then
        local cell = r.cells[c] or ""
        if cell ~= "" then
          local marker = cell:match("^<([lrcLRC])%d*>$")
          if marker then
            -- Emacs finds the marker case-insensitively but only knows the
            -- lowercase alignments, so an uppercase one pads as left.
            fixed = marker:match("[lrc]") or "l"
            break
          end
          non_empty = non_empty + 1
          if is_org_number(cell) then
            numbers = numbers + 1
          end
        end
      end
    end
    if fixed then
      markers[c] = fixed
    elseif numbers >= ORG_NUMBER_FRACTION * non_empty then
      markers[c] = "r"
    else
      markers[c] = "l"
    end
  end
  return markers
end

local function md_align_from_cell(cell)
  local left = cell:sub(1, 1) == ":"
  local right = cell:sub(-1) == ":"
  if left and right then
    return "c"
  elseif right then
    return "r"
  elseif left then
    return "l"
  end
  return nil
end

local function alignment_from_markdown_sep(rows)
  for _, r in ipairs(rows) do
    if r.sep then
      local markers, has_marker = {}, false
      for i, c in ipairs(r.cells) do
        markers[i] = md_align_from_cell(c)
        if c:find(":", 1, true) then
          has_marker = true
        end
      end
      if has_marker then
        return markers
      end
      return nil
    end
  end
  return nil
end

-- Returns the per-column alignment plus whether it came from a markdown
-- delimiter row, which is what decides how the separator is re-emitted.
local function detect_alignment(rows, dialect, col_count)
  if dialect == "markdown" then
    return alignment_from_markdown_sep(rows), true
  elseif dialect == "any" then
    local markers = alignment_from_org_marker_row(rows)
    if markers then
      return markers, false
    end
    return alignment_from_markdown_sep(rows), true
  elseif dialect == "org" then
    return alignment_from_org_columns(rows, col_count), false
  end
  return alignment_from_org_marker_row(rows), false
end

function M.is_table_line(s)
  return is_pipe_line(s)
end

function M.parse(buf_lines, line, opts)
  local dialect = opts.dialect or "org"
  if line < 1 or line > #buf_lines then
    return nil
  end
  if not is_pipe_line(buf_lines[line]) then
    return nil
  end

  local s = line
  while s > 1 and is_pipe_line(buf_lines[s - 1]) do
    s = s - 1
  end
  local e = line
  while e < #buf_lines and is_pipe_line(buf_lines[e + 1]) do
    e = e + 1
  end

  local indent = buf_lines[s]:match("^(%s*)|") or ""
  local escapes = has_pipe_escapes(dialect)
  local blocks = is_block_dialect(dialect)
  local rows = {}
  local pos = 0
  for i = s, e do
    local txt = buf_lines[i]
    if blocks and is_asciidoc_block(txt) then
      rows[#rows + 1] = { cells = {}, sep = true, raw = txt, block = true }
    elseif dialect == "jira" and is_jira_header(txt) then
      pos = pos + 1
      local body = strip_outer_pipes(txt, true)
      rows[#rows + 1] = {
        cells = split_jira_cells(body),
        sep = false,
        raw = txt,
        header = true,
      }
    else
      pos = pos + 1
      local body = strip_outer_pipes(txt, false, escapes)
      local cells = split_pipe_cells(body, escapes)
      rows[#rows + 1] = {
        cells = cells,
        sep = is_separator_row(txt, cells, dialect, pos == 2),
        raw = txt,
      }
    end
  end
  return {
    start_line = s,
    end_line = e,
    indent = indent,
    rows = rows,
    dialect = dialect,
    format = "pipe",
  }
end

-- Single pass: discover column count and per-column widths together.
-- Replaces two separate iterations.
local function col_count_and_widths(rows)
  local widths = {}
  local cc = 0
  for _, r in ipairs(rows) do
    if not r.sep and not r.block then
      local n = #r.cells
      if n > cc then
        cc = n
      end
      for c = 1, n do
        local w = U.display_width(r.cells[c])
        if not widths[c] or w > widths[c] then
          widths[c] = w
        end
      end
    end
  end
  if cc == 0 then
    cc = 1
  end
  for c = 1, cc do
    if not widths[c] or widths[c] < 1 then
      widths[c] = 1
    end
  end
  return cc, widths
end

local function emit_md_separator(widths, alignment, col_count)
  local parts = {}
  for c = 1, col_count do
    local a = alignment and alignment[c]
    local w = widths[c] + 2
    if a == "c" then
      parts[c] = ":" .. string.rep("-", math.max(1, w - 2)) .. ":"
    elseif a == "r" then
      parts[c] = string.rep("-", math.max(1, w - 1)) .. ":"
    elseif a == "l" then
      parts[c] = ":" .. string.rep("-", math.max(1, w - 1))
    else
      parts[c] = string.rep("-", w)
    end
  end
  return parts
end

-- Only the first rule carries markdown's colons; a later one is an org rule
-- and would not parse back as a delimiter if it were written with them.
local function first_sep_index(rows)
  for i, r in ipairs(rows) do
    if r.sep and not r.block then
      return i
    end
  end
  return nil
end

local function emit_data_row(cells, widths, alignment, col_count)
  local parts = {}
  for c = 1, col_count do
    local cell = cells[c] or ""
    local a = alignment and (alignment[c] or "l") or "l"
    parts[c] = " " .. U.pad_aligned(cell, widths[c], a) .. " "
  end
  return parts
end

-- A table with nothing but hlines has no fields to size, so org takes the
-- column count from the crossings already in the first row.
local function org_crossing_count(rows)
  for _, r in ipairs(rows) do
    if not r.sep and not r.block then
      return nil
    end
  end
  local raw = rows[1] and rows[1].raw
  if not raw then
    return nil
  end
  local n = 1
  for _ in raw:gmatch("%+") do
    n = n + 1
  end
  return n
end

function M.align(rows, indent, opts)
  indent = indent or ""
  local dialect = opts.dialect or "org"
  local col_count, widths = col_count_and_widths(rows)
  if dialect == "org" then
    local n = org_crossing_count(rows)
    if n then
      col_count, widths = n, {}
      for c = 1, n do
        widths[c] = 1
      end
    end
  end
  local alignment, md_sep = detect_alignment(rows, dialect, col_count)
  local delim_row = md_sep and first_sep_index(rows) or nil

  local out = {}
  for ri, r in ipairs(rows) do
    if r.block then
      out[ri] = indent .. "|==="
      goto continue
    end
    if r.sep then
      local parts
      if ri == delim_row then
        parts = emit_md_separator(widths, alignment, col_count)
      else
        parts = {}
        for c = 1, col_count do
          parts[c] = string.rep("-", widths[c] + 2)
        end
      end
      local join = (dialect == "org") and "+" or "|"
      out[ri] = indent .. "|" .. table.concat(parts, join) .. "|"
    else
      local parts = emit_data_row(r.cells, widths, alignment, col_count)
      if dialect == "jira" and r.header then
        out[ri] = indent .. "||" .. table.concat(parts, "||") .. "||"
      else
        out[ri] = indent .. "|" .. table.concat(parts, "|") .. "|"
      end
    end
    ::continue::
  end
  return out
end

M._is_table_line = is_pipe_line

return M
