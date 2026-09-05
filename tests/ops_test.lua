local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")
local ops = t.ops

local function rows_from(lines, opts)
  local p = assert(t.parse(lines, 1, opts))
  return p.rows, p
end

-- ---------------------------------------------------------------------------
-- pure transforms

do
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.insert_row_below(rows, 1)
  assert(#out == #rows + 1)
  assert(out[2].cells[1] == "" and out[2].cells[2] == "")
end

do
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.insert_row_above(rows, 1)
  assert(out[1].cells[1] == "" and #out == #rows + 1)
end

do
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |", "| 3 | 4 |" })
  local out = ops.delete_row(rows, 3)
  assert(#out == #rows - 1)
end

do
  -- delete_row refuses to remove a separator row
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.delete_row(rows, 2)
  assert(#out == #rows, "separator row preserved")
end

do
  local rows = rows_from({ "| a | b |", "| 1 | 2 |", "| 3 | 4 |" })
  local out = ops.move_row_down(rows, 1)
  assert(out[1].cells[1] == "1" and out[2].cells[1] == "a")
end

do
  local rows = rows_from({ "| a | b |", "| 1 | 2 |", "| 3 | 4 |" })
  local out = ops.move_row_up(rows, 3)
  assert(out[2].cells[1] == "3" and out[3].cells[1] == "1")
end

do
  -- org swaps with the adjacent line whatever it is, matching
  -- `org-table-move-row`: | h | / |---| / | a | / | b | with point on `a`
  -- becomes | h | / | a | / |---| / | b |.
  local rows = rows_from({ "| h |", "|---|", "| a |", "| b |" }, { dialect = "org" })
  local out = assert(ops.move_row_up(rows, 3, "org"))
  assert(out[1].cells[1] == "h", "header stays put, got " .. tostring(out[1].cells[1]))
  assert(out[2].cells[1] == "a", "data row crossed the rule, got " .. tostring(out[2].cells[1]))
  assert(out[3].sep, "the rule moved down instead")
  assert(out[4].cells[1] == "b")
end

do
  local rows = rows_from({ "| a |", "|---|", "| h |", "| b |" }, { dialect = "org" })
  local out = assert(ops.move_row_down(rows, 1, "org"))
  assert(out[1].sep, "the rule moved up")
  assert(out[2].cells[1] == "a")
  assert(out[3].cells[1] == "h")
end

do
  -- Emacs refuses at the table edge; so do we.
  local rows = rows_from({ "| h |", "|---|", "| a |" }, { dialect = "org" })
  assert(ops.move_row_down(rows, 3, "org") == nil, "no row below the last one")
  assert(ops.move_row_up(rows, 1, "org") == nil, "no row above the first one")
end

do
  -- The markdown delimiter row is pinned right after the header.
  local rows = rows_from({ "| h |", "|---|", "| a |", "| b |" }, { dialect = "markdown" })
  assert(ops.move_row_up(rows, 3, "markdown") == nil, "data row must not cross the delimiter")
end

do
  -- `|===` bounds an asciidoc table; a row must not be moved out of it.
  local rows = rows_from({ "|===", "| a |", "| b |", "|===" }, { dialect = "asciidoc" })
  assert(ops.move_row_up(rows, 2, "asciidoc") == nil, "row must stay inside the block")
  assert(ops.move_row_down(rows, 3, "asciidoc") == nil, "row must stay inside the block")
end

do
  -- Grid borders are drawn between rows, so a move steps over them.
  local rows = rows_from({
    "+---+",
    "| a |",
    "+---+",
    "| b |",
    "+---+",
  }, { dialect = "rst-grid" })
  local out = assert(ops.move_row_down(rows, 2, "rst-grid"))
  assert(out[2].cells[1] == "b" and out[4].cells[1] == "a", "grid data rows swapped")
end

do
  -- A border is not a row, so it does not move: pandoc reads the swapped
  -- grid as an extra empty row and the swapped simple table as a paragraph.
  local grid = rows_from({ "+---+", "| a |", "+===+", "| b |", "+---+" }, { dialect = "rst-grid" })
  assert(ops.move_row_up(grid, 5, "rst-grid") == nil, "grid bottom border stays put")
  assert(ops.move_row_down(grid, 1, "rst-grid") == nil, "grid top border stays put")
  assert(ops.move_row_up(grid, 3, "rst-grid") == nil, "grid header border stays put")

  local simple = rows_from({ "===  ===", "a    b", "===  ===", "c    d", "===  ===" }, {
    dialect = "rst-simple",
  })
  assert(ops.move_row_down(simple, 1, "rst-simple") == nil, "simple top border stays put")
  assert(ops.move_row_up(simple, 5, "rst-simple") == nil, "simple bottom border stays put")
end

do
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.insert_column_right(rows, 1)
  for _, r in ipairs(out) do
    if not r.sep then
      assert(#r.cells == 3, "data rows widened")
    end
  end
end

-- ---------------------------------------------------------------------------
-- a column operation must not drop a cell that spans columns

do
  local GRID = {
    "+------+------+",
    "| aa   | bb   |",
    "+------+------+",
    "| SPANNING    |",
    "+------+------+",
    "| cc   | dd   |",
    "+------+------+",
  }
  local SIMPLE = {
    "======  ======",
    "aa      bb    ",
    "SPANNING      ",
    "--------------",
    "cc      dd    ",
    "======  ======",
  }
  local cases = {
    { lines = GRID, dialect = "rst-grid" },
    { lines = SIMPLE, dialect = "rst-simple" },
  }
  local names = {
    "insert_column_left",
    "insert_column_right",
    "move_column_right",
    "move_column_left",
    "delete_column",
  }
  for _, case in ipairs(cases) do
    for _, name in ipairs(names) do
      local rows, p = rows_from(case.lines, { dialect = case.dialect })
      local col = (name == "move_column_left") and 2 or 1
      local out = ops[name](rows, col)
      if out then
        local text = table.concat(t.align(out, p.indent, { dialect = case.dialect }), "\n")
        assert(
          text:find("SPANNING", 1, true),
          case.dialect .. " " .. name .. " lost the spanning cell:\n" .. text
        )
      end
    end
  end
end

do
  local rows = rows_from({ "| a | b | c |", "|---|---|---|", "| 1 | 2 | 3 |" })
  local out = ops.delete_column(rows, 2)
  for _, r in ipairs(out) do
    if not r.sep then
      assert(#r.cells == 2)
    end
  end
  assert(out[1].cells[1] == "a" and out[1].cells[2] == "c")
end

do
  local rows = rows_from({ "| a | b | c |", "|---|---|---|", "| 1 | 2 | 3 |" })
  local out = ops.move_column_right(rows, 1)
  assert(out[1].cells[1] == "b" and out[1].cells[2] == "a")
  assert(out[3].cells[1] == "2" and out[3].cells[2] == "1")
end

-- ---------------------------------------------------------------------------
-- exchanging two columns is refused when a span reaches across exactly one
-- of them, rather than reordering the rows that carry no span and leaving
-- the table inconsistent with itself

do
  local cases = {
    {
      dialect = "rst-grid",
      lines = {
        "+------+------+------+",
        "| aa   | bb   | cc   |",
        "+------+------+------+",
        "| SPANNING    | dd   |",
        "+------+------+------+",
      },
    },
    {
      dialect = "rst-simple",
      lines = {
        "======  ======  ======",
        "aa      bb      cc",
        "SPANNING        dd",
        "--------------  ------",
        "ee      ff      gg",
        "======  ======  ======",
      },
    },
  }
  for _, case in ipairs(cases) do
    local rows, p = rows_from(case.lines, { dialect = case.dialect })
    local before = table.concat(t.align(rows, p.indent, { dialect = case.dialect }), "\n")
    assert(before:find("SPANNING", 1, true), case.dialect .. ": the span survives a plain render")
    assert(
      ops.move_column_right(rows, 2) == nil,
      case.dialect .. ": the span covers column 2 but not 3"
    )
    assert(
      ops.move_column_left(rows, 3) == nil,
      case.dialect .. ": the same exchange asked for from the other side"
    )
    -- The span covers both 1 and 2, so exchanging them stays allowed.
    local inside = assert(
      ops.move_column_left(rows, 2),
      case.dialect .. ": an exchange inside one span is allowed"
    )
    local text = table.concat(t.align(inside, p.indent, { dialect = case.dialect }), "\n")
    assert(text:find("SPANNING", 1, true), case.dialect .. ": the span keeps its text:\n" .. text)
  end
end

-- ---------------------------------------------------------------------------
-- a row inserted from a border lands inside the table, not outside it

do
  local cases = {
    {
      dialect = "rst-grid",
      lines = { "+---+---+", "| a | b |", "+---+---+" },
    },
    {
      dialect = "rst-simple",
      lines = { "===  ===", "a    b", "===  ===" },
    },
  }
  for _, case in ipairs(cases) do
    local rows, p = rows_from(case.lines, { dialect = case.dialect })
    local o = { dialect = case.dialect }
    for _, job in ipairs({
      { "insert_row_above", 1 },
      { "insert_row_below", #rows },
    }) do
      local out, at = ops[job[1]](rows, job[2], case.dialect)
      assert(
        out[1].sep and out[#out].sep,
        case.dialect .. " " .. job[1] .. ": the table still starts and ends on a border"
      )
      assert(not out[at].sep, case.dialect .. " " .. job[1] .. ": the new row is a data row")
      local back = assert(
        t.parse(t.align(out, p.indent, o), 1, o),
        case.dialect .. " " .. job[1] .. ": the result re-parses"
      )
      local n = 0
      for _, r in ipairs(back.rows) do
        if not r.sep then
          n = n + 1
        end
      end
      assert(n == 2, case.dialect .. " " .. job[1] .. ": the new row is in the table, got " .. n)
    end
  end
end

-- ---------------------------------------------------------------------------
-- sort

do
  local rows = rows_from({
    "| name | qty |",
    "|------|-----|",
    "| c    | 3   |",
    "| a    | 1   |",
    "| b    | 2   |",
  })
  local out = ops.sort(rows, 1, "asc", "alpha", 3)
  assert(out[3].cells[1] == "a")
  assert(out[5].cells[1] == "c")
end

do
  local rows = rows_from({
    "| name | qty |",
    "|------|-----|",
    "| c    | 30  |",
    "| a    | 100 |",
    "| b    | 5   |",
  })
  local out = ops.sort(rows, 2, "asc", "numeric", 3)
  assert(out[3].cells[2] == "5")
  assert(out[5].cells[2] == "100")
end

do
  -- auto: detect numeric column from majority of values
  local rows = rows_from({
    "| n |",
    "|---|",
    "| 10 |",
    "| 2 |",
    "| 100 |",
  })
  local out = ops.sort(rows, 1, "asc", "auto", 3)
  assert(out[3].cells[1] == "2", "auto-detected numeric: " .. out[3].cells[1])
end

do
  -- `org-table-sort-lines` narrows to the run between the nearest rules.
  local rows = rows_from({
    "| z | 1 |",
    "| a | 2 |",
    "|---+---|",
    "| q | 3 |",
    "| p | 4 |",
  }, { dialect = "org" })
  local out = assert(ops.sort(rows, 1, "asc", "alpha", 4))
  assert(out[1].cells[1] == "z" and out[2].cells[1] == "a", "block above the rule untouched")
  assert(out[4].cells[1] == "p" and out[5].cells[1] == "q", "block at the cursor sorted")

  local up = assert(ops.sort(rows, 1, "asc", "alpha", 1))
  assert(up[1].cells[1] == "a" and up[2].cells[1] == "z", "block at the cursor sorted")
  assert(up[4].cells[1] == "q" and up[5].cells[1] == "p", "block below the rule untouched")
end

do
  local rows = rows_from({ "| a |", "|---|", "| b |" }, { dialect = "org" })
  assert(ops.sort(rows, 1, "asc", "alpha", 2) == nil, "a rule is not a sortable row")
end

do
  -- A NaN in a mostly-numeric column must not scramble the run.
  local rows = rows_from({
    "| n |",
    "|---|",
    "| 3 |",
    "| nan |",
    "| 1 |",
    "| 2 |",
  }, { dialect = "org" })
  local out = assert(ops.sort(rows, 1, "asc", "numeric", 3))
  local got = {}
  for i = 3, 6 do
    got[#got + 1] = out[i].cells[1]
  end
  assert(table.concat(got, ",") == "1,2,3,nan", "got " .. table.concat(got, ","))
end

-- ---------------------------------------------------------------------------
-- promote / demote header

do
  local rows = rows_from({ "| a | b |", "| 1 | 2 |" })
  local out = ops.promote_to_header(rows, 1, "org")
  assert(#out == 3 and out[2].sep, "separator inserted after row 1")
end

do
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.demote_from_header(rows, 1, "org")
  assert(#out == 2 and not out[2].sep, "separator removed")
end

do
  local rows = rows_from({ "|name|qty|", "|a|1|" }, { dialect = "jira" })
  local out = ops.promote_to_header(rows, 1, "jira")
  assert(out[1].header)
end

-- ---------------------------------------------------------------------------
-- the row clone is total: every field a parser records survives a
-- structural op, and no array is shared with the source row

local function same(a, b, where)
  assert(type(a) == type(b), where .. ": " .. type(a) .. " vs " .. type(b))
  if type(a) ~= "table" then
    assert(a == b, where .. ": " .. tostring(a) .. " vs " .. tostring(b))
    return
  end
  assert(a ~= b, where .. ": shared table")
  for k, v in pairs(a) do
    same(v, b[k], where .. "." .. tostring(k))
  end
  for k in pairs(b) do
    assert(a[k] ~= nil, where .. ": extra key " .. tostring(k))
  end
end

do
  local cases = {
    {
      name = "grid",
      opts = { dialect = "rst-grid" },
      lines = {
        "+------+------+",
        "| col1 | col2 |",
        "+======+======+",
        "| spans both  |",
        "+------+------+",
        "| c    | d    |",
        "+      +------+",
        "|      | e    |",
        "+------+------+",
      },
    },
    {
      name = "simple",
      opts = { dialect = "rst-simple" },
      lines = {
        "=====  =====  ======",
        "Inputs        Output",
        "------------  ------",
        "A      B      A or B",
        "=====  =====  ======",
      },
    },
    {
      name = "pipe",
      opts = { dialect = "org" },
      lines = { "| a | b |", "|---+---|", "| 1 | 2 |" },
    },
    {
      name = "jira",
      opts = { dialect = "jira" },
      lines = { "||name||qty||", "|a|1|" },
    },
  }
  for _, case in ipairs(cases) do
    local rows = rows_from(case.lines, case.opts)
    local out = ops.insert_row_below(rows, #rows)
    for i, r in ipairs(rows) do
      same(r, out[i], case.name .. " row " .. i)
    end
  end
end

-- ---------------------------------------------------------------------------
-- delete_row in a border-drawn dialect must not leave two borders touching:
-- pandoc reads a doubled `+---+---+` as an extra empty row

do
  local lines = {
    "+---+",
    "| a |",
    "+---+",
    "| b |",
    "+---+",
    "| c |",
    "+---+",
  }
  local rows = rows_from(lines, { dialect = "rst-grid" })
  local out = ops.delete_row(rows, 4, "rst-grid")
  for i = 2, #out do
    assert(not (out[i].sep and out[i - 1].sep), "no adjacent borders at " .. i)
  end
  local n_data = 0
  for _, r in ipairs(out) do
    if not r.sep then
      n_data = n_data + 1
    end
  end
  assert(n_data == 2, "two data rows left, got " .. n_data)
end

do
  -- the surviving border of a collapsed pair keeps the header marking
  local rows = rows_from({ "+---+", "| h |", "+===+", "| a |", "+---+" }, { dialect = "rst-grid" })
  local out = ops.delete_row(rows, 4, "rst-grid")
  assert(#out == 3, "three rows left, got " .. #out)
  assert(out[3].sep and out[3].header_sep, "header border survived")
end

do
  -- a table with nothing but borders left is no longer a table
  local rows = rows_from({ "+---+---+", "| a | b |", "+---+---+" }, { dialect = "rst-grid" })
  local out = ops.delete_row(rows, 2, "rst-grid")
  assert(#out == 0, "no rows left, got " .. #out)
end

do
  -- two `=` borders left touching collapse into one
  local lines = { "=====  =====", "h1     h2", "=====  =====", "a      b", "=====  =====" }
  local rows = rows_from(lines, { dialect = "rst-simple" })
  local out = ops.delete_row(rows, 4, "rst-simple")
  assert(#out == 3, "three rows left, got " .. #out)
  assert(out[3].sep_char == "=", "a `=` border closes the table: " .. tostring(out[3].sep_char))
end

do
  -- a `-` rule groups the row above it, so it is not a border to collapse:
  -- dropping it splits the spanning cell at the column boundary
  local lines = {
    "=====  =====  ======",
    "Inputs        Output",
    "------------  ------",
    "A      B      A or B",
    "=====  =====  ======",
  }
  local rows = rows_from(lines, { dialect = "rst-simple" })
  local out = ops.delete_row(rows, 4, "rst-simple")
  assert(#out == 4, "the span rule stayed, got " .. #out .. " rows")
  assert(out[3].sep_char == "-", "span rule: " .. tostring(out[3].sep_char))
  assert(out[4].sep_char == "=", "bottom border: " .. tostring(out[4].sep_char))
end

do
  -- a pipe rule is a row in its own right, so nothing is collapsed
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.delete_row(rows, 3, "markdown")
  assert(#out == 2 and out[2].sep, "the delimiter row stays")
end

io.write("tablature ops ok\n")
os.exit(0)
