local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

-- Sourcing plugin/tablature.lua is what registers the :Tablature* user
-- commands at vim startup. With `nvim --headless -l <file>`, plugin
-- files are NOT auto-loaded, so source it explicitly here.
vim.cmd("runtime! plugin/tablature.lua")

local function buf_with(lines)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_set_current_buf(buf)
  return buf
end

local function lines_of(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

local function has_command(name)
  local cmds = vim.api.nvim_get_commands({})
  return cmds[name] ~= nil
end

-- ---------------------------------------------------------------------------
-- All :Tablature* commands are registered at startup.

assert(has_command("TablatureRealign"), ":TablatureRealign registered")
assert(has_command("TablatureSort"), ":TablatureSort registered")
assert(has_command("TablatureConvert"), ":TablatureConvert registered")
assert(has_command("TablaturePromoteHeader"), ":TablaturePromoteHeader registered")
assert(has_command("TablatureDemoteHeader"), ":TablatureDemoteHeader registered")
assert(has_command("TablatureEditCell"), ":TablatureEditCell registered")
assert(has_command("TablatureImportCsv"), ":TablatureImportCsv registered")
assert(has_command("TablatureExportCsv"), ":TablatureExportCsv registered")

-- ---------------------------------------------------------------------------
-- :TablatureRealign on a misaligned table aligns it.

do
  local buf = buf_with({ "|a|b|", "|---|---|", "|x|yyy|" })
  vim.api.nvim_win_set_cursor(0, { 1, 1 })
  vim.cmd("TablatureRealign")
  local out = lines_of(buf)
  assert(out[1]:match("|%s+a%s+|%s+b%s+|"), "header padded: " .. out[1])
  assert(#out[1] == #out[3], "all rows same width")
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- :TablatureSort sorts ascending; :TablatureSort! sorts descending.

do
  local buf = buf_with({
    "| name | qty |",
    "|------|-----|",
    "| c    | 3   |",
    "| a    | 1   |",
    "| b    | 2   |",
  })
  vim.api.nvim_win_set_cursor(0, { 3, 2 })
  vim.cmd("TablatureSort")
  local out = lines_of(buf)
  assert(out[3]:find("a"), "a sorted to top: " .. out[3])
  assert(out[5]:find("c"), "c sorted to bottom: " .. out[5])

  vim.cmd("TablatureSort!")
  out = lines_of(buf)
  assert(out[3]:find("c"), "c sorted to top descending: " .. out[3])
  vim.api.nvim_buf_delete(buf, { force = true })
end

do
  -- The command passes bufnr 0, which must still resolve the cursor column.
  local buf = buf_with({ "| a | 3 |", "| b | 1 |", "| c | 2 |" })
  vim.api.nvim_win_set_cursor(0, { 1, 6 })
  vim.cmd("TablatureSort")
  local out = lines_of(buf)
  assert(out[1]:find("b") and out[3]:find("a"), "sorted by column 2: " .. out[1])
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- :TablatureConvert org → markdown.

do
  local buf = buf_with({
    "| a | b |",
    "|---+---|",
    "| 1 | 2 |",
  })
  vim.api.nvim_win_set_cursor(0, { 1, 1 })
  vim.cmd("TablatureConvert markdown")
  local out = lines_of(buf)
  assert(not out[2]:find("+", 1, true), "markdown sep no `+`: " .. out[2])
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- :TablaturePromoteHeader inserts a separator after the row.

do
  local buf = buf_with({ "| a | b |", "| 1 | 2 |" })
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  vim.cmd("TablaturePromoteHeader")
  local out = lines_of(buf)
  assert(#out == 3, "separator inserted")
  assert(out[2]:match("^|%-+|%-+|$"), "separator row: " .. out[2])
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- :TablatureImportCsv + :TablatureExportCsv round-trip.

do
  local in_csv = vim.fn.tempname() .. ".csv"
  local f = io.open(in_csv, "w")
  f:write("name,qty\nalice,1\nbob,22\n")
  f:close()

  local buf = buf_with({})
  vim.cmd("TablatureImportCsv " .. in_csv)
  local out = lines_of(buf)
  assert(#out >= 4, "imported >= 4 lines, got " .. #out)
  assert(out[1]:find("name") and out[1]:find("qty"))

  local out_csv = vim.fn.tempname() .. ".csv"
  vim.api.nvim_win_set_cursor(0, { 1, 1 })
  vim.cmd("TablatureExportCsv " .. out_csv)
  local f2 = io.open(out_csv, "r")
  local content = f2:read("*a")
  f2:close()
  assert(content:find("name") and content:find("alice") and content:find("22"))

  os.remove(in_csv)
  os.remove(out_csv)
  vim.api.nvim_buf_delete(buf, { force = true })
end

io.write("tablature commands ok\n")
os.exit(0)
