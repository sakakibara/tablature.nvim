local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

do
  local lines = {
    "| name | qty |",
    "|------+-----|",
    "| a    |   1 |",
  }
  local p = t.parse(lines, 1, { dialect = "org" })
  assert(p, "expected parse")
  assert(#p.rows == 3)
  assert(p.rows[2].sep, "row 2 is separator")
  assert(p.rows[1].cells[1] == "name")
  assert(p.indent == "")
  assert(p.start_line == 1 and p.end_line == 3)
end

do
  local lines = {
    "| name | qty |",
    "| :--- | ---:|",
    "| a    |   1 |",
  }
  local p = t.parse(lines, 1, { dialect = "markdown" })
  assert(p)
  assert(p.rows[2].sep, "md separator detected")
end

do
  local lines = {
    "  | a |",
    "  |---|",
    "  | b |",
  }
  local p = t.parse(lines, 2)
  assert(p, "indented table parses")
  assert(p.indent == "  ", "indent preserved: " .. p.indent)
end

do
  local lines = { "before", "| a |", "|---|", "| b |", "after" }
  local p1 = t.parse(lines, 2)
  assert(p1 and p1.start_line == 2 and p1.end_line == 4, "range from first line")
  local p2 = t.parse(lines, 3)
  assert(p2 and p2.start_line == 2 and p2.end_line == 4, "range from middle line")
  local p3 = t.parse(lines, 4)
  assert(p3 and p3.start_line == 2 and p3.end_line == 4, "range from last line")
end

do
  assert(t.parse({ "no table here" }, 1) == nil, "non-table → nil")
  assert(t.parse({ "| a |" }, 5) == nil, "out-of-range line → nil")
  assert(t.parse({}, 1) == nil, "empty buffer → nil")
end

do
  local lines = { "| a | b |", "| 1 | 2 |" }
  local p = t.parse(lines, 1)
  assert(p)
  assert(not p.rows[1].sep and not p.rows[2].sep, "no separator row when none present")
end

do
  local lines = { "| a |  | c |" }
  local p = t.parse(lines, 1)
  assert(p)
  assert(#p.rows[1].cells == 3, "three cells including empty")
  assert(p.rows[1].cells[2] == "")
end

do
  local lines = { "| αβ | γ |", "|----+---|", "| x  | y |" }
  local p = t.parse(lines, 1, { dialect = "org" })
  assert(p)
  assert(p.rows[1].cells[1] == "αβ", "unicode cell preserved")
end

do
  local lines = { "| a | b |", "|:-:| -:|", "| 1 | 2 |" }
  local p = t.parse(lines, 1, { dialect = "any" })
  assert(p)
  assert(p.rows[2].sep, "any-dialect detects md separator")
end

io.write("tablature parse ok\n")
os.exit(0)
