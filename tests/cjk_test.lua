local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")
local U = require("tablature.util")

-- ---------------------------------------------------------------------------
-- display_width: ASCII fast-path

assert(U.display_width("hello") == 5, "ASCII byte-length fast path")
assert(U.display_width("") == 0, "empty string")
assert(U.display_width("a b c") == 5, "ASCII with spaces")

-- CJK characters are double-width.
assert(U.display_width("日") == 2, "single Han char width 2")
assert(U.display_width("日本") == 4, "two Han chars width 4")
assert(U.display_width("日本語") == 6, "three Han chars width 6")
assert(U.display_width("a日b") == 4, "mixed ASCII + CJK width")

-- Korean Hangul precomposed syllables are double-width.
assert(U.display_width("한") == 2, "Hangul precomposed syllable width 2")

-- Fullwidth ASCII forms (rare but exist).
assert(U.display_width("Ａ") == 2, "fullwidth A width 2")

-- Control characters are not one column each: a TAB advances to the next
-- tab stop and the rest render as a two-column `^X`.
assert(U.display_width("a\tb") == 9, "tab advances to the next tab stop")
assert(U.display_width("\t") == 8, "leading tab spans a full tab stop")
assert(U.display_width("a\7b") == 4, "bell renders as ^G")

-- ---------------------------------------------------------------------------
-- display-column addressing agrees with display_width

do
  local samples = {
    "",
    "plain ascii",
    "a\tb",
    "\ta\tbb\t",
    "a\1b\7c",
    "日本語abc",
    "e\u{0301}xy",
    "a\u{0302}\u{0307}b",
    "👨\u{200d}👩\u{200d}👧 x",
    "🇯🇵🇦🇺 flags",
    "\u{200b}zero",
    "Ａ\tB日\u{0301}",
    "\t👍\t漢\u{FE0F}",
  }
  for _, s in ipairs(samples) do
    local i = 1
    while i <= #s + 1 do
      local want = U.display_width(s:sub(1, i - 1)) + 1
      assert(
        U.display_at(s, i) == want,
        ("display_at(%s, %d) = %d, want %d"):format(vim.inspect(s), i, U.display_at(s, i), want)
      )
      assert(
        U.display_at(s, U.byte_at(s, want)) == want,
        ("byte_at(%s, %d) = %d"):format(vim.inspect(s), want, U.byte_at(s, want))
      )
      local b = s:byte(i)
      i = i + (not b and 1 or b >= 0xF0 and 4 or b >= 0xE0 and 3 or b >= 0xC0 and 2 or 1)
    end
  end
end

-- A prefix must not measure differently because of text further along the
-- line, so a table holding a tab realigns to a fixpoint.
do
  assert(U.display_at("a\tb", 3) == U.display_at("a\tb漢", 3), "tab width is position-stable")

  local lines = { "+-----+-----+", "| a\tb | x   |", "+-----+-----+" }
  local p = assert(t.parse(lines, 1, { dialect = "rst-grid" }))
  local a1 = t.align(p.rows, p.indent, { dialect = "rst-grid" })
  local p2 = assert(t.parse(a1, 1, { dialect = "rst-grid" }))
  local a2 = t.align(p2.rows, p2.indent, { dialect = "rst-grid" })
  assert(
    table.concat(a1, "\n") == table.concat(a2, "\n"),
    "grid with a tab in a cell is a fixpoint\n"
      .. table.concat(a1, "\n")
      .. "\n--\n"
      .. table.concat(a2, "\n")
  )

  local s = { "\t======  ===", "\t日本語  a  ", "\t======  ===" }
  local q = assert(t.parse(s, 1, { dialect = "rst-simple" }))
  assert(q.rows[2].cells[1] == "日本語", "tab-indented simple row splits on the column grid")
  local b1 = t.align(q.rows, q.indent, { dialect = "rst-simple" })
  local q2 = assert(t.parse(b1, 1, { dialect = "rst-simple" }))
  local b2 = t.align(q2.rows, q2.indent, { dialect = "rst-simple" })
  assert(
    table.concat(b1, "\n") == table.concat(b2, "\n"),
    "tab-indented simple table is a fixpoint\n"
      .. table.concat(b1, "\n")
      .. "\n--\n"
      .. table.concat(b2, "\n")
  )
end

-- ---------------------------------------------------------------------------
-- table alignment with CJK content

do
  local lines = {
    "| name | 値   |",
    "|------|------|",
    "| 日本 | 100  |",
    "| US   | 1234 |",
  }
  local p = assert(t.parse(lines, 1, { dialect = "org" }))
  local out = t.align(p.rows, "", { dialect = "org" })
  -- Visually all rows must line up. Every output line should have the
  -- same number of column delimiters and equal display width. The org
  -- separator row spells its inner delimiters `+`.
  local target_delims = nil
  for _, l in ipairs(out) do
    local _, n = l:gsub("[|+]", "")
    target_delims = target_delims or n
    assert(n == target_delims, "consistent delimiter count: " .. l)
  end
  -- Display widths must match across all rows.
  local first = vim.fn.strdisplaywidth(out[1])
  for _, l in ipairs(out) do
    assert(
      vim.fn.strdisplaywidth(l) == first,
      "consistent display width — first="
        .. first
        .. " this="
        .. vim.fn.strdisplaywidth(l)
        .. " line="
        .. l
    )
  end
end

