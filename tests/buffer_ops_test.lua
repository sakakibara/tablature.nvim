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

io.write("tablature buffer ops ok\n")
os.exit(0)
