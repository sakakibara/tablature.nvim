-- tablature.capabilities is a published contract: a dependent plugin
-- reads it to decide whether the installed tablature is new enough to
-- delegate to.  This test pins the flags that have been published, the
-- behaviour each one asserts, and the doc entry a dependent reads.
--
-- Run via: nvim --headless -l tests/capabilities_test.lua

local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local PUBLISHED = { "org_table_align", "org_positional_hrule" }

local function assert_eq(got, want, msg)
  if got ~= want then
    error((msg or "") .. " expected " .. tostring(want) .. " got " .. tostring(got))
  end
end

-- ---------------------------------------------------------------------------
-- Every published flag is present and true.

do
  assert(type(t.capabilities) == "table", "tablature.capabilities is a table")
  for _, name in ipairs(PUBLISHED) do
    assert_eq(t.capabilities[name], true, "capability " .. name .. ":")
  end
end

-- ---------------------------------------------------------------------------
-- Every declared flag is documented, and every documented flag is
-- declared, so the table and doc/tablature.txt cannot drift apart.

do
  local help = table.concat(vim.fn.readfile(root .. "/doc/tablature.txt"), "\n")
  local documented = {}
  for name in help:gmatch("%*tablature%-cap%-([%w%-]+)%*") do
    documented[(name:gsub("%-", "_"))] = true
  end
  for name in pairs(t.capabilities) do
    assert(documented[name], "capability " .. name .. " has no doc/tablature.txt entry")
  end
  for name in pairs(documented) do
    assert(t.capabilities[name] == true, "documented capability " .. name .. " is not declared")
  end
end

-- ---------------------------------------------------------------------------
-- org_table_align: a rule row joins its columns with "+", a numeric
-- column is right-aligned, and a "<r>" marker fixes a column's
-- alignment from any row.

do
  local rows = t.parse({ "|name|n|", "|-+-|", "|a|1|", "|bb|22|" }, 1, { dialect = "org" })
  local out = t.align(rows.rows, "", { dialect = "org" })
  assert_eq(out[1], "| name |  n |", "header:")
  assert_eq(out[2], "|------+----|", "rule joins with +:")
  assert_eq(out[4], "| bb   | 22 |", "numeric column right-aligned:")

  local marked = t.parse({ "|a|b|", "|<r>|<l>|", "|1|2|" }, 1, { dialect = "org" })
  local marked_out = t.align(marked.rows, "", { dialect = "org" })
  assert_eq(marked_out[1], "|   a | b   |", "<r> marker fixes column alignment:")
end

-- ---------------------------------------------------------------------------
-- org_positional_hrule: a rule is a row whose leading "|" is followed
-- by "-", so a cell holding "-" is data and survives an edit.

do
  local parsed = t.parse({ "| a | b |", "| - | - |", "|---+---|" }, 1, { dialect = "org" })
  assert_eq(parsed.rows[2].sep, false, "cells holding '-' are not a rule:")
  assert_eq(parsed.rows[3].sep, true, "a row starting '|-' is a rule:")

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "| a | b |", "| - | - |" })
  t.realign(buf, 1, { dialect = "org" })
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  assert_eq(#lines, 2, "realign keeps both rows:")
  assert_eq(lines[2], "| - | - |", "the '-' cells survive realign:")
  vim.api.nvim_buf_delete(buf, { force = true })
end

io.write("tablature capabilities ok\n")
os.exit(0)
