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

-- ---------------------------------------------------------------------------
-- an all-empty row renders as a whitespace-only line and reads back as one

do
  local lines = { "===  ===", "a    b", "     ", "c    d", "===  ===" }
  local p, out = render(lines, 2)
  assert(#p.rows == 5, "the empty row is a row: " .. #p.rows)
  assert(p.rows[3].cells[1] == "" and p.rows[3].cells[2] == "", "empty row has empty cells")
  assert(out[3]:match("^%s*$"), "empty row renders whitespace-only: " .. vim.inspect(out[3]))

  render({ "===  ===", "     ", "a    b", "===  ===", "c    d", "===  ===" }, 3)
  render({ "===  ===", "a    b", "     ", "===  ===", "c    d", "===  ===" }, 2)
end

-- A blank line after a border closes the table, so two tables a blank line
-- apart stay two tables.
do
  local lines = { "===  ===", "a    b", "===  ===", "", "===  ===", "c    d", "===  ===" }
  local first = assert(t.parse(lines, 2, { dialect = "rst-simple" }))
  assert(first.start_line == 1 and first.end_line == 3, "first table ends at its own border")
  local second = assert(t.parse(lines, 6, { dialect = "rst-simple" }))
  assert(second.start_line == 5 and second.end_line == 7, "second table starts after the blank")
  assert(
    t.parse(lines, 4, { dialect = "rst-simple" }) == nil,
    "the blank between belongs to neither"
  )
end

-- ---------------------------------------------------------------------------
-- a tab is read at a stop of 8 and kept as the spaces it stood for, so a
-- cell holding one has a width of its own wherever the layout puts it

do
  local p, out = render({ "==========  =====", "ab\tcd      q", "==========  =====" }, 2)
  assert(p.rows[2].cells[1] == "ab      cd", "tab expanded: " .. vim.inspect(p.rows[2].cells[1]))
  assert(
    p.rows[2].cells[2] == "q",
    "the next cell is untouched: " .. vim.inspect(p.rows[2].cells[2])
  )
  for _, l in ipairs(out) do
    assert(not l:find("\t", 1, true), "no tab reaches the output: " .. vim.inspect(l))
  end
end

-- The stop is counted from the tab's own column in the line, not from the
-- start of the cell it sits in, so the same cell text is a different width
-- depending on the column the cell begins at.
do
  local two = assert(t.parse({ "===  ==========", "q    ab\tcd", "===  ==========" }, 2, {
    dialect = "rst-simple",
  }))
  assert(two.rows[2].cells[2] == "ab cd", vim.inspect(two.rows[2].cells[2]))
end

io.write("tablature simple ok\n")
os.exit(0)
