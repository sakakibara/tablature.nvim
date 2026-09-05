local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

-- ---------------------------------------------------------------------------
-- single-line cells

do
  local lines = {
    "+---+---+",
    "| a | b |",
    "+---+---+",
    "| 1 | 2 |",
    "+---+---+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.format == "grid")
  assert(p.col_count == 2)
  local out = t.align(p.rows, "", { dialect = "rst-grid" })
  assert(out[1]:sub(1, 1) == "+", "border 1: " .. out[1])
  assert(out[2]:sub(1, 1) == "|", "data 1: " .. out[2])
  assert(out[2]:find("a"))
  assert(out[2]:find("b"))
end

-- ---------------------------------------------------------------------------
-- multi-line cells

do
  local lines = {
    "+---+----+",
    "| a | bb |",
    "|   | cc |",
    "+---+----+",
    "| d | ee |",
    "+---+----+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  -- Multi-line cell content should be joined with \n
  local row1 = p.rows[2]
  assert(row1.cells[2]:find("\n"), "multi-line preserved: " .. row1.cells[2])
  assert(row1.cells[2]:find("bb") and row1.cells[2]:find("cc"))
  local out = t.align(p.rows, "", { dialect = "rst-grid" })
  -- Output should have border + 2 data lines + border + 1 data line + border
  assert(#out == 6, "expected 6 output lines, got " .. #out)
end

-- ---------------------------------------------------------------------------
-- header sep with =====

do
  local lines = {
    "+------+-----+",
    "| name | qty |",
    "+======+=====+",
    "| a    | 1   |",
    "+------+-----+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  local out = t.align(p.rows, "", { dialect = "rst-grid" })
  local found_eq = false
  for _, l in ipairs(out) do
    if l:find("=", 1, true) then
      found_eq = true
      break
    end
  end
  assert(found_eq, "= preserved on header sep")
end

-- ---------------------------------------------------------------------------
-- col-span: missing | inside a data line

do
  local lines = {
    "+----+----+",
    "| a  | b  |",
    "+----+----+",
    "| spans   |",
    "+----+----+",
  }
  local p = assert(t.parse(lines, 4, { dialect = "rst-grid" }))
  -- Row layout: border, a/b row, border, spans row, border
  local spans_row
  for _, r in ipairs(p.rows) do
    if not r.sep and r.cells[1] and r.cells[1]:find("spans") then
      spans_row = r
      break
    end
  end
  assert(spans_row, "spanning row found")
  assert(spans_row.col_spans, "col_spans recorded")
  assert(
    spans_row.col_spans[1] == 2,
    "col 1 spans 2 cols: got " .. tostring(spans_row.col_spans[1])
  )
end

-- ---------------------------------------------------------------------------
-- canonical column detection: parser uses the border with the most +s

do
  local lines = {
    "+----+----+",
    "| a  | b  |",
    "+----+----+",
    "| c       |",
    "+---------+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.col_count == 2, "canonical = first border, 2 cols. got " .. p.col_count)
end

-- ---------------------------------------------------------------------------
-- realign preserves single-line grid

do
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "+--+--+",
    "|a |b |",
    "+--+--+",
  })
  assert(t.realign(buf, 2, { dialect = "rst-grid" }))
  local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  assert(out[1]:sub(1, 1) == "+" and out[1]:sub(-1) == "+", "border preserved: " .. out[1])
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- a data row indented differently from the border re-anchors to its own
-- left edge instead of producing a zero-width column
--
-- `align` is run under an instruction budget: a zero column span used to
-- spin forever, and a regression must fail rather than hang the suite.

local function within_budget(budget, fn)
  local co = coroutine.create(fn)
  -- LuaJIT never calls a count hook from a compiled trace, so a hot loop
  -- would run past the budget unnoticed.
  if jit then
    jit.off()
    jit.flush()
  end
  debug.sethook(co, function()
    error("instruction budget of " .. budget .. " exceeded", 2)
  end, "", budget)
  local ok, res = coroutine.resume(co)
  debug.sethook(co)
  if jit then
    jit.on()
  end
  return ok, res
end

do
  for _, lines in ipairs({
    { "  +---+---+", "| a | b |", "  +---+---+" },
    { "+---+---+", "  | a | b |", "+---+---+" },
  }) do
    local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
    local data
    for _, r in ipairs(p.rows) do
      if not r.sep then
        data = r
      end
    end
    assert(data, "data row parsed")
    assert(
      data.cells[1] == "a" and data.cells[2] == "b",
      "content kept: " .. vim.inspect(data.cells)
    )
    for c, span in ipairs(data.col_spans) do
      assert(span >= 1, "column " .. c .. " has a positive span: " .. span)
    end
    local ok, out = within_budget(1000000, function()
      return t.align(p.rows, p.indent, { dialect = "rst-grid" })
    end)
    assert(ok, "align terminates: " .. tostring(out))
    assert(#out == 3, "three lines out, got " .. #out)
    assert(out[2]:find("a", 1, true) and out[2]:find("b", 1, true), "row rendered: " .. out[2])
  end
end

-- ---------------------------------------------------------------------------
-- row-spanning cells: both RST border forms survive a round trip

do
  -- docutils spec form: the spanning cell carries its own text past the
  -- border, which ends in `|` instead of `+`.
  local lines = {
    "+------------+------------+",
    "| body row 3 | Cells may  |",
    "+------------+ span rows. |",
    "| body row 4 |            |",
    "+------------+------------+",
  }
  for i, l in ipairs(lines) do
    assert(t.parse(lines, i, { dialect = "rst-grid" }), "line " .. i .. " is part of the table")
  end
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(
    p.start_line == 1 and p.end_line == 5,
    "whole table claimed: " .. p.start_line .. "-" .. p.end_line
  )
  local out = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  assert(#out == #lines, "line count preserved: " .. #out)
  for i = 1, #lines do
    assert(out[i] == lines[i], "line " .. i .. " unchanged: " .. out[i])
  end
end

do
  -- blank-segment form: the row-spanned column has spaces where its
  -- border rule would be.
  local lines = {
    "+------+------+",
    "| c    | d    |",
    "+      +------+",
    "|      | e    |",
    "+------+------+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.end_line == 5, "whole table claimed, got end " .. p.end_line)
  local out = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  assert(#out == 5, "line count preserved: " .. #out)
  assert(out[3] == "+   +---+", "blank border segment kept: " .. out[3])
  local p2 = assert(t.parse(out, 2, { dialect = "rst-grid" }))
  local out2 = t.align(p2.rows, p2.indent, { dialect = "rst-grid" })
  assert(table.concat(out, "\n") == table.concat(out2, "\n"), "render is a fixpoint")
end

do
  -- A row list with no cells still has to render as a table: `++` and `|`
  -- are not one.
  local out = t.align({ { cells = {}, sep = false } }, "", { dialect = "rst-grid" })
  assert(t.parse(out, 2, { dialect = "rst-grid" }), "renders back: " .. table.concat(out, "\n"))
  local two = t.align({ { cells = {}, sep = false }, { cells = {}, sep = false } }, "", {
    dialect = "rst-grid",
  })
  assert(t.parse(two, 2, { dialect = "rst-grid" }), "renders back: " .. table.concat(two, "\n"))
end

do
  -- Every segment of a row-span border may be open, leaving it with no
  -- rule character at all. pandoc reads such a line as part of the table.
  local grid = require("tablature.grid")
  assert(grid._is_border_line("+      +"), "fully open single-column border")
  assert(grid._is_border_line("+      +      +"), "fully open two-column border")
  assert(grid._is_border_line("+      + still |"), "fully open border carrying span text")
  assert(not grid._is_border_line("+++++"), "a run of `+` is a section underline, not a border")

  local lines = { "+------+", "| a    |", "+      +", "| b    |", "+------+" }
  for i = 1, #lines do
    assert(t.parse(lines, i, { dialect = "rst-grid" }), "line " .. i .. " is part of the table")
  end
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.start_line == 1 and p.end_line == 5, "whole table claimed, got end " .. p.end_line)
  local out = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  local p2 = assert(t.parse(out, 2, { dialect = "rst-grid" }))
  local out2 = t.align(p2.rows, p2.indent, { dialect = "rst-grid" })
  assert(table.concat(out, "\n") == table.concat(out2, "\n"), "render is a fixpoint")
  assert(table.concat(out, "\n"):find("b", 1, true), "the row below the span survives")
end

-- ---------------------------------------------------------------------------
-- cells past the canonical column grid widen the table instead of vanishing

do
  local lines = { "+---+---+", "| a | b | c |", "+---+---+" }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.col_count == 3, "widened to 3 columns, got " .. p.col_count)
  local out = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  assert(out[2] == "| a | b | c |", "third cell kept: " .. out[2])
  assert(out[1] == "+---+---+---+", "border widened: " .. out[1])
end

do
  -- a border narrower than its content spills past the last `+`; the
  -- spill is still a cell, not something to drop
  local lines = { "+----+---+", "| 日本 | b |", "+----+---+" }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  local joined = table.concat(p.rows[2].cells, "\1")
  assert(joined:find("日本", 1, true), "wide cell kept: " .. joined)
  assert(joined:find("b", 1, true), "spilled cell kept: " .. joined)
end

do
  -- the converse: a row missing its trailing `|` must not grow a phantom column
  local lines = { "+---+---+", "| a | b", "+---+---+" }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.col_count == 2, "still 2 columns, got " .. p.col_count)
  local out = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  assert(out[2] == "| a | b |", "row completed: " .. out[2])
end

-- ---------------------------------------------------------------------------
-- physical line span per row: a grid row can occupy several buffer lines

do
  local lines = {
    "+---+----+",
    "| a | bb |",
    "|   | cc |",
    "+---+----+",
    "| d | ee |",
    "+---+----+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  local want = { { 1, 1 }, { 2, 3 }, { 4, 4 }, { 5, 5 }, { 6, 6 } }
  assert(#p.rows == #want, "5 rows, got " .. #p.rows)
  for i, r in ipairs(p.rows) do
    assert(
      r.first_line == want[i][1] and r.last_line == want[i][2],
      "row " .. i .. " spans " .. tostring(r.first_line) .. "-" .. tostring(r.last_line)
    )
  end
end

-- ---------------------------------------------------------------------------
-- a tab is read at a stop of 8 and kept as the spaces it stood for, so the
-- border it is measured against is where the text actually reaches

do
  local lines = {
    "+-----------+---+",
    "| ab\tcd  | q |",
    "+-----------+---+",
  }
  -- The tab starts at column 4, two past the cell's own start, so it
  -- advances four columns rather than six.
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  assert(p.rows[2].cells[1] == "ab    cd", "tab expanded: " .. vim.inspect(p.rows[2].cells[1]))
  local out = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  for _, l in ipairs(out) do
    assert(not l:find("\t", 1, true), "no tab reaches the output: " .. vim.inspect(l))
  end
  assert(
    #out[1] == #out[2] and #out[2] == #out[3],
    "border and row line up:\n" .. table.concat(out, "\n")
  )
  local p2 = assert(t.parse(out, 2, { dialect = "rst-grid" }))
  assert(
    table.concat(t.align(p2.rows, p2.indent, { dialect = "rst-grid" }), "\n")
      == table.concat(out, "\n"),
    "render is a fixpoint:\n" .. table.concat(out, "\n")
  )
end

io.write("tablature grid ok\n")
os.exit(0)
