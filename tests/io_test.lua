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

-- A bare CR ends a record for a reader, so RFC 4180 quotes it; python's
-- csv module writes `x,"\r"` and reads the field back whole.
do
  local rows = { { cells = { "x", "\r" } }, { cells = { "y", "z" } } }
  local text = io_mod.to_csv(rows, { delim = "," })
  assert(text == 'x,"\r"\ny,z', "CR quoted: " .. vim.inspect(text))
  local back = io_mod.parse_csv(text, { delim = "," })
  assert(back[1][2] == "\r", "CR survives the round trip: " .. vim.inspect(back))
  assert(back[2][1] == "y" and back[2][2] == "z", "the next record is intact")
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

-- ---------------------------------------------------------------------------
-- CSV parse: a bare quote inside an unquoted field is literal text and does
-- not swallow the following records, the way RFC 4180 readers behave.

do
  local cells = io_mod.parse_csv('size,note\n5" pipe,ok\nb,c\n')
  assert(#cells == 3, "three records, got " .. #cells)
  assert(cells[2][1] == '5" pipe', "inches mark kept: " .. cells[2][1])
  assert(cells[2][2] == "ok", "field not merged with the next line: " .. cells[2][2])
  assert(cells[3][1] == "b" and cells[3][2] == "c")
end

do
  local cells = io_mod.parse_csv("a,b,\n")
  assert(#cells[1] == 3 and cells[1][3] == "", "empty trailing field")
  cells = io_mod.parse_csv('x,"y"\r\nz,w\r\n')
  assert(#cells == 2 and cells[1][2] == "y" and cells[2][1] == "z", "CRLF records")
  cells = io_mod.parse_csv('"a"b,c\n')
  assert(cells[1][1] == "ab", "text after a closing quote stays in the field")
  cells = io_mod.parse_csv('"unterminated,b\n')
  assert(#cells == 1 and cells[1][1] == "unterminated,b\n", "unterminated quote runs to EOF")
end

-- ---------------------------------------------------------------------------
-- import_csv: a newline inside a quoted field must not reach set_lines

do
  local tmp = vim.fn.tempname() .. ".csv"
  local f = io.open(tmp, "w")
  f:write('name,note\nx,"line1\nline2"\n')
  f:close()

  local buf = vim.api.nvim_create_buf(false, true)
  assert(t.import_csv(buf, 1, tmp, { dialect = "org" }))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  for _, l in ipairs(lines) do
    assert(not l:find("\n", 1, true), "no embedded newline in: " .. l)
  end
  assert(lines[3]:find("line1; line2", 1, true), "multi-line cell flattened: " .. lines[3])
  vim.api.nvim_buf_delete(buf, { force = true })

  local gbuf = vim.api.nvim_create_buf(false, true)
  assert(t.import_csv(gbuf, 1, tmp, { dialect = "rst-grid" }))
  local joined = table.concat(vim.api.nvim_buf_get_lines(gbuf, 0, -1, false), "\n")
  assert(joined:find("line1", 1, true) and joined:find("line2", 1, true))
  assert(not joined:find("line1; line2", 1, true), "rst-grid keeps the cell's own lines")
  vim.api.nvim_buf_delete(gbuf, { force = true })
  os.remove(tmp)
end

-- ---------------------------------------------------------------------------
-- export_csv of a multi-line grid cell round-trips back through import_csv

do
  local tmp = vim.fn.tempname() .. ".csv"
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "+---+---+",
    "| a | b |",
    "|   | c |",
    "+---+---+",
  })
  assert(t.export_csv(buf, 2, tmp, { dialect = "rst-grid" }))
  local f = io.open(tmp, "r")
  local text = f:read("*a")
  f:close()
  assert(text:find('"b\nc"', 1, true), "multi-line cell quoted per RFC 4180: " .. text)

  local back = vim.api.nvim_create_buf(false, true)
  assert(t.import_csv(back, 1, tmp, { dialect = "org" }))
  vim.api.nvim_buf_delete(back, { force = true })
  vim.api.nvim_buf_delete(buf, { force = true })
  os.remove(tmp)
end

-- ---------------------------------------------------------------------------
-- convert: the header marker is translated into each target's own idiom

do
  local lines = { "| a | b |", "|---+---|", "| 1 | 2 |" }
  local p = assert(t.parse(lines, 1, { dialect = "org" }))

  local rst = io_mod.convert(p, "rst-simple")
  assert(#rst == 5, "top and bottom borders added, got " .. #rst)
  assert(rst[1]:match("^=+%s+=+$"), "top border: " .. rst[1])
  assert(rst[3]:match("^=+%s+=+$"), "header border: " .. rst[3])
  assert(rst[5]:match("^=+%s+=+$"), "bottom border: " .. rst[5])

  local adoc = io_mod.convert(p, "asciidoc")
  assert(adoc[1] == "|===" and adoc[#adoc] == "|===", "block delimiters: " .. adoc[1])
  for _, l in ipairs(adoc) do
    assert(not l:match("^|%-"), "no rule row survives: " .. l)
  end

  local jira = io_mod.convert(p, "jira")
  assert(#jira == 2, "rule row dropped, got " .. #jira)
  assert(jira[1]:match("^||.*||$"), "header re-emitted with `||`: " .. jira[1])
  assert(jira[2]:match("^|[^|].*|$"), "data row keeps single pipes: " .. jira[2])

  local gridout = io_mod.convert(p, "rst-grid")
  assert(gridout[3]:match("^%+=+%+=+%+$"), "header border uses `=`: " .. gridout[3])
end

do
  -- Going the other way, a jira header row becomes an org rule.
  local lines = { "||a||b||", "|1|2|" }
  local p = assert(t.parse(lines, 1, { dialect = "jira" }))
  local org = io_mod.convert(p, "org")
  assert(#org == 3 and org[2]:match("^|%-"), "rule inserted after the header: " .. org[2])
end

do
  -- A grid table's outer borders are structure, not rules.
  local lines = { "+---+---+", "| a | b |", "+===+===+", "| 1 | 2 |", "+---+---+" }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))
  local org = io_mod.convert(p, "org")
  assert(#org == 3, "no leading or trailing rule row, got " .. #org)
  assert(org[2]:match("^|%-"), "header rule kept: " .. org[2])
end

-- ---------------------------------------------------------------------------
-- convert carries the spans the source recorded into every target that can
-- spell them, and spells none it cannot

do
  local lines = {
    "+------+------+",
    "| col1 | col2 |",
    "+======+======+",
    "| spans both  |",
    "+------+------+",
    "| c    | d    |",
    "+      +------+",
    "|      | e    |",
    "+------+------+",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-grid" }))

  local out = io_mod.convert(p, "rst-grid")
  assert(
    table.concat(out, "\n") == table.concat(lines, "\n"),
    "grid round trip:\n" .. table.concat(out, "\n")
  )

  local md = io_mod.convert(p, "markdown")
  assert(#md == 5, "one delimiter row only, got " .. #md .. ":\n" .. table.concat(md, "\n"))
  assert(md[2]:match("^|%-"), "the delimiter follows the header: " .. md[2])
  for i = 3, #md do
    assert(not md[i]:match("^|%-"), "no rule between body rows: " .. md[i])
  end
end

-- Markdown puts its delimiter on line two whatever the source did with its
-- own rules; anywhere else pandoc reads the result as a paragraph.
do
  local cases = {
    { "| a | b |", "| c | d |", "|---+---|", "| e | f |" },
    { "| a | b |", "| c | d |" },
    { "| a | b |", "|---+---|", "| c | d |", "|---+---|", "| e | f |" },
    { "| a | b |" },
  }
  for _, lines in ipairs(cases) do
    local p = assert(t.parse(lines, 1, { dialect = "org" }))
    local md = io_mod.convert(p, "markdown")
    assert(md[2] and md[2]:match("^|%s*%-"), "delimiter on line two: " .. table.concat(md, "\n"))
    for i = 3, #md do
      assert(not md[i]:match("^|%s*%-+%s*|"), "no other rule: " .. table.concat(md, "\n"))
    end
    local back = assert(t.parse(md, 1, { dialect = "markdown" }))
    assert(back.rows[2].sep, "the delimiter reads back as a separator")
    local seen = table.concat(md, "\n")
    for _, r in ipairs(p.rows) do
      if not r.sep then
        for _, c in ipairs(r.cells) do
          assert(c == "" or seen:find(c, 1, true), "cell " .. c .. " survives: " .. seen)
        end
      end
    end
  end
end

do
  -- a simple table's column grouping needs the `-` rule under its row
  local lines = {
    "=====  =====  ======",
    "Inputs        Output",
    "------------  ------",
    "A      B      A or B",
    "=====  =====  ======",
  }
  local p = assert(t.parse(lines, 2, { dialect = "rst-simple" }))
  local out = io_mod.convert(p, "rst-simple")
  assert(out[3]:match("^%-+%s+%-+$"), "span rule emitted: " .. tostring(out[3]))
  local back = assert(t.parse(out, 2, { dialect = "rst-simple" }))
  assert(
    back.rows[2].cells[1] == "Inputs",
    "span survives a re-read: " .. tostring(back.rows[2].cells[1])
  )
  assert(back.rows[2].col_spans[1] == 2, "span width: " .. tostring(back.rows[2].col_spans[1]))

  local gridout = io_mod.convert(p, "rst-grid")
  local gback = assert(t.parse(gridout, 2, { dialect = "rst-grid" }))
  assert(
    gback.rows[2].col_spans[1] == 2,
    "span crosses into grid:\n" .. table.concat(gridout, "\n")
  )
end

io.write("tablature io ok\n")
os.exit(0)
