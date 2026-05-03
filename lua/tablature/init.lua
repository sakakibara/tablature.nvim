-- tablature.nvim — pipe / grid / simple table re-alignment for Neovim.
--
-- Supported dialects (set via opts.dialect):
--
--   org         — `| a |--+--| b |` with optional `<l>` / `<r>` / `<c>`
--                 alignment markers in row 2.       (default)
--   markdown    — `| a |---| b |` with `:--`, `--:`, `:--:` per-column
--                 alignment in the separator row. (GFM, Pandoc-pipe.)
--   asciidoc    — pipe cells with `|===` block delimiters at the top and
--                 bottom of the table.
--   jira        — `||header||` rows, `|cell|` for data, no separator row.
--   rst-grid    — Pandoc/RST grid tables: `+---+---+` borders alternating
--                 with `| cell | cell |` data rows. `+===+===+` marks the
--                 header. Single-line cells only.
--   rst-simple  — Pandoc/RST simple tables: space-aligned cells inside
--                 `=====  =====` separators at the top, optionally below
--                 the header (`-----  -----`), and at the bottom.
--   any         — autodetect (pipe / grid / simple); falls back to org.
--
-- See README.md / :h tablature for the public API and setup recipe.

local pipe = require("tablature.pipe")
local grid = require("tablature.grid")
local simple = require("tablature.simple")
local ops = require("tablature.ops")

local M = {}

local DIALECTS = {
  org = pipe,
  markdown = pipe,
  asciidoc = pipe,
  jira = pipe,
  any = pipe,
  ["rst-grid"] = grid,
  ["rst-simple"] = simple,
}

local function module_for(buf_lines, line, opts)
  local d = opts.dialect
  if d == "any" or d == nil then
    if line >= 1 and line <= #buf_lines then
      local probe = buf_lines[line]
      if grid._is_border_line(probe) then
        return grid, "rst-grid"
      end
      if pipe._is_table_line(probe) then
        for _, off in ipairs({ -1, 1 }) do
          local n = buf_lines[line + off]
          if n and grid._is_border_line(n) then
            return grid, "rst-grid"
          end
        end
        return pipe, "any"
      end
      if simple._is_separator_line(probe) or simple._is_dash_line(probe) then
        return simple, "rst-simple"
      end
      for off = 1, 5 do
        local up, dn = buf_lines[line - off], buf_lines[line + off]
        if up and simple._is_separator_line(up) then
          return simple, "rst-simple"
        end
        if dn and simple._is_separator_line(dn) then
          return simple, "rst-simple"
        end
      end
    end
    return pipe, "any"
  end
  local mod = DIALECTS[d]
  if not mod then
    error("tablature: unknown dialect: " .. tostring(d), 2)
  end
  return mod, d
end

function M.parse(buf_lines, line, opts)
  opts = opts or {}
  if not buf_lines or line == nil then
    return nil
  end
  local mod, resolved = module_for(buf_lines, line, opts)
  local sub_opts = setmetatable({ dialect = resolved }, { __index = opts })
  return mod.parse(buf_lines, line, sub_opts)
end

function M.align(rows, indent, opts)
  opts = opts or {}
  local d = opts.dialect or "org"
  local mod = DIALECTS[d]
  if not mod then
    error("tablature: unknown dialect: " .. tostring(d), 2)
  end
  return mod.align(rows, indent or "", opts)
end

-- Read a parse-friendly slice around `lnum`. For small buffers we just
-- read everything (cheap, no offset bookkeeping); for big buffers we
-- read a window centred on the cursor. Returns (lines, line_offset)
-- where lines[1] corresponds to buffer line line_offset.
local READ_FULL_THRESHOLD = 8192
local READ_WINDOW = 4096

