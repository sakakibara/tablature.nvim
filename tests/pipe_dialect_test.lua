-- Non-org pipe dialects: what markdown / GFM and AsciiDoc require of the
-- parser and the emitter, and what `any` has to preserve when it stands in
-- for either of them.

local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function align(lines, dialect)
  local p = assert(t.parse(lines, 1, { dialect = dialect }))
  return t.align(p.rows, p.indent, { dialect = p.dialect })
end

local function check(name, dialect, input, expected)
  local got = align(input, dialect)
  local g, e = table.concat(got, "\n"), table.concat(expected, "\n")
  assert(g == e, name .. "\n--- want\n" .. e .. "\n--- got\n" .. g)
  local twice = table.concat(align(got, dialect), "\n")
  assert(twice == g, name .. " (not idempotent)\n--- once\n" .. g .. "\n--- twice\n" .. twice)
end

-- ---------------------------------------------------------------------------
-- `any` writes the markdown delimiter row it read

for _, d in ipairs({ "markdown", "any" }) do
  check("colon delimiter survives realign (" .. d .. ")", d, {
    "| name | qty | note |",
    "|:-----|----:|:----:|",
    "| a | 1 | ok |",
  }, {
    "| name | qty | note |",
    "|:-----|----:|:----:|",
    "| a    |   1 |  ok  |",
  })
end

do
  local p = assert(t.parse({ "| a | b |", "|:--|--:|", "| 1 | 2 |" }, 1, { dialect = "any" }))
  local out = t.align(p.rows, p.indent, { dialect = "any" })
  assert(out[2] == "|:--|--:|", "any keeps the colons it parsed: " .. out[2])
end

-- An org marker row still wins under `any`, and its separator stays plain.
check("org marker row under any", "any", {
  "| a | b |",
  "| <r> | <l> |",
  "|---|---|",
  "| 1 | 22 |",
}, {
  "|   a | b   |",
  "| <r> | <l> |",
  "|-----|-----|",
  "|   1 | 22  |",
})

-- ---------------------------------------------------------------------------
-- a column with no colon keeps plain dashes

for _, d in ipairs({ "markdown", "any" }) do
  check("colon-less column stays colon-less (" .. d .. ")", d, {
    "| a | b |",
    "|:--|---|",
    "| 1 | 2 |",
  }, {
    "| a | b |",
    "|:--|---|",
    "| 1 | 2 |",
  })
end

-- ---------------------------------------------------------------------------
-- AsciiDoc `|===` is a block delimiter, never a row

for _, d in ipairs({ "asciidoc", "any" }) do
  check("|=== stays a block delimiter (" .. d .. ")", d, {
    "|===",
    "| name | qty",
    "| a | 1",
    "|===",
  }, {
    "|===",
    "| name | qty |",
    "| a    | 1   |",
    "|===",
  })
end

-- Org reads `|===` as a data cell, the way `org-table-align` does.
do
  local p = assert(t.parse({ "|===", "| a | b |" }, 1, { dialect = "org" }))
  assert(not p.rows[1].block, "org has no block rows")
  assert(p.rows[1].cells[1] == "===", "org cell: " .. tostring(p.rows[1].cells[1]))
end

-- ---------------------------------------------------------------------------
-- GFM has one delimiter row, immediately after the header

for _, d in ipairs({ "markdown", "any" }) do
  check("an all-dash body row is data (" .. d .. ")", d, {
    "| feature | status | owner |",
    "|---------|--------|-------|",
    "| login | done | ann |",
    "| - | - | - |",
    "| logout | wip | bob |",
  }, {
    "| feature | status | owner |",
    "|---------|--------|-------|",
    "| login   | done   | ann   |",
    "| -       | -      | -     |",
    "| logout  | wip    | bob   |",
  })

  local p = assert(t.parse({ "| a | b |", "|---|---|", "| --- | --- |" }, 1, { dialect = d }))
  assert(p.rows[2].sep, d .. " delimiter row after the header")
  assert(not p.rows[3].sep, d .. " later dash row stays data")
end

-- `any` still has to serve org, whose rules sit anywhere in the table.
do
  local lines = { "| a | b |", "|---+---|", "| 1 | 2 |", "|---+---|", "| 3 | 4 |" }
  local p = assert(t.parse(lines, 1, { dialect = "any" }))
  assert(p.rows[2].sep and p.rows[4].sep, "any keeps org rules at any position")
end

-- ---------------------------------------------------------------------------
-- `\|` is a literal pipe in GFM, not a cell boundary

for _, d in ipairs({ "markdown", "any" }) do
  local p = assert(t.parse({ "| a | b |", "|---|---|", "| x \\| y | z |" }, 1, { dialect = d }))
  assert(#p.rows[3].cells == 2, d .. " escaped pipe keeps two cells")
  assert(p.rows[3].cells[1] == "x \\| y", d .. " cell: " .. p.rows[3].cells[1])

  check("escaped pipe round-trips (" .. d .. ")", d, {
    "| a | b |",
    "|---|---|",
    "| x \\| y | z |",
  }, {
    "| a      | b |",
    "|--------|---|",
    "| x \\| y | z |",
  })

  -- An escaped trailing pipe is content, so the row loses its terminator.
  local q = assert(t.parse({ "| a | b \\|" }, 1, { dialect = d }))
  assert(#q.rows[1].cells == 2, d .. " escaped trailing pipe: " .. #q.rows[1].cells)
  assert(q.rows[1].cells[2] == "b \\|", d .. " trailing cell: " .. q.rows[1].cells[2])

  -- `\\` is an escaped backslash, so the pipe after it does delimit.
  local r = assert(t.parse({ "| x \\\\| y |" }, 1, { dialect = d }))
  assert(#r.rows[1].cells == 2, d .. " even backslashes still split")
end

-- Org has no pipe escape: `| a \| b | c |` is three cells there.
do
  local p = assert(t.parse({ "| a \\| b | c |" }, 1, { dialect = "org" }))
  assert(#p.rows[1].cells == 3, "org splits on every pipe")
end

io.write("tablature pipe dialect ok\n")
os.exit(0)