-- ---------------------------------------------------------------------------
-- markdown with mixed CJK + ASCII column widths

do
  local lines = {
    "| 名前 | qty |",
    "| ---- | ---:|",
    "| アリス | 1 |",
    "| Bob    | 22 |",
  }
  local p = assert(t.parse(lines, 1, { dialect = "markdown" }))
  local out = t.align(p.rows, "", { dialect = "markdown" })
  local first = vim.fn.strdisplaywidth(out[1])
  for _, l in ipairs(out) do
    assert(
      vim.fn.strdisplaywidth(l) == first,
      "md row widths match — got " .. vim.fn.strdisplaywidth(l) .. ": " .. l
    )
  end
end

-- ---------------------------------------------------------------------------
-- rst-grid / rst-simple with wide, emoji and combining-mark content
--
-- Both dialects slice data lines by display column. Slicing by byte offset
-- instead cuts a character in half, so every rendered line is checked for
-- valid UTF-8 as well as for width and round-trip stability.

local function valid_utf8(s)
  local i = 1
  while i <= #s do
    local b = s:byte(i)
    local n
    if b < 0x80 then
      n = 1
    elseif b >= 0xC2 and b <= 0xDF then
      n = 2
    elseif b >= 0xE0 and b <= 0xEF then
      n = 3
    elseif b >= 0xF0 and b <= 0xF4 then
      n = 4
    else
      return false
    end
    for k = 1, n - 1 do
      local c = s:byte(i + k)
      if not c or c < 0x80 or c > 0xBF then
        return false
      end
    end
    i = i + n
  end
  return true
end

local function round_trip(tag, lines, dialect, a, b)
  local p = assert(t.parse(lines, 2, { dialect = dialect }), tag .. ": parses")
  local data = {}
  for _, r in ipairs(p.rows) do
    if not r.sep then
      data[#data + 1] = r
    end
  end
  assert(data[1].cells[1] == a, tag .. ": cell 1 intact, got " .. vim.inspect(data[1].cells[1]))
  assert(data[1].cells[2] == b, tag .. ": cell 2 intact, got " .. vim.inspect(data[1].cells[2]))

  local out = t.align(p.rows, p.indent, { dialect = p.dialect })
  local width = vim.fn.strdisplaywidth(out[1])
  for _, l in ipairs(out) do
    assert(valid_utf8(l), tag .. ": valid UTF-8, got " .. vim.inspect(l))
    assert(
      vim.fn.strdisplaywidth(l) == width,
      tag
        .. ": rows line up — want "
        .. width
        .. " got "
        .. vim.fn.strdisplaywidth(l)
        .. " in "
        .. l
    )
  end

  local p2 = assert(t.parse(out, 2, { dialect = dialect }), tag .. ": re-parses")
  local out2 = t.align(p2.rows, p2.indent, { dialect = p2.dialect })
  assert(
    table.concat(out, "\n") == table.concat(out2, "\n"),
    tag
      .. ": second render equals the first\n"
      .. table.concat(out, "\n")
      .. "\n--\n"
      .. table.concat(out2, "\n")
  )
end

do
  round_trip("grid CJK", {
    "+------+---+",
    "| 日本 | b |",
    "+------+---+",
    "| cc   | d |",
    "+------+---+",
  }, "rst-grid", "日本", "b")

  round_trip("grid emoji", {
    "+----+---+",
    "| 👍 | c |",
    "+----+---+",
  }, "rst-grid", "👍", "c")

  round_trip("grid combining marks", {
    "+-----+---+",
    "| e\u{0301}xy | c |",
    "+-----+---+",
  }, "rst-grid", "e\u{0301}xy", "c")
end

do
  round_trip("simple CJK", {
    "====  ===",
    "日本  b",
    "cc    d",
    "====  ===",
  }, "rst-simple", "日本", "b")

  round_trip("simple emoji", {
    "===  ===",
    "👍   c",
    "dd   e",
    "===  ===",
  }, "rst-simple", "👍", "c")

  round_trip("simple combining marks", {
    "===  ===",
    "e\u{0301}xy  c",
    "dd   e",
    "===  ===",
  }, "rst-simple", "e\u{0301}xy", "c")
end

-- ---------------------------------------------------------------------------
-- a width belongs to the text, not to the window it is measured in: a
-- prefix crossing the window width must not gain a cell for a
-- double-width character that would straddle the edge

do
  local cell = "a" .. string.rep("中", 30)
  local lines = { "| " .. cell .. " | b |", "|---|---|", "| x | y |" }
  local function rendered()
    local p = assert(t.parse(lines, 1, { dialect = "org" }))
    return table.concat(t.align(p.rows, p.indent, { dialect = "org" }), "\n")
  end
  assert(U.display_width(cell) == 61, "sample width: " .. U.display_width(cell))
  local wide = rendered()
  vim.cmd("vsplit")
  vim.cmd("vsplit")
  local cols = vim.api.nvim_win_get_width(0)
  local narrow_width = U.display_width(cell)
  local narrow = rendered()
  vim.cmd("only")
  assert(cols < 61, "the split window is narrower than the sample: " .. cols)
  assert(narrow_width == 61, "width in a " .. cols .. "-column window: " .. narrow_width)
  assert(
    wide == narrow,
    "same table in a " .. cols .. "-column window:\n" .. wide .. "\n--\n" .. narrow
  )
end

io.write("tablature cjk ok\n")
os.exit(0)
