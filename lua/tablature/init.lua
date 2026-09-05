-- tablature.nvim — pipe / grid / simple table re-alignment for Neovim.
--
-- Supported dialects (set via opts.dialect):
--
--   org         — `| a |--+--| b |`, aligned the way Emacs
--                 `org-table-align` does.           (default)
--   markdown    — `| a |---| b |` with `:--`, `--:`, `:--:` per-column
--                 alignment in the separator row. (GFM, Pandoc-pipe.)
--   asciidoc    — pipe cells with `|===` block delimiters at the top and
--                 bottom of the table.
--   jira        — `||header||` rows, `|cell|` for data, no separator row.
--   rst-grid    — Pandoc/RST grid tables: `+---+---+` borders alternating
--                 with `| cell | cell |` data rows. `+===+===+` marks the
--                 header. A cell may span lines, columns or rows.
--   rst-simple  — Pandoc/RST simple tables: space-aligned cells inside
--                 `=====  =====` separators at the top, optionally below
--                 the header, and at the bottom. A `-----  -----` rule
--                 groups the columns a cell above it spans.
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

-- Zero is Neovim's own shorthand for the current buffer, but it is truthy
-- in Lua, so it has to be resolved rather than defaulted around.
local function resolve_buf(bufnr)
  if not bufnr or bufnr == 0 then
    return vim.api.nvim_get_current_buf()
  end
  return bufnr
end

local function set_cursor(bufnr, lnum, col)
  local total = vim.api.nvim_buf_line_count(bufnr)
  lnum = math.max(1, math.min(lnum, total))
  vim.api.nvim_win_set_cursor(0, { lnum, math.max(0, col) })
end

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
    for _, r in ipairs(t.rows) do
      if r.first_line then
        r.first_line = r.first_line + from - 1
        r.last_line = r.last_line + from - 1
      end
    end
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
-- `opts` is accepted for signature symmetry with the operations and is
-- deliberately unused: the predicate detects the dialect from the line.
function M.in_table(bufnr, line, opts) -- luacheck: no unused args
  bufnr = resolve_buf(bufnr)
  line = line or vim.fn.line(".")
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
  -- up at most 50 lines for a separator, deciding what a blank line means
  -- with the same rule the parser uses so the two cannot disagree.
  local from = math.max(1, line - 50)
  local win = vim.api.nvim_buf_get_lines(bufnr, from - 1, line, false)
  for i = line - from + 1, 1, -1 do
    if simple._is_separator_line(win[i]) then
      return true
    end
    if pipe._is_table_line(win[i]) or grid._is_border_line(win[i]) then
      return false
    end
    if not simple._is_potential_data_line(win, i) then
      return false
    end
  end
  return false
end

function M.realign(bufnr, line, opts)
  bufnr = resolve_buf(bufnr)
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

-- Which parsed row covers buffer line `lnum`, and which buffer line does
-- parsed row `idx` start on? A grid row can span several buffer lines, so
-- neither is a plain offset from the table's first line.
local function row_at(t, lnum)
  for i, r in ipairs(t.rows) do
    if r.first_line and lnum >= r.first_line and lnum <= (r.last_line or r.first_line) then
      return i
    end
  end
  local idx = lnum - t.start_line + 1
  if idx < 1 or idx > #t.rows then
    return 1
  end
  return idx
end

local function row_lnum(t, idx)
  local r = t.rows[idx]
  if r and r.first_line then
    return r.first_line
  end
  return t.start_line + idx - 1
end

