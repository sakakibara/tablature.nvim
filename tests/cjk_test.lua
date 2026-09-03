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

io.write("tablature cjk ok\n")
os.exit(0)
