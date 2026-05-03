local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")
local io_mod = require("tablature.io")

-- ---------------------------------------------------------------------------
-- CSV parse: simple

do
  local cells = io_mod.parse_csv("a,b,c\n1,2,3\n")
  assert(#cells == 2, "two rows")
  assert(cells[1][1] == "a" and cells[1][3] == "c")
  assert(cells[2][2] == "2")
end

-- ---------------------------------------------------------------------------
-- CSV parse: quoted fields with embedded commas, quotes, newlines

do
  local cells = io_mod.parse_csv('"a,b","with ""quote""",c\nd,e,f')
  assert(cells[1][1] == "a,b")
  assert(cells[1][2] == 'with "quote"')
  assert(cells[1][3] == "c")
  assert(cells[2][3] == "f")
end

do
  local cells = io_mod.parse_csv('"line1\nline2",b')
  assert(cells[1][1] == "line1\nline2")
  assert(cells[1][2] == "b")
end

-- ---------------------------------------------------------------------------
-- TSV parse

do
  local cells = io_mod.parse_tsv("a\tb\tc\n1\t2\t3")
  assert(cells[1][2] == "b")
  assert(cells[2][3] == "3")
end

-- ---------------------------------------------------------------------------
-- to_csv: round-trip

do
  local cells = {
    { "name", "qty" },
    { "alice", "1" },
    { "bob, the builder", "22" },
  }
  local rows = io_mod.rows_from_cells(cells, { header = true })
  local text = io_mod.to_csv(rows)
  assert(text:find("name,qty"))
  assert(text:find('"bob, the builder",22'), "comma quoted: " .. text)
end

-- ---------------------------------------------------------------------------
-- convert: org → markdown

do
  local lines = { "| a | b |", "|---+---|", "| 1 | 2 |" }
  local p = assert(t.parse(lines, 1, { dialect = "org" }))
  local out = io_mod.convert(p, "markdown")
  assert(out[1]:find("|"))
  -- markdown separator should not have `+`
  local sep = out[2]
  assert(not sep:find("+", 1, true), "md sep no +: " .. sep)
end

-- ---------------------------------------------------------------------------
-- buffer-level import_csv + export_csv round-trip

do
  local tmp_csv = vim.fn.tempname() .. ".csv"
  local f = io.open(tmp_csv, "w")
  f:write("name,qty\nalice,1\nbob,22\n")
  f:close()

  local buf = vim.api.nvim_create_buf(false, true)
  assert(t.import_csv(buf, 1, tmp_csv, { dialect = "org" }))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  assert(#lines >= 4, "imported >= 4 lines, got " .. #lines)
  assert(lines[1]:find("name") and lines[1]:find("qty"), "header: " .. lines[1])

  -- now export back
  local tmp_out = vim.fn.tempname() .. ".csv"
  assert(t.export_csv(buf, 1, tmp_out))
  local f2 = io.open(tmp_out, "r")
  local content = f2:read("*a")
  f2:close()
  assert(content:find("name"))
  assert(content:find("alice"))
  assert(content:find("22"))

  os.remove(tmp_csv)
  os.remove(tmp_out)
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- convert: rst-grid (with multi-line cell) → markdown flattens cells

do
  local lines = {
    "+----+-------+",
    "| a  | line1 |",
    "|    | line2 |",
    "+----+-------+",
    "| c  | d     |",
    "+----+-------+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  local out = io_mod.convert(p, "markdown")
  for _, l in ipairs(out) do
    assert(not l:find("\n", 1, true), "no embedded newline in: " .. l)
  end
  -- Multi-line content joined with "; "
  local found_joined = false
  for _, l in ipairs(out) do
    if l:find("line1; line2") then
      found_joined = true
      break
    end
  end
  assert(found_joined, "multi-line cell joined with `; ` in markdown output")
end

-- ---------------------------------------------------------------------------
-- copy_cell_down

do
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "| a | b |",
    "|---|---|",
    "| 1 | 2 |",
    "|   |   |",
  })
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_win_set_cursor(0, { 4, 2 })
  assert(t.copy_cell_down(buf, { dialect = "org" }))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  assert(lines[4]:find("1"), "copied 1 from above: " .. lines[4])
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- convert (buffer-level): org → markdown

do
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "| a | b |",
    "|---+---|",
    "| 1 | 2 |",
  })
  assert(t.convert(buf, 1, "markdown", { dialect = "org" }))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  -- markdown separator without `+`
  assert(not lines[2]:find("+", 1, true), "md sep: " .. lines[2])
  vim.api.nvim_buf_delete(buf, { force = true })
end

io.write("tablature io ok\n")
os.exit(0)
