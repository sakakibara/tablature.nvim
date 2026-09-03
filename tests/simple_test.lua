local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function render(lines, lnum)
  local p = assert(t.parse(lines, lnum or 2, { dialect = "rst-simple" }))
  local out = t.align(p.rows, p.indent, { dialect = p.dialect })
  local p2 = assert(t.parse(out, lnum or 2, { dialect = "rst-simple" }))
  local out2 = t.align(p2.rows, p2.indent, { dialect = p2.dialect })
  assert(
    table.concat(out, "\n") == table.concat(out2, "\n"),
    "render is a fixpoint:\n" .. table.concat(out, "\n") .. "\n--\n" .. table.concat(out2, "\n")
  )
  return p, out
end

-- ---------------------------------------------------------------------------
-- the columns partition the line: nothing between two `=` runs is dropped

do
  local lines = {
    "===  ===",
    "abcdefg  x",
    "hi   y",
    "===  ===",
  }
  local p, out = render(lines)
  assert(p.rows[2].cells[1] == "abcde", "first cell: " .. p.rows[2].cells[1])
  assert(p.rows[2].cells[2] == "fg  x", "second cell: " .. p.rows[2].cells[2])
  assert(out[2] == "abcde  fg  x", "row rendered: " .. out[2])
end

-- ---------------------------------------------------------------------------
-- `=` is the header separator and stays `=`; `-` asserts a column span

do
  local lines = {
    "=====  =====",
    "col 1  col 2",
    "=====  =====",
    "1      Second",
    "=====  =====",
  }
  local p, out = render(lines)
  assert(p.rows[3].sep and p.rows[3].header_sep, "row 3 is the header separator")
  for _, l in ipairs(out) do
    assert(not l:find("-", 1, true), "no dash separator introduced: " .. l)
  end
  assert(out[3]:match("^=+%s+=+$"), "header separator kept as `=`: " .. out[3])
end

do
  -- docutils spec column-span table
  local lines = {
    "=====  =====  ======",
    "   Inputs     Output",
    "------------  ------",
    "  A      B    A or B",
    "=====  =====  ======",
    "False  False  False",
    "=====  =====  ======",
  }
  local p, out = render(lines, 4)
  local span_row = p.rows[2]
  assert(span_row.cells[1] == "Inputs", "spanning cell kept whole: " .. span_row.cells[1])
  assert(span_row.cells[3] == "Output", "third cell: " .. tostring(span_row.cells[3]))
  assert(span_row.col_spans[1] == 2, "cell spans 2 columns: " .. tostring(span_row.col_spans[1]))
  assert(out[2] == "Inputs        Output", "span rendered: " .. out[2])
  assert(out[3] == "------------  ------", "dash runs keep their grouping: " .. out[3])
  assert(out[4] == "A      B      A or B", "unspanned row: " .. out[4])
  assert(out[5]:match("^=+%s+=+%s+=+$"), "header separator kept as `=`: " .. out[5])
end

-- ---------------------------------------------------------------------------
-- physical line span per row

do
  local lines = { "===  ===", "a    b", "c    d", "===  ===" }
  local p = assert(t.parse(lines, 2, { dialect = "rst-simple" }))
  for i, r in ipairs(p.rows) do
    assert(r.first_line == i and r.last_line == i, "row " .. i .. " spans one buffer line")
  end
end

io.write("tablature simple ok\n")
os.exit(0)
