-- Conformance with Emacs `org-table-align`. Every expected block below is
-- the byte-exact output of `emacs --batch -Q -l org` running
-- `org-table-align` on the input block.

local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function align(lines)
  local p = assert(t.parse(lines, 1, { dialect = "org" }))
  return t.align(p.rows, p.indent, { dialect = "org" })
end

local function check(name, input, expected)
  local got = align(input)
  local g, e = table.concat(got, "\n"), table.concat(expected, "\n")
  assert(g == e, name .. "\n--- want\n" .. e .. "\n--- got\n" .. g)
  local twice = table.concat(align(got), "\n")
  assert(twice == g, name .. " (not idempotent)\n--- once\n" .. g .. "\n--- twice\n" .. twice)
end

-- ---------------------------------------------------------------------------
-- separator crossings + majority-numeric column

check("numeric column", {
  "| Name | Qty |",
  "|--|--|",
  "| foo | 1 |",
  "| barbaz | 22 |",
}, {
  "| Name   | Qty |",
  "|--------+-----|",
  "| foo    |   1 |",
  "| barbaz |  22 |",
})

-- ---------------------------------------------------------------------------
-- org-table-number-fraction (0.5) over the non-empty cells of a column

check("1 of 2 non-empty is numeric", {
  "| aaaa |",
  "| 1 |",
  "| xx |",
}, {
  "| aaaa |",
  "| 1    |",
  "| xx   |",
})

check("1 of 3 non-empty is numeric", {
  "| 1 |",
  "| xx |",
  "| yy |",
}, {
  "| 1  |",
  "| xx |",
  "| yy |",
})

check("2 of 3 non-empty is numeric", {
  "| 1 |",
  "| 22 |",
  "| yy |",
}, {
  "|  1 |",
  "| 22 |",
  "| yy |",
})

check("3 of 5 non-empty is numeric", {
  "| aaaa |",
  "| 1 |",
  "| xx |",
  "| 2 |",
  "| 3 |",
}, {
  "| aaaa |",
  "|    1 |",
  "|   xx |",
  "|    2 |",
  "|    3 |",
})

check("empty cells are excluded from the fraction", {
  "| head |",
  "|  |",
  "| 1 |",
  "| 2 |",
}, {
  "| head |",
  "|      |",
  "|    1 |",
  "|    2 |",
})

-- ---------------------------------------------------------------------------
-- org-table-number-regexp

check("number-like fields", {
  "| a |",
  "| 2.4e-08 |",
  "| 4.034+-0.02 |",
  "| 2.7(10) |",
  "| >3.5 |",
}, {
  "|           a |",
  "|     2.4e-08 |",
  "| 4.034+-0.02 |",
  "|     2.7(10) |",
  "|        >3.5 |",
})

check("hex, radix, nan, inf, time", {
  "| a |",
  "| 0xFF |",
  "| 2#1010 |",
  "| nan |",
  "| -inf |",
  "| 12:30 |",
}, {
  "|      a |",
  "|   0xFF |",
  "| 2#1010 |",
  "|    nan |",
  "|   -inf |",
  "|  12:30 |",
})

check("percent and exponents", {
  "| val |",
  "| 1e10 |",
  "| 2.5E-3 |",
  "| abc |",
}, {
  "|    val |",
  "|   1e10 |",
  "| 2.5E-3 |",
  "|    abc |",
})

check("number letters are case-insensitive", {
  "| a |",
  "| 0XFF |",
  "| 1D5 |",
  "| 2X10^12 |",
  "| word |",
}, {
  "|       a |",
  "|    0XFF |",
  "|     1D5 |",
  "| 2X10^12 |",
  "|    word |",
})

check("uppercase nan and inf are numeric", {
  "| a |",
  "| NAN |",
  "| INF |",
  "| xyzw |",
}, {
  "|    a |",
  "|  NAN |",
  "|  INF |",
  "| xyzw |",
})

check("trailing letters are not numeric", {
  "| a |",
  "| 1a |",
  "| abc |",
  "| 1 |",
}, {
  "| a   |",
  "| 1a  |",
  "| abc |",
  "| 1   |",
})

-- ---------------------------------------------------------------------------
-- <l> / <r> / <c> markers

