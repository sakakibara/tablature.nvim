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
  local rows = rows_from({ "| a | b |", "|---|---|", "| 1 | 2 |" })
  local out = ops.insert_column_right(rows, 1)
  for _, r in ipairs(out) do
    if not r.sep then
      assert(#r.cells == 3, "data rows widened")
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
-- sort

do
  local rows = rows_from({
    "| name | qty |",
    "|------|-----|",
    "| c    | 3   |",
    "| a    | 1   |",
    "| b    | 2   |",
  })
  local out = ops.sort(rows, 1, "asc", "alpha")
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
  local out = ops.sort(rows, 2, "asc", "numeric")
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
  local out = ops.sort(rows, 1, "asc", "auto")
  assert(out[3].cells[1] == "2", "auto-detected numeric: " .. out[3].cells[1])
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

io.write("tablature ops ok\n")
os.exit(0)
