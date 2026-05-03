local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

-- ---------------------------------------------------------------------------
-- markdown

do
  local lines = {
    "| name | qty |",
    "| :--- | ---:|",
    "| a    | 1   |",
  }
  local p = t.parse(lines, 1, { dialect = "markdown" })
  assert(p)
  assert(p.format == "pipe")
  assert(p.rows[2].sep)
  local out = t.align(p.rows, "", { dialect = "markdown" })
  assert(out[2]:find(":"), "alignment colon preserved: " .. out[2])
end

-- ---------------------------------------------------------------------------
-- asciidoc

do
  local lines = {
    "|===",
    "| name | qty",
    "| a    | 1",
    "|===",
  }
  local p = t.parse(lines, 2, { dialect = "asciidoc" })
  assert(p, "asciidoc parses")
  assert(p.rows[1].block, "first row is |=== block")
  assert(p.rows[4].block, "last row is |=== block")
  assert(not p.rows[2].sep and not p.rows[3].sep)
  local out = t.align(p.rows, "", { dialect = "asciidoc" })
  assert(out[1] == "|===", "block top: " .. out[1])
  assert(out[#out] == "|===", "block bottom: " .. out[#out])
  assert(out[2]:sub(1, 1) == "|" and out[2]:sub(-1) == "|", "data row: " .. out[2])
end

-- ---------------------------------------------------------------------------
-- jira

do
  local lines = {
    "||name||qty||",
    "|a|1|",
    "|bb|22|",
  }
  local p = t.parse(lines, 1, { dialect = "jira" })
  assert(p)
  assert(p.rows[1].header, "jira `||...||` row marked as header")
  assert(not p.rows[2].header)
  local out = t.align(p.rows, "", { dialect = "jira" })
  assert(out[1]:sub(1, 2) == "||", "jira header rendered with ||: " .. out[1])
  assert(out[1]:sub(-2) == "||")
  assert(out[2]:sub(1, 2) ~= "||", "data row uses single |: " .. out[2])
end

-- ---------------------------------------------------------------------------
-- rst-grid

do
  local lines = {
    "+------+-----+",
    "| name | qty |",
    "+======+=====+",
    "| a    | 1   |",
    "+------+-----+",
    "| bb   | 22  |",
    "+------+-----+",
  }
  local p = t.parse(lines, 2, { dialect = "rst-grid" })
  assert(p, "rst-grid parses")
  assert(p.format == "grid")
  assert(p.rows[1].sep, "border row 1")
  assert(p.rows[3].sep and p.rows[3].header_sep, "header sep on row 3")
  local out = t.align(p.rows, "", { dialect = "rst-grid" })
  assert(out[1]:sub(1, 1) == "+", "border starts with +: " .. out[1])
  assert(out[1]:find("-"), "border has dashes")
  assert(out[3]:find("=", 1, true), "header sep has =: " .. out[3])
end

-- ---------------------------------------------------------------------------
-- rst-simple

do
  local lines = {
    "=====  =====  ======",
    " col1   col2   col3",
    "=====  =====  ======",
    " a      b      c",
    " d      ee     f",
    "=====  =====  ======",
  }
  local p = t.parse(lines, 2, { dialect = "rst-simple" })
  assert(p, "rst-simple parses")
  assert(p.format == "simple")
  assert(p.rows[1].sep and p.rows[1].top, "top separator")
  assert(p.rows[#p.rows].sep and p.rows[#p.rows].bottom, "bottom separator")
  local data_count = 0
  for _, r in ipairs(p.rows) do
    if not r.sep then
      data_count = data_count + 1
    end
  end
  assert(data_count == 3, "3 data rows including header line")
  local out = t.align(p.rows, "", { dialect = "rst-simple" })
  assert(out[1]:match("^=+%s+=+%s+=+$"), "top separator: " .. out[1])
  assert(out[#out]:match("^=+%s+=+%s+=+$"), "bottom separator: " .. out[#out])
end

-- ---------------------------------------------------------------------------
-- any (auto-detect)

do
  local lines = { "| a | b |", "|---|---|", "| 1 | 2 |" }
  local p = t.parse(lines, 1, { dialect = "any" })
  assert(p and p.format == "pipe")
end

do
  local lines = { "+---+---+", "| a | b |", "+---+---+" }
  local p = t.parse(lines, 1, { dialect = "any" })
  assert(p and p.format == "grid", "auto detects grid")
end

do
  local lines = { "===  ===", " a    b", "===  ===" }
  local p = t.parse(lines, 2, { dialect = "any" })
  assert(p and p.format == "simple", "auto detects simple")
end

io.write("tablature dialects ok\n")
os.exit(0)