check("markers align like any other cell", {
  "| head |",
  "| <r> |",
  "| a |",
  "| bb |",
}, {
  "| head |",
  "|  <r> |",
  "|    a |",
  "|   bb |",
})

check("centre marker", {
  "| headx |",
  "| <c> |",
  "| ab |",
}, {
  "| headx |",
  "|  <c>  |",
  "|  ab   |",
})

check("marker overrides the numeric majority", {
  "| n |",
  "| <l> |",
  "| 1 |",
  "| 22 |",
}, {
  "| n   |",
  "| <l> |",
  "| 1   |",
  "| 22  |",
})

check("marker with a width digit", {
  "| name | qty |",
  "| <l5> | <r10> |",
  "| a | 1 |",
  "| bbbb | 22 |",
}, {
  "| name |   qty |",
  "| <l5> | <r10> |",
  "| a    |     1 |",
  "| bbbb |    22 |",
})

check("marker below the first row", {
  "| aaaa |",
  "| bb |",
  "| <r> |",
  "| c |",
}, {
  "| aaaa |",
  "|   bb |",
  "|  <r> |",
  "|    c |",
})

check("first marker in the column wins", {
  "| a |",
  "| <r> |",
  "| <l> |",
  "| xxx |",
}, {
  "|   a |",
  "| <r> |",
  "| <l> |",
  "| xxx |",
})

-- Emacs finds the marker case-insensitively but only knows the lowercase
-- alignments, so an uppercase one fixes the column and pads as left.
check("uppercase marker fixes the column to left", {
  "| head |",
  "| <R> |",
  "| 1 |",
  "| 22 |",
}, {
  "| head |",
  "| <R>  |",
  "| 1    |",
  "| 22   |",
})

check("a bare width marker is not an alignment marker", {
  "| name |",
  "| <5> |",
  "| abc |",
}, {
  "| name |",
  "| <5>  |",
  "| abc  |",
})

-- ---------------------------------------------------------------------------
-- empty columns, short rows, indent

check("empty column keeps width 1", {
  "| a |  | b |",
  "| 1 |  | 2 |",
}, {
  "| a |   | b |",
  "| 1 |   | 2 |",
})

check("short rows are padded out", {
  "| a | b | c |",
  "| 1 |",
  "| x | y |",
}, {
  "| a | b | c |",
  "| 1 |   |   |",
  "| x | y |   |",
})

check("indent from the first row", {
  "   | a | b |",
  "   |--+--|",
  "   | 1 | 22 |",
}, {
  "   | a |  b |",
  "   |---+----|",
  "   | 1 | 22 |",
})

-- ---------------------------------------------------------------------------
-- wide characters: display width, not byte length

check("CJK column widths", {
  "| 名前 | 数量 |",
  "|--|--|",
  "| あい | 1 |",
  "| x | 22 |",
}, {
  "| 名前 | 数量 |",
  "|------+------|",
  "| あい |    1 |",
  "| x    |   22 |",
})

check("CJK with a centre marker", {
  "| <c> |",
  "| 日本 |",
  "| a |",
}, {
  "| <c>  |",
  "| 日本 |",
  "|  a   |",
})

-- ---------------------------------------------------------------------------
-- hlines

check("hline first", {
  "|--|--|",
  "| a | 1 |",
  "| b | 22 |",
}, {
  "|---+----|",
  "| a |  1 |",
  "| b | 22 |",
})

check("hline last", {
  "| a | 1 |",
  "| b | 22 |",
  "|--|--|",
}, {
  "| a |  1 |",
  "| b | 22 |",
  "|---+----|",
})

check("hline in the middle", {
  "| a | 1 |",
  "|--|--|",
  "| b | 22 |",
}, {
  "| a |  1 |",
  "|---+----|",
  "| b | 22 |",
})

check("single column", {
  "| a |",
  "|--|",
  "| 1 |",
}, {
  "| a |",
  "|---|",
  "| 1 |",
})

check("only hlines keeps its crossings", {
  "|--+--|",
  "|--+--|",
}, {
  "|---+---|",
  "|---+---|",
})

-- ---------------------------------------------------------------------------
-- A row is a rule iff the character right after the leading `|` is `-`.
-- Dashes with a space in front of them are a data cell.

