local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function with_buf(lines, fn)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local ok, err = pcall(fn, buf)
  vim.api.nvim_buf_delete(buf, { force = true })
  if not ok then
    error(err)
  end
end

do
  with_buf({
    "|a|b|",
    "|-|-|",
    "|x|yyyy|",
  }, function(buf)
    local ok = t.realign(buf, 1)
    assert(ok)
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    for _, l in ipairs(out) do
      assert(l:sub(1, 1) == "|" and l:sub(-1) == "|", "row well-formed: " .. l)
    end
    assert(#out[1] == #out[3], "header pads to widest data")
  end)
end

do
  with_buf({
    "before",
    "|a|b|",
    "|-|-|",
    "|x|y|",
    "after",
  }, function(buf)
    local ok = t.realign(buf, 3)
    assert(ok)
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1] == "before", "untouched line above")
    assert(out[5] == "after", "untouched line below")
    assert(out[2]:match("^| a "), "table aligned: " .. out[2])
  end)
end

do
  with_buf({ "not a table", "still not" }, function(buf)
    local ok = t.realign(buf, 1)
    assert(ok == false, "non-table line returns false")
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[1] == "not a table", "buffer untouched")
  end)
end

do
  with_buf({
    "  |a|b|",
    "  |-|-|",
    "  |x|y|",
  }, function(buf)
    assert(t.realign(buf, 1))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    for _, l in ipairs(out) do
      assert(l:sub(1, 2) == "  ", "indent preserved on realign: " .. l)
    end
  end)
end

do
  with_buf({
    "| a | b |",
    "|:--|--:|",
    "| 1 | 2 |",
  }, function(buf)
    assert(t.realign(buf, 1, { dialect = "markdown" }))
    local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert(out[2]:find(":"), "md separator alignment retained: " .. out[2])
  end)
end

io.write("tablature realign ok\n")
os.exit(0)