-- A rst-simple data line has no cell delimiter, so its column boundaries
-- come from a border line instead. Returns the 0-based column each cell
-- starts at.
local function simple_col_starts(border)
  local starts = {}
  local in_run = false
  for i = 1, #border do
    local c = border:sub(i, i)
    if c == "=" or c == "-" then
      if not in_run then
        starts[#starts + 1] = i - 1
        in_run = true
      end
    else
      in_run = false
    end
  end
  return starts
end

local function simple_border(lines)
  for _, l in ipairs(lines) do
    if simple._is_separator_line(l) or simple._is_dash_line(l) then
      return l
    end
  end
  return nil
end

-- Which cell of `line_text` holds the 0-based column `col_0_based`?
local function cursor_to_cell(t, line_text, col_0_based)
  if t.format == "simple" then
    local ranges = t.col_ranges or {}
    local cell = nil
    for i = 1, #ranges do
      if col_0_based + 1 >= ranges[i].start then
        cell = i
      end
    end
    return cell or 1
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

-- 0-based column of the first content character of `cell` on parsed row
-- `idx`, given `lines`, the table's buffer lines starting at t.start_line.
local function cell_content_col(t, lines, idx, cell)
  local line_text = lines[row_lnum(t, idx) - t.start_line + 1] or ""
  if t.format == "simple" then
    local starts = simple_col_starts(simple_border(lines) or line_text)
    return starts[cell] or 0
  end
  local seen = 0
  for i = 1, #line_text do
    if line_text:sub(i, i) == "|" then
      seen = seen + 1
      if seen == cell then
        return i + 1
      end
    end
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
  bufnr = resolve_buf(bufnr)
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

  -- The cell under the cursor has to be read off the line as it is now;
  -- realigning first would move the columns out from under `col`.
  local row_idx = row_at(t, lnum)
  local cur_row = t.rows[row_idx]
  local cur_cell
  if cur_row and (cur_row.sep or cur_row.block) then
    local nxt = find_data_row(t.rows, row_idx, 1)
    if not nxt then
      return true
    end
    row_idx, cur_cell = nxt, 0
  else
    local orig = vim.api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""
    cur_cell = cursor_to_cell(t, orig, col) or 1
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
        -- A trailing `|===` closes an asciidoc table, so the new row goes
        -- above it rather than outside the table.
        local at = #t.rows + 1
        while at > 1 and t.rows[at - 1].block do
          at = at - 1
        end
        table.insert(t.rows, at, empty)
        new_lines = M.align(t.rows, t.indent, sub_opts)
        -- Replace the table's range only — `t.end_line + 1` would also
        -- replace the line AFTER the table, clobbering it.
        vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
        target_row, target_cell = at, 1
      else
        return true
      end
    end
  end

  local target_lnum = row_lnum(t, target_row)
  set_cursor(bufnr, target_lnum, cell_content_col(t, new_lines, target_row, target_cell))
  return true
end

function M.shift_tab(bufnr, opts)
  bufnr = resolve_buf(bufnr)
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

  local row_idx = row_at(t, lnum)
  local cur_row = t.rows[row_idx]
  local cur_cell
  if cur_row and (cur_row.sep or cur_row.block) then
    local prev = find_data_row(t.rows, row_idx, -1)
    if not prev then
      return false
    end
    row_idx = prev
    cur_cell = #t.rows[row_idx].cells + 1
  else
    local orig = vim.api.nvim_buf_get_lines(bufnr, lnum - 1, lnum, false)[1] or ""
    cur_cell = cursor_to_cell(t, orig, col) or 1
  end

  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(t.rows, t.indent, sub_opts)
  -- Same no-op-undo guard as M.tab.
  local existing = vim.api.nvim_buf_get_lines(bufnr, t.start_line - 1, t.end_line, false)
  if not _lines_equal(existing, new_lines) then
    vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  end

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

  local target_lnum = row_lnum(t, target_row)
  set_cursor(bufnr, target_lnum, cell_content_col(t, new_lines, target_row, target_cell))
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
  bufnr = resolve_buf(bufnr)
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
  bufnr = resolve_buf(bufnr)
  line = line or vim.fn.line(".")
  opts = opts or {}
  if not M.in_table(bufnr, line, opts) then
    return false, nil, nil
  end
  local t = parse_buffer(bufnr, line, opts)
  if not t then
    return false, nil, nil
  end

  local row_idx = row_at(t, line)
  local col_idx = nil
  if vim.api.nvim_get_current_buf() == bufnr then
    local cur_col = vim.fn.col(".") - 1
    local cur_line = vim.fn.getline(line) or ""
    col_idx = cursor_to_cell(t, cur_line, cur_col) or 1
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

-- How many data rows of `rows` are at or above `idx`? Aligning can add
-- separator rows (a grid table grows a border between two data rows), so a
-- row survives a rewrite by its data-row ordinal, not by its index.
local function data_ordinal(rows, idx)
  local n = 0
  for i = 1, math.min(idx, #rows) do
    if not rows[i].sep and not rows[i].block then
      n = n + 1
    end
  end
  return n
end

-- Park the cursor on cell `cell` (default the first) of the `ordinal`th
-- data row of the table at `anchor`, re-reading it so the row's buffer
-- lines are current.
local function goto_data_row(bufnr, anchor, opts, ordinal, cell)
  bufnr = resolve_buf(bufnr)
  if vim.api.nvim_get_current_buf() ~= bufnr then
    return
  end
  local total = vim.api.nvim_buf_line_count(bufnr)
  local t = parse_buffer(bufnr, math.max(1, math.min(anchor, total)), opts)
  if not t then
    return
  end
  local idx, n = #t.rows, 0
  for i, r in ipairs(t.rows) do
    if not r.sep and not r.block then
      n = n + 1
      if n == ordinal then
        idx = i
        break
      end
    end
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, t.start_line - 1, t.end_line, false)
  set_cursor(bufnr, row_lnum(t, idx), cell_content_col(t, lines, idx, cell or 1))
end

-- Park the cursor on cell `cell` of whatever row of the table at `anchor`
-- holds line `lnum`.  Used by the column ops, which leave every row where
-- it was and only shift the cursor sideways onto the moved column.
local function goto_cell_on_line(bufnr, anchor, opts, lnum, cell)
  bufnr = resolve_buf(bufnr)
  if vim.api.nvim_get_current_buf() ~= bufnr then
    return
  end
  local total = vim.api.nvim_buf_line_count(bufnr)
  local t = parse_buffer(bufnr, math.max(1, math.min(anchor, total)), opts)
  if not t then
    return
  end
  local idx = row_at(t, math.max(1, math.min(lnum, total)))
  local lines = vim.api.nvim_buf_get_lines(bufnr, t.start_line - 1, t.end_line, false)
  set_cursor(bufnr, row_lnum(t, idx), cell_content_col(t, lines, idx, cell))
end

function M.insert_row_below(bufnr, line, opts)
  local target
  local ok, t = apply_op(bufnr, line, opts, function(rows, ri, _, dialect)
    local out, at = ops.insert_row_below(rows, ri, dialect)
    target = data_ordinal(out, at)
    return out
  end)
  if ok and t and target then
    goto_data_row(bufnr, t.start_line, opts, target)
  end
  return ok
end

function M.insert_row_above(bufnr, line, opts)
  local target
  local ok, t = apply_op(bufnr, line, opts, function(rows, ri, _, dialect)
    local out, at = ops.insert_row_above(rows, ri, dialect)
    target = data_ordinal(out, at)
    return out
  end)
  if ok and t and target then
    goto_data_row(bufnr, t.start_line, opts, target)
  end
  return ok
end

function M.delete_row(bufnr, line, opts)
  return (
    apply_op(bufnr, line, opts, function(rows, ri, _, dialect)
      return ops.delete_row(rows, ri, dialect)
    end)
  )
end

-- The cursor follows the row it moved, as `org-table-move-row` does.
local function move_row(bufnr, line, opts, op)
  local target, cell
  local ok, t = apply_op(bufnr, line, opts, function(rows, ri, ci, dialect)
    local out, dest = op(rows, ri, dialect)
    if out then
      target = data_ordinal(out, dest)
      cell = ci
    end
    return out
  end)
  if ok and t and target then
    goto_data_row(bufnr, t.start_line, opts, target, cell)
  end
  return ok
end

function M.move_row_up(bufnr, line, opts)
  return move_row(bufnr, line, opts, ops.move_row_up)
end

function M.move_row_down(bufnr, line, opts)
  return move_row(bufnr, line, opts, ops.move_row_down)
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

-- The cursor follows the column it moved, as `org-table-move-column` does.
local function move_column(bufnr, line, opts, op, step)
  local target
  local ok, t = apply_op(bufnr, line, opts, function(rows, _, ci)
    local out = op(rows, ci or 1)
    if out then
      target = (ci or 1) + step
    end
    return out
  end)
  if ok and t and target then
    goto_cell_on_line(bufnr, t.start_line, opts, line or vim.fn.line("."), target)
  end
  return ok
end

function M.move_column_left(bufnr, line, opts)
  return move_column(bufnr, line, opts, ops.move_column_left, -1)
end

function M.move_column_right(bufnr, line, opts)
  return move_column(bufnr, line, opts, ops.move_column_right, 1)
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
    apply_op(bufnr, line, opts, function(rows, ri, ci)
      return ops.sort(rows, opts.col or ci or 1, dir, mode, ri)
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
  bufnr = resolve_buf(bufnr)
  opts = opts or {}
  local lnum = vim.fn.line(".")
  if not M.in_table(bufnr, lnum, opts) then
    return false
  end
  local t = parse_buffer(bufnr, lnum, opts)
  if not t then
    return false
  end

  local row_idx = row_at(t, lnum)
  local cur = t.rows[row_idx]
  if cur and (cur.sep or cur.block) then
    row_idx = find_data_row(t.rows, row_idx, 1) or find_data_row(t.rows, row_idx, -1) or row_idx
  end

  local new_rows, at = ops.insert_row_below(t.rows, row_idx, t.dialect)
  local sub_opts = setmetatable({ dialect = t.dialect }, { __index = opts })
  local new_lines = M.align(new_rows, t.indent, sub_opts)
  vim.api.nvim_buf_set_lines(bufnr, t.start_line - 1, t.end_line, false, new_lines)
  goto_data_row(bufnr, t.start_line, opts, data_ordinal(new_rows, at))
  return true
end

-- ---------------------------------------------------------------------------
-- Cell-level UX

-- Copy the cell directly above the cursor cell into the cursor cell.
-- Mirrors org-table-copy-down (Emacs `S-RET`).
function M.copy_cell_down(bufnr, opts)
  bufnr = resolve_buf(bufnr)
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

  local row_idx = row_at(t, lnum)
  local cur_line = vim.fn.getline(lnum) or ""
  local cell_idx = cursor_to_cell(t, cur_line, cur_col) or 1
  if t.rows[row_idx].sep or t.rows[row_idx].block then
    return false
  end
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
  bufnr = resolve_buf(bufnr)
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

  local row_idx = row_at(t, lnum)
  local cell_idx = cursor_to_cell(t, vim.fn.getline(lnum) or "", cur_col) or 1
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
  bufnr = resolve_buf(bufnr)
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
  bufnr = resolve_buf(bufnr)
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
  local target = opts.dialect or "org"
  local sub_opts = setmetatable({ dialect = target }, { __index = opts })
  local rows = io_mod.rows_from_cells(cells, sub_opts)
  local out = M.align(rows, "", { dialect = target })
  vim.api.nvim_buf_set_lines(bufnr, line - 1, line - 1, false, out)
  return true
end

-- Export the table at the cursor to CSV/TSV at `path`.
function M.export_csv(bufnr, line, path, opts)
  bufnr = resolve_buf(bufnr)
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

-- Behaviour a dependent plugin can require of the installed tablature
-- before it delegates. A flag is added when behaviour a dependent
-- relies on changes; a published flag is never removed and never
-- repurposed, so `capabilities[name] == true` keeps meaning what it
-- meant when the dependent was written.
--
--   org_table_align       the org dialect aligns byte-identically to
--                         Emacs `org-table-align`: "+" at the crossings
--                         of a rule row, a numeric column right-aligned,
--                         and a "<r>" / "<l>" / "<c>" marker anywhere in
--                         a column fixing that column's alignment.
--   org_positional_hrule  a row of an org table is a horizontal rule
--                         when the character after its leading "|" is
--                         "-", the way org classifies one while parsing,
--                         so a cell holding "-" stays a cell.
M.capabilities = {
  org_table_align = true,
  org_positional_hrule = true,
}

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