check("a dash cell is data, not a rule", {
  "| item | qty |",
  "|--|--|",
  "| foo | 1 |",
  "| bar | - |",
  "| bazzz | 22 |",
}, {
  "| item  | qty |",
  "|-------+-----|",
  "| foo   |   1 |",
  "| bar   |   - |",
  "| bazzz |  22 |",
})

check("a row of dash cells is data", {
  "| a | b |",
  "| --- | --- |",
  "| 1 | 22 |",
}, {
  "| a   | b   |",
  "| --- | --- |",
  "| 1   | 22  |",
})

check("dash cells of differing length are data", {
  "| a |",
  "| - |",
  "| -- |",
  "| --- |",
}, {
  "| a   |",
  "| -   |",
  "| --  |",
  "| --- |",
})

check("a whole dash column is data", {
  "| a | - |",
  "| - | - |",
  "| bb | 1 |",
}, {
  "| a  | - |",
  "| -  | - |",
  "| bb | 1 |",
})

check("text after a leading dash is still a rule", {
  "|-x-|",
  "| aaa |",
  "| 1 |",
}, {
  "|-----|",
  "| aaa |",
  "|   1 |",
})

check("a rule keeps no cells of its own", {
  "|- a | b |",
  "| xx | yy |",
}, {
  "|----+----|",
  "| xx | yy |",
})

check("a leading dash inside a spaced cell is data", {
  "| a |",
  "| -foo |",
  "| bb |",
}, {
  "| a    |",
  "| -foo |",
  "| bb   |",
})

check("a negative number is data when the cell is spaced", {
  "| v |",
  "| -1 |",
  "| 22 |",
}, {
  "|  v |",
  "| -1 |",
  "| 22 |",
})

check("an unspaced negative number is a rule", {
  "| v |",
  "|-1|",
  "| 22 |",
}, {
  "|  v |",
  "|----|",
  "| 22 |",
})

-- ---------------------------------------------------------------------------
-- a TAB inside a cell is measured to the next tab stop, not as one column

check("tab inside a cell", {
  "| a\tb | x |",
  "|---+---|",
  "| yy | z |",
}, {
  "| a\tb | x |",
  "|-----------+---|",
  "| yy        | z |",
})

do
  local lines = { "| a | b |", "| --- | --- |", "| 1 | 22 |" }
  local org = assert(t.parse(lines, 1, { dialect = "org" }))
  assert(not org.rows[2].sep, "org reads a dash row as data")
  local md = assert(t.parse(lines, 1, { dialect = "markdown" }))
  assert(md.rows[2].sep, "markdown reads its delimiter row by content")
  local any = assert(t.parse(lines, 1, { dialect = "any" }))
  assert(any.rows[2].sep, "any reads a delimiter row by content")
end

do
  local lines = { "| a | b |", "|:---|---:|", "| 1 | 2 |" }
  for _, d in ipairs({ "markdown", "any" }) do
    local p = assert(t.parse(lines, 1, { dialect = d }))
    assert(p.rows[2].sep, d .. " reads a colon delimiter row as a separator")
  end
end

-- ---------------------------------------------------------------------------
-- markdown is governed by its own separator row and is unaffected

do
  local lines = { "| name | qty |", "| :--- | ---:|", "| a | 1 |", "| bb | 22 |" }
  local p = assert(t.parse(lines, 1, { dialect = "markdown" }))
  local out = t.align(p.rows, "", { dialect = "markdown" })
  assert(out[2] == "|:-----|----:|", "md separator keeps colons and | joins: " .. out[2])
  assert(out[1] == "| name | qty |", "md left column stays left: " .. out[1])
  assert(out[4] == "| bb   |  22 |", "md right column from the marker row: " .. out[4])
end

do
  local lines = { "| a | b |", "|---|---|", "| 1 | 2 |" }
  local p = assert(t.parse(lines, 1, { dialect = "markdown" }))
  local out = t.align(p.rows, "", { dialect = "markdown" })
  assert(out[2] == "|---|---|", "md separator has no + crossings: " .. out[2])
  assert(out[3] == "| 1 | 2 |", "md numbers are not right-aligned by majority: " .. out[3])
end

io.write("tablature org align ok\n")
os.exit(0)