local function read_slice(bufnr, lnum)
  local total = vim.api.nvim_buf_line_count(bufnr)
  if total <= READ_FULL_THRESHOLD then
    return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), 1
  end
  local from = math.max(1, lnum - READ_WINDOW)
  local to = math.min(total, lnum + READ_WINDOW)
  return vim.api.nvim_buf_get_lines(bufnr, from - 1, to, false), from
end

-- Parse the table at `lnum` in buffer `bufnr`. Translates the parse
-- result's line numbers to be buffer-absolute. Falls back to a full-
-- buffer read if the table reaches the slice edge in a buffer larger
-- than the slice (rare — only when the table itself spans more than
-- READ_WINDOW × 2 lines).
local function parse_buffer(bufnr, lnum, opts)
  local lines, from = read_slice(bufnr, lnum)
  local local_lnum = lnum - from + 1
  local t = M.parse(lines, local_lnum, opts)
  if not t then
    return nil
  end
  if from > 1 then
    t.start_line = t.start_line + from - 1
    t.end_line = t.end_line + from - 1
  end
  local total = vim.api.nvim_buf_line_count(bufnr)
  local touches_top = (from > 1) and (t.start_line <= from)
  local touches_bot = (from + #lines - 1 < total) and (t.end_line >= from + #lines - 1)
  if touches_top or touches_bot then
    lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    t = M.parse(lines, lnum, opts)
  end
  return t
end

-- Fast predicate: is `line` inside a table? Reads only the current line
-- and (for rst-simple) walks up at most 50 cheap line reads — never the
-- full buffer. Designed to be cheap enough to call from a per-keypress
-- region-aware keymap.
function M.in_table(bufnr, line, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  line = line or vim.fn.line(".")
  opts = opts or {}
  local cur = vim.api.nvim_buf_get_lines(bufnr, line - 1, line, false)[1]
  if not cur then
    return false
  end
  if pipe._is_table_line(cur) then
    return true
  end
  if grid._is_border_line(cur) then
    return true
  end
  if simple._is_separator_line(cur) or simple._is_dash_line(cur) then
    return true
  end
  -- rst-simple: cursor may be on a data row inside a `=====` band. Walk
  -- up at most 50 lines for a separator; bail on blank/eof.
  for off = 1, 50 do
    local up = vim.api.nvim_buf_get_lines(bufnr, line - 1 - off, line - off, false)[1]
    if not up or up:match("^%s*$") then
      break
    end
    if simple._is_separator_line(up) then
      return true
    end
    if pipe._is_table_line(up) or grid._is_border_line(up) then
      return false
    end
  end
  return false
end

function M.realign(bufnr, line, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  line = line or vim.fn.line(".")
  opts = opts or {}
  if not M.in_table(bufnr, line, opts) then
    return false
  end
  local t = parse_buffer(bufnr, line, opts)
  if not t then
    return false
  end
  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(t.rows, t.indent, sub_opts)
  vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  return true
end

local function cursor_to_cell(line_text, col_0_based, format)
  if format == "simple" or format == "grid" then
    -- Pipe-positioned for grid; column-range positioned for simple. Both
    -- use a heuristic: scan delimiters on this line.
    local delim = (format == "grid") and "|" or nil
    if delim then
      local positions = {}
      for i = 1, #line_text do
        if line_text:sub(i, i) == delim then
          positions[#positions + 1] = i - 1
        end
      end
      if #positions < 2 then
        return nil
      end
      for k = 1, #positions - 1 do
        if col_0_based >= positions[k] and col_0_based < positions[k + 1] then
          return k
        end
      end
      return #positions - 1
    end
    -- simple: count whitespace runs before col
    local cell = 1
    local in_space, prev_in_space = false, false
    local seen_word = false
    for i = 1, math.min(col_0_based + 1, #line_text) do
      local c = line_text:sub(i, i)
      in_space = (c == " " or c == "\t")
      if not in_space then
        seen_word = true
      end
      if not in_space and prev_in_space and seen_word and i > 1 then
        cell = cell + 1
      end
      prev_in_space = in_space
    end
    return cell
  end
  local positions = {}
  for i = 1, #line_text do
    if line_text:sub(i, i) == "|" then
      positions[#positions + 1] = i - 1
    end
  end
  if #positions < 2 then
    return nil
  end
  for k = 1, #positions - 1 do
    if col_0_based >= positions[k] and col_0_based < positions[k + 1] then
      return k
    end
  end
  return #positions - 1
end

local function cell_content_col(line_text, target_cell, format)
  if format == "grid" or format ~= "simple" then
    local delim = "|"
    local pipe_count = 0
    for i = 1, #line_text do
      if line_text:sub(i, i) == delim then
        pipe_count = pipe_count + 1
        if pipe_count == target_cell then
          return i
        end
      end
    end
    return 0
  end
  -- simple: skip target_cell-1 whitespace runs
  local cell, prev_space, seen_word = 1, true, false
  for i = 1, #line_text do
    local c = line_text:sub(i, i)
    local is_space = (c == " " or c == "\t")
    if not is_space then
      seen_word = true
    end
    if not is_space and prev_space and seen_word then
      if cell == target_cell then
        return i - 1
      end
      if cell ~= 1 or i ~= 1 then
        cell = cell + 1
      end
    end
    prev_space = is_space
  end
  return 0
end

local function col_count_of(rows)
  local cc = 0
  for _, r in ipairs(rows) do
    if not r.sep and not r.block and #r.cells > cc then
      cc = #r.cells
    end
  end
  return cc > 0 and cc or 1
end

-- Used to skip a no-op nvim_buf_set_lines that would otherwise create a
-- bogus undo step. Returns true iff every element of `a` and `b` is the
-- same string at the same index.
local function _lines_equal(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

local function find_data_row(rows, idx, dir)
  local i = idx + dir
  while rows[i] do
    if not rows[i].sep and not rows[i].block then
      return i
    end
    i = i + dir
  end
  return nil
end

function M.tab(bufnr, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  opts = opts or {}
  local lnum = vim.fn.line(".")
  local col = vim.fn.col(".") - 1
  if not M.in_table(bufnr, lnum, opts) then
    return false
  end
  local t = parse_buffer(bufnr, lnum, opts)
  if not t then
    return false
  end

  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(t.rows, t.indent, sub_opts)
  -- Skip the buf_set_lines if the realigned content is identical to what's
  -- already in the buffer — otherwise pure-navigation Tabs (cursor moves
  -- between cells, no edit) accumulate undo steps for a no-op replacement.
  local existing = vim.api.nvim_buf_get_lines(bufnr, t.start_line - 1, t.end_line, false)
  if not _lines_equal(existing, new_lines) then
    vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  end

  local row_idx = lnum - t.start_line + 1
  if row_idx < 1 or row_idx > #t.rows then
    row_idx = 1
  end
  local cur_row = t.rows[row_idx]
  if cur_row and (cur_row.sep or cur_row.block) then
    local nxt = find_data_row(t.rows, row_idx, 1)
    if not nxt then
      return true
    end
    row_idx = nxt
  end
  local cur_line = new_lines[row_idx] or ""
  local cur_cell = cursor_to_cell(cur_line, col, t.format) or 1
  local col_count = col_count_of(t.rows)

  local target_row, target_cell
  if cur_cell < col_count then
    target_row, target_cell = row_idx, cur_cell + 1
  else
    local nxt = find_data_row(t.rows, row_idx, 1)
    if nxt then
      target_row, target_cell = nxt, 1
    else
      if t.format == "pipe" then
        local empty = { cells = {}, sep = false }
        for _ = 1, col_count do
          empty.cells[#empty.cells + 1] = ""
        end
        t.rows[#t.rows + 1] = empty
        new_lines = M.align(t.rows, t.indent, sub_opts)
        -- Replace the table's range only — `t.end_line + 1` would also
        -- replace the line AFTER the table, clobbering it.
        vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
        target_row, target_cell = #t.rows, 1
      else
        return true
      end
    end
  end

  local target_lnum = t.start_line + target_row - 1
  local target_line = new_lines[target_row]
  local content_col = cell_content_col(target_line, target_cell, t.format)
  vim.api.nvim_win_set_cursor(0, { target_lnum, content_col + 1 })
  return true
end

function M.shift_tab(bufnr, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  opts = opts or {}
  local lnum = vim.fn.line(".")
  local col = vim.fn.col(".") - 1
  if not M.in_table(bufnr, lnum, opts) then
    return false
  end
  local t = parse_buffer(bufnr, lnum, opts)
  if not t then
    return false
  end

  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(t.rows, t.indent, sub_opts)
  -- Same no-op-undo guard as M.tab.
  local existing = vim.api.nvim_buf_get_lines(bufnr, t.start_line - 1, t.end_line, false)
  if not _lines_equal(existing, new_lines) then
    vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  end

  local row_idx = lnum - t.start_line + 1
  if row_idx < 1 or row_idx > #t.rows then
    row_idx = 1
  end
  local cur_row = t.rows[row_idx]
  if cur_row and (cur_row.sep or cur_row.block) then
    local prev = find_data_row(t.rows, row_idx, -1)
    if not prev then
      return false
    end
    row_idx = prev
  end
  local cur_line = new_lines[row_idx] or ""
  local cur_cell = cursor_to_cell(cur_line, col, t.format) or 1

  local target_row, target_cell
  if cur_cell > 1 then
    target_row, target_cell = row_idx, cur_cell - 1
  else
    local prev = find_data_row(t.rows, row_idx, -1)
    if not prev then
      return false
    end
    target_row = prev
    target_cell = #t.rows[target_row].cells
    if target_cell == 0 then
      target_cell = 1
    end
  end

  local target_lnum = t.start_line + target_row - 1
  local target_line = new_lines[target_row]
  local content_col = cell_content_col(target_line, target_cell, t.format)
  vim.api.nvim_win_set_cursor(0, { target_lnum, content_col + 1 })
  return true
end

-- Install buffer-local <Tab>/<S-Tab> + register `:TablatureRealign`.
--
-- When the cursor is in a table, <Tab> realigns and advances to the next
-- cell. When it is not, the keypress goes to opts.on_tab_fallback (and
-- opts.on_shift_tab_fallback) if provided, else a literal <Tab> is fed
-- back to the editor.
--
-- Users with an existing <Tab> handler (nvim-cmp, copilot, snippet
-- engines) should NOT call attach(); see README "Integration with
-- autocomplete" for the recommended pattern.
function M.attach(bufnr, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  opts = opts or {}

  local function feed_literal(key)
    vim.api.nvim_feedkeys(
      vim.api.nvim_replace_termcodes("<C-V>" .. key, true, false, true),
      "n",
      false
    )
  end

  vim.keymap.set({ "n", "i" }, "<Tab>", function()
    if M.tab(bufnr, opts) then
      return
    end
    if opts.on_tab_fallback then
      opts.on_tab_fallback()
    else
      feed_literal("<Tab>")
    end
  end, { buffer = bufnr, desc = "tablature: next cell / realign" })

  vim.keymap.set({ "n", "i" }, "<S-Tab>", function()
    if M.shift_tab(bufnr, opts) then
      return
    end
    if opts.on_shift_tab_fallback then
      opts.on_shift_tab_fallback()
    else
      feed_literal("<S-Tab>")
    end
  end, { buffer = bufnr, desc = "tablature: prev cell / realign" })
end

-- ---------------------------------------------------------------------------
-- Buffer-aware structural operations.
--
-- Each helper:
--   1. parses the table at `line` (defaults to cursor line),
--   2. delegates to ops.<name> to transform the parsed rows,
--   3. re-aligns and writes the new contents back to the buffer.
--
-- Returns true on success, false if the cursor isn't inside a table.

local function apply_op(bufnr, line, opts, fn)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  line = line or vim.fn.line(".")
  opts = opts or {}
  if not M.in_table(bufnr, line, opts) then
    return false, nil, nil
  end
  local t = parse_buffer(bufnr, line, opts)
  if not t then
    return false, nil, nil
  end

  local row_idx = line - t.start_line + 1
  local col_idx = nil
  if vim.api.nvim_get_current_buf() == bufnr then
    local cur_col = vim.fn.col(".") - 1
    local cur_line = vim.fn.getline(line) or ""
    col_idx = cursor_to_cell(cur_line, cur_col, t.format) or 1
  end

  local new_rows = fn(t.rows, row_idx, col_idx, t.dialect)
  if not new_rows then
    return false, t, row_idx
  end

  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(new_rows, t.indent, sub_opts)
  vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  return true, t, row_idx
end

function M.insert_row_below(bufnr, line, opts)
  local ok, t, row_idx = apply_op(bufnr, line, opts, function(rows, ri)
    return ops.insert_row_below(rows, ri)
  end)
  if ok and t and row_idx then
    vim.api.nvim_win_set_cursor(0, { t.start_line + row_idx, #(t.indent or "") + 2 })
  end
  return ok
end

function M.insert_row_above(bufnr, line, opts)
  local ok, t, row_idx = apply_op(bufnr, line, opts, function(rows, ri)
    return ops.insert_row_above(rows, ri)
  end)
  if ok and t and row_idx then
    vim.api.nvim_win_set_cursor(0, { t.start_line + row_idx - 1, #(t.indent or "") + 2 })
  end
  return ok
end

function M.delete_row(bufnr, line, opts)
  return (apply_op(bufnr, line, opts, function(rows, ri)
    return ops.delete_row(rows, ri)
  end))
end

function M.move_row_up(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, ri)
      return ops.move_row_up(rows, ri)
    end)
  )
end

function M.move_row_down(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, ri)
      return ops.move_row_down(rows, ri)
    end)
  )
end

function M.insert_column_left(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, _, ci)
      return ops.insert_column_left(rows, ci or 1)
    end)
  )
end

function M.insert_column_right(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, _, ci)
      return ops.insert_column_right(rows, ci or 1)
    end)
  )
end

function M.delete_column(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, _, ci)
      return ops.delete_column(rows, ci or 1)
    end)
  )
end

function M.move_column_left(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, _, ci)
      return ops.move_column_left(rows, ci or 1)
    end)
  )
end

function M.move_column_right(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, _, ci)
      return ops.move_column_right(rows, ci or 1)
    end)
  )
end

-- Sort the contiguous run of data rows containing `line` by the column
-- under the cursor (or opts.col).
--   opts.dir  = "asc" | "desc"        default: asc
--   opts.mode = "auto" | "numeric" | "alpha"  default: auto
function M.sort(bufnr, line, opts)
  opts = opts or {}
  local dir = opts.dir or "asc"
  local mode = opts.mode or "auto"
  return (
    apply_op(bufnr, line, opts, function(rows, _, ci)
      return ops.sort(rows, opts.col or ci or 1, dir, mode)
    end)
  )
end

function M.promote_to_header(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, ri, _, dialect)
      return ops.promote_to_header(rows, ri, dialect)
    end)
  )
