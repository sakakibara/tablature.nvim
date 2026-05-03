-- Pipe tables: org, markdown / GFM / Pandoc-pipe, asciidoc, jira.
--
-- Shared structure:
--   | cell | cell |
--
-- Per-dialect quirks:
--   org        — separator rows are `|---+---|`. Optional alignment row
--                with `<l>` / `<r>` / `<c>` markers in row 2.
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

local function is_jira_header(s)
  return s and s:match("^%s*||") ~= nil
end

-- Byte-level split — faster than gmatch on long lines because it avoids
-- pattern compilation per-call and keeps everything in tight numeric
-- loops that LuaJIT compiles well.
local PIPE = string.byte("|")

local function split_pipe_cells(body)
  local cells = {}
  local n = #body
  local start = 1
  for i = 1, n do
    if body:byte(i) == PIPE then
      cells[#cells + 1] = U.trim(body:sub(start, i - 1))
      start = i + 1
    end
  end
  cells[#cells + 1] = U.trim(body:sub(start, n))
  return cells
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

local function strip_outer_pipes(txt, double)
  if double then
    return (txt:gsub("^%s*||", ""):gsub("||%s*$", ""))
  end
  return (txt:gsub("^%s*|", ""):gsub("|%s*$", ""))
end

local function is_separator_cells(cells, dialect)
  local has_dash = false
  for _, c in ipairs(cells) do
    if c == "" then
      -- empty: ok
    elseif dialect == "markdown" or dialect == "any" then
      if c:match("^:?%-+:?$") then
        has_dash = true
      elseif c:match("^[%-+]+$") then
        has_dash = true
      else
        return false
      end
    elseif dialect == "jira" or dialect == "asciidoc" then
      return false
    else
      if c:match("^[%-+]+$") then
        has_dash = true
      else
        return false
      end
    end
  end
  return has_dash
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
  return "l"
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

local function detect_alignment(rows, dialect)
  if dialect == "markdown" then
    return alignment_from_markdown_sep(rows)
  elseif dialect == "any" then
    return alignment_from_org_marker_row(rows) or alignment_from_markdown_sep(rows)
  end
  return alignment_from_org_marker_row(rows)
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
  local rows = {}
  for i = s, e do
    local txt = buf_lines[i]
    if dialect == "asciidoc" and is_asciidoc_block(txt) then
      rows[#rows + 1] = { cells = {}, sep = true, raw = txt, block = true }
    elseif dialect == "jira" and is_jira_header(txt) then
      local body = strip_outer_pipes(txt, true)
      rows[#rows + 1] = {
        cells = split_jira_cells(body),
        sep = false,
        raw = txt,
        header = true,
      }
    else
      local body = strip_outer_pipes(txt, false)
      local cells = split_pipe_cells(body)
      rows[#rows + 1] = {
        cells = cells,
        sep = is_separator_cells(cells, dialect),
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
    local a = alignment and alignment[c] or "l"
    local w = widths[c] + 2
    if a == "c" then
      parts[c] = ":" .. string.rep("-", math.max(1, w - 2)) .. ":"
    elseif a == "r" then
      parts[c] = string.rep("-", math.max(1, w - 1)) .. ":"
    elseif a == "l" and alignment then
      parts[c] = ":" .. string.rep("-", math.max(1, w - 1))
    else
      parts[c] = string.rep("-", w)
    end
  end
  return parts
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

function M.align(rows, indent, opts)
  indent = indent or ""
  local dialect = opts.dialect or "org"
  local col_count, widths = col_count_and_widths(rows)
  local alignment = detect_alignment(rows, dialect)

  local out = {}
  for ri, r in ipairs(rows) do
    if r.block then
      out[ri] = indent .. "|==="
      goto continue
    end
    if r.sep then
      local parts
      if dialect == "markdown" then
        parts = emit_md_separator(widths, alignment, col_count)
      else
        parts = {}
        for c = 1, col_count do
          parts[c] = string.rep("-", widths[c] + 2)
        end
      end
      out[ri] = indent .. "|" .. table.concat(parts, "|") .. "|"
    elseif dialect == "org" and alignment and ri == 2 then
      local parts = {}
      for c = 1, col_count do
        parts[c] = " " .. U.pad_to(r.cells[c] or "", widths[c]) .. " "
      end
      out[ri] = indent .. "|" .. table.concat(parts, "|") .. "|"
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
