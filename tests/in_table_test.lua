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

-- ---------------------------------------------------------------------------
-- pipe table

with_buf({ "before", "| a | b |", "|---|---|", "| 1 | 2 |", "after" }, function(buf)
  assert(not t.in_table(buf, 1))
  assert(t.in_table(buf, 2))
  assert(t.in_table(buf, 3))
  assert(t.in_table(buf, 4))
  assert(not t.in_table(buf, 5))
end)

-- ---------------------------------------------------------------------------
-- grid table

with_buf({
  "+---+---+",
  "| a | b |",
  "+---+---+",
  "| 1 | 2 |",
  "+---+---+",
}, function(buf)
  for i = 1, 5 do
    assert(t.in_table(buf, i), "row " .. i)
  end
end)

-- ---------------------------------------------------------------------------
-- simple table — cursor on a data row inside =====/=====

with_buf({
  "before",
  "",
  "===  ===",
  " a    b",
  " c    d",
  "===  ===",
}, function(buf)
  assert(not t.in_table(buf, 1))
  assert(not t.in_table(buf, 2))
  assert(t.in_table(buf, 3))
  assert(t.in_table(buf, 4), "data row inside band")
  assert(t.in_table(buf, 5), "data row inside band")
  assert(t.in_table(buf, 6))
end)

-- ---------------------------------------------------------------------------
-- an empty row is a row however many of them stand in a run, so in_table
-- answers what parse would

do
  local lines = { "===  ===", "a    b", "", "", "c    d", "===  ===" }
  with_buf(lines, function(buf)
    for i = 1, #lines do
      local parsed = t.parse(lines, i, { dialect = "rst-simple" }) ~= nil
      assert(
        t.in_table(buf, i) == parsed,
        "line "
          .. i
          .. ": in_table="
          .. tostring(t.in_table(buf, i))
          .. ", parse="
          .. tostring(parsed)
      )
    end
  end)
end

-- A blank line under a border that is not the top one closes the table, and
-- both still say so.
do
  local lines = { "===  ===", "a    b", "===  ===", "", "prose" }
  with_buf(lines, function(buf)
    assert(not t.in_table(buf, 4), "the blank under the bottom border is outside")
    assert(not t.in_table(buf, 5), "so is the line after it")
    assert(t.parse(lines, 5, { dialect = "rst-simple" }) == nil, "and parse agrees")
  end)
end

-- ---------------------------------------------------------------------------
-- in_table is fast (no full-buffer scan)
-- Build a buffer with 5,000 non-table lines and one table at the end.
-- Calling in_table on a non-table line at line 1 should be cheap (only
-- reads current line + a few neighbours).

do
  local huge = {}
  for i = 1, 5000 do
    huge[i] = "this is plain prose line " .. i
  end
  huge[#huge + 1] = "| a | b |"
  huge[#huge + 1] = "|---|---|"
  huge[#huge + 1] = "| 1 | 2 |"

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, huge)

  -- nvim 0.9: delete when 0.9 leaves the range.
  local uv = vim.uv or vim.loop
  local t0 = uv.hrtime()
  for _ = 1, 1000 do
    t.in_table(buf, 1) -- not in a table
  end
  local elapsed_ms = (uv.hrtime() - t0) / 1e6
  assert(
    elapsed_ms < 200,
    "1000 in_table() calls on a non-table line in a 5k-line buffer took "
      .. elapsed_ms
      .. " ms; expected < 200"
  )

  vim.api.nvim_buf_delete(buf, { force = true })
end

io.write("tablature in_table ok\n")
os.exit(0)
