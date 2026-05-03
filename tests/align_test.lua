local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function parse(lines, opts)
  return assert(t.parse(lines, 1, opts))
end

do
  local lines = { "|name|qty|", "|----|---|", "|a|  1|" }
  local p = parse(lines)
  local out = t.align(p.rows, "")
  for _, l in ipairs(out) do
    assert(l:sub(1, 1) == "|" and l:sub(-1) == "|", "row starts/ends with |: " .. l)
  end
  assert(out[1]:find("name"), "header preserved")
  assert(out[3]:find("a") and out[3]:find("1"), "data cells present")
end

do
  local lines = { "| name | qty |", "| <l>  | <r> |", "| a    |   1 |" }
  local p = parse(lines, { dialect = "org" })
  local out = t.align(p.rows, "", { dialect = "org" })
  assert(out[3]:match("|%s+1 |"), "right-aligned 1 in: " .. out[3])
end

do
  local lines = { "| a | b | c |", "| <c> | <c> | <c> |", "| x | y | z |" }
  local p = parse(lines, { dialect = "org" })
  local out = t.align(p.rows, "", { dialect = "org" })
  assert(out[3]:match("|%s+x%s+|"), "centered single char: " .. out[3])
end

do
  local lines = { "| name | qty |", "| :--- | ---:|", "| a    | 1   |" }
  local p = parse(lines, { dialect = "markdown" })
  local out = t.align(p.rows, "", { dialect = "markdown" })
  assert(out[2]:find(":"), "md align output should contain colon: " .. out[2])
  assert(out[3]:match("|%s+1 |"), "right-aligned 1 in: " .. out[3])
end

do
  local lines = { "| a | b | c |", "| :- |:-:| -: |", "| x | y | z |" }
  local p = parse(lines, { dialect = "markdown" })
  local out = t.align(p.rows, "", { dialect = "markdown" })
  assert(
    out[2]:match("^|:[-]+|:[-]+:|[-]+:|$"),
    "md separator preserves all three alignments: " .. out[2]
  )
end

do
  local lines = { "|short|", "|---|", "|a much longer cell|" }
  local p = parse(lines)
  local out = t.align(p.rows, "")
  assert(#out[1] == #out[3], "header width = data width")
  assert(#out[2] == #out[3], "separator width = data width")
end

do
  local lines = { "  |a|", "  |--|", "  |b|" }
  local p = parse(lines)
  local out = t.align(p.rows, "  ")
  for _, l in ipairs(out) do
    assert(l:sub(1, 2) == "  ", "indent preserved: " .. l)
  end
end

do
  local lines = { "|a|", "|-|", "|b|" }
  local p = parse(lines)
  local out = t.align(p.rows, "")
  assert(#out == 3)
  assert(out[1]:match("^|%s+a%s+|$"), "single column data: " .. out[1])
end

do
  local lines = { "| a | b |", "| 1 | 2 |", "| 3 | 4 |" }
  local p = parse(lines)
  local out = t.align(p.rows, "")
  assert(#out == 3, "no separator output rows when none present")
  for _, l in ipairs(out) do
    assert(not l:match("^|%-+"), "no separator row injected: " .. l)
  end
end

io.write("tablature align ok\n")
os.exit(0)