end

function M.demote_from_header(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, ri, _, dialect)
      return ops.demote_from_header(rows, ri, dialect)
    end)
  )
end

-- Insert a new empty row below the current row and place the cursor at
-- the first cell. Useful for <CR> / <M-CR> bindings.
function M.cr(bufnr, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  opts = opts or {}
  local lnum = vim.fn.line(".")
  if not M.in_table(bufnr, lnum, opts) then
    return false
  end
  local t = parse_buffer(bufnr, lnum, opts)
  if not t then
    return false
  end

  local row_idx = lnum - t.start_line + 1
  if row_idx < 1 or row_idx > #t.rows then
    return false
  end
  local cur = t.rows[row_idx]
  if cur and (cur.sep or cur.block) then
    local nxt = find_data_row(t.rows, row_idx, 1)
    row_idx = nxt or row_idx
  end

  local new_rows = ops.insert_row_below(t.rows, row_idx)
  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(new_rows, t.indent, sub_opts)
  vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)

  local target_lnum = t.start_line + row_idx
  local target_line = new_lines[row_idx + 1] or ""
  local content_col = cell_content_col(target_line, 1, t.format)
  vim.api.nvim_win_set_cursor(0, { target_lnum, content_col + 1 })
  return true
end

-- ---------------------------------------------------------------------------
-- Cell-level UX

