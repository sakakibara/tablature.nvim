local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function with_win(lines, cursor, fn)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local prev = vim.api.nvim_get_current_buf()
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_win_set_cursor(0, cursor)
  local ok, err = pcall(fn, buf)
  vim.api.nvim_set_current_buf(prev)
  vim.api.nvim_buf_delete(buf, { force = true })
  if not ok then
    error(err)
  end
end

-- ---------------------------------------------------------------------------
-- insert_row_below in a pipe table

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 3, 2 }, function(buf)
    assert(t.insert_row_below(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 4, "row inserted")
    assert(out[4]:match("^|%s+|%s+|$"), "new empty row: " .. out[4])
  end)
end

-- ---------------------------------------------------------------------------
-- delete_row in a pipe table

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
    "| 3 | 4 |",
  }, { 4, 2 }, function(buf)
    assert(t.delete_row(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 3, "row deleted")
    assert(not out[3]:find("3"), "the '3' row gone")
  end)
end

-- ---------------------------------------------------------------------------
-- move_row_up

do
  with_win({
    "| a | b |",
    "| 1 | 2 |",
    "| 3 | 4 |",
  }, { 3, 2 }, function(buf)
    assert(t.move_row_up(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[2]:find("3"), "row '3' moved up to row 2")
  end)
end

do
  with_win({
    "| h |",
    "|---|",
    "| a |",
    "| b |",
  }, { 3, 2 }, function(buf)
    assert(t.move_row_up(buf, nil, { dialect = "org" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1]:find("h") and out[2]:find("a"), "row 'a' swapped with the rule: " .. out[2])
    assert(out[3]:match("^|%-+|$"), "the rule moved down: " .. out[3])
  end)
end

do
  with_win({
    "| h |",
    "|---|",
    "| a |",
  }, { 3, 2 }, function(buf)
    assert(t.move_row_down(buf, nil, { dialect = "org" }) == false, "no row below the last one")
  end)
end

-- ---------------------------------------------------------------------------
-- sort only touches the run of data rows the cursor is in

do
  with_win({
    "| z | 1 |",
    "| a | 2 |",
    "|---+---|",
    "| q | 3 |",
    "| p | 4 |",
  }, { 4, 2 }, function(buf)
    assert(t.sort(buf, nil, { dialect = "org", mode = "alpha" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1]:find("z") and out[2]:find("a"), "block above the rule untouched: " .. out[1])
    assert(out[4]:find("p") and out[5]:find("q"), "cursor's block sorted: " .. out[4])
  end)
end

-- ---------------------------------------------------------------------------
-- bufnr 0 means the current buffer, so the cursor's column is still read

do
  with_win({
    "| a | 3 |",
    "| b | 1 |",
    "| c | 2 |",
  }, { 1, 6 }, function()
    assert(t.sort(0, nil, { dialect = "org" }))
    local out = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    assert(out[1]:find("b") and out[3]:find("a"), "sorted by column 2: " .. out[1])
  end)
end

-- ---------------------------------------------------------------------------
-- insert_column_right at cursor's column

do
  with_win({
    "| a | b |",
    "| 1 | 2 |",
  }, { 1, 2 }, function(buf)
    assert(t.insert_column_right(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    -- Should have 3 columns now
    local _, n = out[1]:gsub("|", "")
    assert(n == 4, "3 cells = 4 pipes, got " .. n .. " in: " .. out[1])
  end)
end

-- ---------------------------------------------------------------------------
-- delete_column at cursor

do
  with_win({
    "| a | b | c |",
    "| 1 | 2 | 3 |",
  }, { 1, 6 }, function(buf)
    assert(t.delete_column(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(not out[1]:find(" b "), "col b removed: " .. out[1])
    assert(out[1]:find("a"))
    assert(out[1]:find("c"))
  end)
end

-- ---------------------------------------------------------------------------
-- rst-simple columns are read from the border, so an indent does not shift
-- the cursor's column

do
  for _, indent in ipairs({ "", "  " }) do
    with_win({
      indent .. "===  ===  ===",
      indent .. "a    b    c",
      indent .. "===  ===  ===",
    }, { 2, #indent }, function(buf)
      assert(t.delete_column(buf, nil, { dialect = "rst-simple" }))
      local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      assert(out[2]:match("^%s*b%s+c%s*$"), "column `a` deleted, got: " .. out[2])
    end)
  end
end

-- ---------------------------------------------------------------------------
-- sort by cursor column

do
  with_win({
    "| name | qty |",
    "|------|-----|",
    "| c    | 3   |",
    "| a    | 1   |",
    "| b    | 2   |",
  }, { 3, 2 }, function(buf)
    assert(t.sort(buf, 3))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[3]:find("a"), "a is first data row after sort: " .. out[3])
  end)
end

-- ---------------------------------------------------------------------------
-- promote_to_header in a pipe table

do
  with_win({
    "| a | b |",
    "| 1 | 2 |",
  }, { 1, 2 }, function(buf)
    assert(t.promote_to_header(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 3, "separator inserted")
    assert(out[2]:match("^|%-+|%-+|$"), "separator row: " .. out[2])
  end)
end

-- ---------------------------------------------------------------------------
-- cr inserts a row below + advances cursor to first cell

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 3, 2 }, function(buf)
    assert(t.cr(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 4, "row inserted")
    local row, _ = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 4, "cursor on new row 4, got " .. row)
  end)
end

-- ---------------------------------------------------------------------------
-- ops on a markdown table preserve alignment markers

do
  with_win({
    "| a | b |",
    "|:--|--:|",
    "| 1 | 2 |",
  }, { 3, 2 }, function(buf)
    assert(t.insert_row_below(buf, nil, { dialect = "markdown" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 4, "row added")
    assert(out[2]:find(":"), "md alignment kept: " .. out[2])
  end)
end

-- ---------------------------------------------------------------------------
-- A grid row can span several buffer lines, so structural ops resolve the
-- cursor line to a row by containment rather than by offset.

local GRID = {
  "+---+---+",
  "| a | b |",
  "|   | c |",
  "+---+---+",
  "| d | e |",
  "+---+---+",
}

do
  with_win(GRID, { 5, 2 }, function(buf)
    assert(t.delete_row(buf, nil, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    for _, l in ipairs(out) do
      assert(not l:find("d", 1, true), "the `d` row is gone: " .. l)
    end
    assert(out[2]:find("a", 1, true), "the multi-line row stayed: " .. out[2])
  end)
end

do
  with_win(GRID, { 5, 2 }, function(buf)
    assert(t.insert_row_above(buf, nil, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[5]:match("^|%s+|%s+|$"), "empty row above `d`: " .. out[5])
    assert(out[7]:find("d", 1, true), "`d` pushed down: " .. out[7])
  end)
end

do
  with_win(GRID, { 5, 2 }, function(buf)
    assert(t.copy_cell_down(buf, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[5]:match("^|%s+a%s+|%s+e%s+|$"), "`a` copied into the `d` cell: " .. out[5])
  end)
end

do
  with_win(GRID, { 5, 2 }, function(buf)
    assert(t.cr(buf, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[5]:find("d", 1, true), "`d` still in place: " .. out[5])
    assert(out[7]:match("^|%s+|%s+|$"), "empty row below `d`: " .. tostring(out[7]))
    local row = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 7, "cursor on the new row, got " .. row)
  end)
end

-- Structural ops with the cursor on any line of the table must not raise
-- and must leave the cursor inside the buffer.

do
  local cases = {
    insert_row_below = function(b, o)
      return t.insert_row_below(b, nil, o)
    end,
    insert_row_above = function(b, o)
      return t.insert_row_above(b, nil, o)
    end,
    delete_row = function(b, o)
      return t.delete_row(b, nil, o)
    end,
    cr = t.cr,
    tab = t.tab,
    shift_tab = t.shift_tab,
    copy_cell_down = t.copy_cell_down,
  }
  for name, fn in pairs(cases) do
    for lnum = 1, #GRID do
      with_win(GRID, { lnum, 0 }, function(buf)
        local where = name .. " on line " .. lnum
        local ok, err = pcall(fn, buf, { dialect = "rst-grid" })
        assert(ok, where .. " raised: " .. tostring(err))
        local row, col = unpack(vim.api.nvim_win_get_cursor(0))
        local total = vim.api.nvim_buf_line_count(buf)
        assert(row >= 1 and row <= total, where .. ": cursor row " .. row .. " of " .. total)
        local text = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
        assert(col >= 0 and col <= #text, where .. ": cursor col " .. col .. " in [" .. text .. "]")
      end)
    end
  end
end

-- ---------------------------------------------------------------------------
-- a row-spanning cell survives a structural op

do
  local SPAN = {
    "+---+---+",
    "| c | d |",
    "+   +---+",
    "|   | e |",
    "+---+---+",
  }
  with_win(SPAN, { 4, 2 }, function(buf)
    assert(t.insert_row_below(buf, nil, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[3] == "+   +---+", "the span border stayed: " .. out[3])
  end)
end

-- ---------------------------------------------------------------------------
-- deleting the only data row between two borders leaves neither behind:
-- pandoc reads a doubled `+---+---+` as an extra empty row

do
  with_win({ "+---+---+", "| a | b |", "+---+---+" }, { 2, 2 }, function(buf)
    assert(t.delete_row(buf, nil, { dialect = "rst-grid" }))
    assert(vim.api.nvim_buf_line_count(buf) == 1, "the table is gone")
    assert(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "", "empty line left")
  end)
end

do
  with_win({
    "+---+",
    "| a |",
    "+---+",
    "| b |",
    "+---+",
    "| c |",
    "+---+",
  }, { 4, 2 }, function(buf)
    assert(t.delete_row(buf, nil, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 5, "one row and one border removed, got " .. #out)
    for i = 2, #out do
      assert(
        not (out[i]:match("^%+") and out[i - 1]:match("^%+")),
        "no doubled border at " .. i .. ":\n" .. table.concat(out, "\n")
      )
    end
  end)
end

-- ---------------------------------------------------------------------------
-- the windowed read past READ_FULL_THRESHOLD shifts the per-row line span
-- along with the table's own bounds, so a cursor line still resolves to the
-- multi-line row it sits on

do
  local pad = 9000
  local lines = {}
  for _ = 1, pad do
    lines[#lines + 1] = "filler"
  end
  for _, l in ipairs(GRID) do
    lines[#lines + 1] = l
  end
  for _ = 1, pad do
    lines[#lines + 1] = "filler"
  end
  -- the second physical line of the `a` / `c` row
  with_win(lines, { pad + 3, 2 }, function(buf)
    assert(t.delete_row(buf, nil, { dialect = "rst-grid" }))
    local out = vim.api.nvim_buf_get_lines(buf, pad, pad + 4, false)
    local joined = table.concat(out, "\n")
    assert(not joined:find("a", 1, true), "the multi-line row is gone:\n" .. joined)
    assert(joined:find("d", 1, true), "the `d` row stayed:\n" .. joined)
  end)
end

-- ---------------------------------------------------------------------------
-- The cursor follows a moved row / column, the way `org-table-move-row`
-- and `org-table-move-column` end on the row or column they moved.
-- Without that, pressing move twice acts on whichever row or column has
-- slid under the stationary cursor and undoes the first press.

do
  local doc = { "| a1 | b1 | c1 |", "| a2 | b2 | c2 |", "| a3 | b3 | c3 |" }
  with_win(doc, { 1, 2 }, function(buf)
    assert(t.move_row_down(buf))
    assert(vim.api.nvim_win_get_cursor(0)[1] == 2, "cursor followed the row down")
    assert(t.move_row_down(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[3]:find("a1"), "twice down puts the row last:\n" .. table.concat(out, "\n"))
    assert(vim.api.nvim_win_get_cursor(0)[1] == 3, "cursor followed the row again")
  end)

  with_win(doc, { 3, 2 }, function(buf)
    assert(t.move_row_up(buf))
    assert(vim.api.nvim_win_get_cursor(0)[1] == 2, "cursor followed the row up")
    assert(t.move_row_up(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1]:find("a3"), "twice up puts the row first:\n" .. table.concat(out, "\n"))
    assert(vim.api.nvim_win_get_cursor(0)[1] == 1, "cursor followed the row again")
  end)

  with_win(doc, { 1, 2 }, function(buf)
    assert(t.move_column_right(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1]:find("b1 | a1"), "column moved right: " .. out[1])
    assert(vim.api.nvim_win_get_cursor(0)[2] == 7, "cursor followed the column right")
    assert(t.move_column_right(buf))
    out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1]:find("b1 | c1 | a1"), "twice right puts the column last: " .. out[1])
  end)

  with_win(doc, { 1, 7 }, function(buf)
    assert(t.move_column_left(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1]:find("b1 | a1"), "column moved left: " .. out[1])
    assert(vim.api.nvim_win_get_cursor(0)[2] == 2, "cursor followed the column left")
    assert(t.move_column_left(buf) == false, "the column is already first")
  end)
end

io.write("tablature buffer ops ok\n")
os.exit(0)
