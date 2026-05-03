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

io.write("tablature tab ok\n")
os.exit(0)