-- Copy the cell directly above the cursor cell into the cursor cell.
-- Mirrors org-table-copy-down (Emacs `S-RET`).
function M.copy_cell_down(bufnr, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  opts = opts or {}
  local lnum = vim.fn.line(".")
  local cur_col = vim.fn.col(".") - 1
  if not M.in_table(bufnr, lnum, opts) then
    return false
  end
  local t = parse_buffer(bufnr, lnum, opts)
  if not t then
    return false
  end

  local row_idx = lnum - t.start_line + 1
  local cur_line = vim.fn.getline(lnum) or ""
  local cell_idx = cursor_to_cell(cur_line, cur_col, t.format) or 1
  local prev = find_data_row(t.rows, row_idx, -1)
  if not prev then
    return false
  end

  local source = t.rows[prev].cells[cell_idx] or ""
  t.rows[row_idx].cells[cell_idx] = source

  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(t.rows, t.indent, sub_opts)
  vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  return true
end

-- Open the cell at the cursor in a floating popup (Emacs `C-c \``).
-- The popup is a single-line scratch buffer; <CR> writes back, <Esc>
-- cancels.
function M.edit_cell(bufnr, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  opts = opts or {}
  local lnum = vim.fn.line(".")
  local cur_col = vim.fn.col(".") - 1
  if not M.in_table(bufnr, lnum, opts) then
    return false
  end
  local t = parse_buffer(bufnr, lnum, opts)
  if not t then
    return false
  end

  local row_idx = lnum - t.start_line + 1
  local cell_idx = cursor_to_cell(vim.fn.getline(lnum) or "", cur_col, t.format) or 1
  local cell_text = (t.rows[row_idx] and t.rows[row_idx].cells[cell_idx]) or ""

  local pop = vim.api.nvim_create_buf(false, true)
  vim.bo[pop].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(pop, 0, -1, false, vim.split(cell_text, "\n"))
  local width = math.max(20, math.min(80, #cell_text + 6))
  local win = vim.api.nvim_open_win(pop, true, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = width,
    height = math.max(1, #vim.split(cell_text, "\n")),
    border = "rounded",
    style = "minimal",
    title = " edit cell ",
    title_pos = "center",
  })

  local closed = false
  local function close(write)
    if closed then
      return
    end
    closed = true
    if write and vim.api.nvim_buf_is_valid(pop) then
      local new_lines2 = vim.api.nvim_buf_get_lines(pop, 0, -1, false)
      local new_text = table.concat(new_lines2, "\n")
      t.rows[row_idx].cells[cell_idx] = new_text
      local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
      local out = M.align(t.rows, t.indent, sub_opts)
      vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, out)
    end
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
    -- bufhidden=wipe handles buffer cleanup automatically.
  end

  vim.keymap.set({ "n", "i" }, "<CR>", function()
    close(true)
  end, { buffer = pop })
  vim.keymap.set({ "n", "i" }, "<C-s>", function()
    close(true)
  end, { buffer = pop })
  vim.keymap.set({ "n", "i" }, "<Esc>", function()
    close(false)
  end, { buffer = pop })
  -- Catch any other path the user closes the window — :q, focus loss, etc.
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      close(false)
    end,
  })
  return true
end

-- Convert the table at the cursor to a different dialect, in place.
function M.convert(bufnr, line, target_dialect, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  line = line or vim.fn.line(".")
  opts = opts or {}
  if not M.in_table(bufnr, line, opts) then
    return false
  end
  local io_mod = require("tablature.io")
  local t = parse_buffer(bufnr, line, opts)
  if not t then
    return false
  end
  local out = io_mod.convert(t, target_dialect)
  vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, out)
  return true
end

-- Import a CSV/TSV file into the buffer at `line` as a `dialect`-style
-- table. opts.delim auto-detects from the file extension or argument.
function M.import_csv(bufnr, line, path, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  line = line or vim.fn.line(".")
  opts = opts or {}
  local io_mod = require("tablature.io")
  local f = io.open(path, "r")
  if not f then
    return false, "failed to open " .. path
  end
  local text = f:read("*a")
  f:close()
  local delim = opts.delim or (path:match("%.tsv$") and "\t") or ","
  local cells = io_mod.parse_csv(text, { delim = delim })
  local rows = io_mod.rows_from_cells(cells, opts)
  local target = opts.dialect or "org"
  local out = M.align(rows, "", { dialect = target })
  vim.api.nvim_buf_set_lines(bufnr, line - 1, line - 1, false, out)
  return true
end

-- Export the table at the cursor to CSV/TSV at `path`.
function M.export_csv(bufnr, line, path, opts)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  line = line or vim.fn.line(".")
  opts = opts or {}
  local io_mod = require("tablature.io")
  local t = parse_buffer(bufnr, line, opts)
  if not t then
    return false
  end
  local delim = opts.delim or (path:match("%.tsv$") and "\t") or ","
  local text = io_mod.to_csv(t.rows, { delim = delim })
  local f = io.open(path, "w")
  if not f then
    return false, "failed to write " .. path
  end
  f:write(text)
  f:close()
  return true
end

-- Public ops module — useful for tests and external callers that want
-- pure-function transforms without buffer side effects.
M.ops = ops
M.io = require("tablature.io")

-- ---------------------------------------------------------------------------
-- setup(): one-call wiring. Optional — every operation works without it.

local DEFAULT_FILETYPE_DIALECT = {
  org = "org",
  markdown = "markdown",
  rst = "any",
  asciidoc = "asciidoc",
}

-- Register a FileType autocmd that calls attach() with a per-filetype
-- dialect. Pass `opts.filetypes = {}` (empty list) to skip auto-attach
-- and use only the global :Tablature* commands.
--
-- Options:
--   opts.filetypes  list of filetypes to auto-attach to. Default:
--                   { "org", "markdown", "rst", "asciidoc" }
--   opts.dialects   per-filetype dialect override, e.g.
--                   { rst = "rst-grid" }
--   opts.attach     extra opts merged into every attach() call (e.g.
--                   { on_tab_fallback = ..., on_shift_tab_fallback = ... })
function M.setup(opts)
  opts = opts or {}
  local filetypes = opts.filetypes
  if filetypes == nil then
    filetypes = { "org", "markdown", "rst", "asciidoc" }
  end
  if #filetypes == 0 then
    return
  end

  local dialects = vim.tbl_extend("force", DEFAULT_FILETYPE_DIALECT, opts.dialects or {})
  local attach_opts = opts.attach or {}

  local group = vim.api.nvim_create_augroup("tablature", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = filetypes,
    callback = function(args)
      local ft = vim.bo[args.buf].filetype
      local merged = vim.tbl_extend("force", { dialect = dialects[ft] or "any" }, attach_opts)
      M.attach(args.buf, merged)
    end,
  })
end

return M
