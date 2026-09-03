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

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 1, 2 }, function(buf)
    assert(t.tab(buf))
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 1, "still on row 1")
    assert(col > 2, "cursor advanced to next cell, got col " .. col)
  end)
end

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 1, 7 }, function(buf)
    assert(t.tab(buf))
    local row = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 2 or row == 3, "wrapped to next data row, got row " .. row)
  end)
end

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 3, 7 }, function(buf)
    local before = vim.api.nvim_buf_line_count(buf)
    assert(t.tab(buf))
    local after = vim.api.nvim_buf_line_count(buf)
    assert(after == before + 1, "new empty row appended")
    local row = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == before + 1, "cursor on new row")
  end)
end

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 1, 7 }, function(buf)
    assert(t.shift_tab(buf))
    local _, col = unpack(vim.api.nvim_win_get_cursor(0))
    assert(col < 7, "cursor moved back, col=" .. col)
  end)
end

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
  }, { 1, 2 }, function(buf)
    local ok = t.shift_tab(buf)
    assert(ok == false, "shift_tab from first cell returns false")
  end)
end

do
  with_win({ "no table" }, { 1, 1 }, function(buf)
    assert(t.tab(buf) == false, "tab on non-table line returns false")
    assert(t.shift_tab(buf) == false, "shift_tab on non-table line returns false")
  end)
end

do
  with_win({
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
    "AFTER TABLE — must remain intact",
    "another after-table line",
  }, { 3, 7 }, function(buf)
    assert(t.tab(buf))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 6, "got " .. #out .. " lines, expected 6")
    assert(out[4]:match("^|%s+|%s+|$"), "row 4 is the new empty row, got: " .. out[4])
    assert(out[5] == "AFTER TABLE — must remain intact", "row 5 intact, got: " .. out[5])
    assert(out[6] == "another after-table line", "row 6 intact, got: " .. out[6])
  end)
end

do
  with_win({
    "| aaa | bbb |",
    "|-----|-----|",
    "| 1   | 2   |",
  }, { 3, 2 }, function(buf)
    local before = vim.fn.changenr()
    assert(t.tab(buf))
    assert(vim.fn.changenr() == before, "navigation tab must not create an undo step")
  end)
end

do
  with_win({
    "| aaa | bbb |",
    "|-----|-----|",
    "| 1   | 2   |",
  }, { 3, 8 }, function(buf)
    local before = vim.fn.changenr()
    assert(t.shift_tab(buf))
    assert(vim.fn.changenr() == before, "navigation shift_tab must not create an undo step")
  end)
end

-- ---------------------------------------------------------------------------
-- The cell under the cursor is read off the line before it is realigned:
-- `org-table-next-field` on `b` in `|a|b|c|` lands on `c`.

do
  with_win({ "|a|b|c|" }, { 1, 3 }, function(buf)
    assert(t.tab(buf, { dialect = "org" }))
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    assert(vim.fn.getline(row) == "| a | b | c |", "realigned: " .. vim.fn.getline(row))
    assert(col == 10, "landed on `c`, got col " .. col)
  end)
end

do
  with_win({ "|a|b|c|" }, { 1, 5 }, function(buf)
    assert(t.shift_tab(buf, { dialect = "org" }))
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    assert(col == 6, "landed on `b`, got col " .. col .. " in " .. vim.fn.getline(row))
  end)
end

-- ---------------------------------------------------------------------------
-- rst-simple cell columns come from the border line, indent and all

do
  for _, indent in ipairs({ "", "  " }) do
    with_win({
      indent .. "===  ===",
      indent .. "a    b",
      indent .. "===  ===",
    }, { 2, #indent }, function(buf)
      assert(t.tab(buf, { dialect = "rst-simple" }))
      local row, col = unpack(vim.api.nvim_win_get_cursor(0))
      local ch = vim.fn.getline(row):sub(col + 1, col + 1)
      assert(ch == "b", "tab lands on `b`, got [" .. ch .. "] at col " .. col)
      assert(t.shift_tab(buf, { dialect = "rst-simple" }))
      local row2, col2 = unpack(vim.api.nvim_win_get_cursor(0))
      local ch2 = vim.fn.getline(row2):sub(col2 + 1, col2 + 1)
      assert(ch2 == "a", "shift-tab lands on `a`, got [" .. ch2 .. "] at col " .. col2)
    end)
  end
end

-- ---------------------------------------------------------------------------
-- Tab from a rule goes to the first cell of the row below and S-Tab to the
-- last cell of the row above, the way org-table-next/previous-field do.

do
  with_win({
    "| a | b |",
    "|---+---|",
    "| 1 | 2 |",
  }, { 2, 6 }, function(buf)
    assert(t.tab(buf, { dialect = "org" }))
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 3 and col == 2, "first cell of the row below, got " .. row .. "," .. col)
  end)
end

do
  with_win({
    "| a | b |",
    "|---+---|",
    "| 1 | 2 |",
  }, { 2, 6 }, function(buf)
    assert(t.shift_tab(buf, { dialect = "org" }))
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 1 and col == 6, "last cell of the row above, got " .. row .. "," .. col)
  end)
end

-- ---------------------------------------------------------------------------
-- Tab off the last cell of an asciidoc table keeps the new row inside the
-- `|===` block.

do
  with_win({
    "|===",
    "| a | b |",
    "|===",
  }, { 2, 6 }, function(buf)
    assert(t.tab(buf, { dialect = "asciidoc" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(#out == 4, "row added, got " .. #out .. " lines")
    assert(out[3]:match("^|%s+|%s+|$"), "new row above the closing block: " .. out[3])
    assert(out[4]:match("^|===$"), "block still closes the table: " .. out[4])
    local row = unpack(vim.api.nvim_win_get_cursor(0))
    assert(row == 3, "cursor on the new row, got " .. row)
  end)
end

io.write("tablature tab ok\n")
os.exit(0)
