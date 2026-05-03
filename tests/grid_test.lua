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

io.write("tablature grid ok\n")
os.exit(0)
