-- usage: nvim --headless -l scripts/bench.lua [ROWS] [COLS]
local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local rows = tonumber(arg[1]) or 1000
local cols = tonumber(arg[2]) or 10

local function make_table(n_rows, n_cols)
  local out = {}
  local hdr = "|"
  for c = 1, n_cols do hdr = hdr .. " col" .. c .. " |" end
  out[#out + 1] = hdr
  local sep = "|"
  for _ = 1, n_cols do sep = sep .. "------|" end
  out[#out + 1] = sep
  for r = 1, n_rows do
    local l = "|"
    for c = 1, n_cols do
      l = l .. " " .. r .. "x" .. c .. " |"
    end
    out[#out + 1] = l
  end
  return out
end

local function bench(label, fn)
  local t0 = vim.uv.hrtime()
  fn()
  local t1 = vim.uv.hrtime()
  print(string.format("%-30s %.2f ms", label, (t1 - t0) / 1e6))
end

print(string.format("Benchmark: %d data rows × %d cols", rows, cols))
local lines = make_table(rows, cols)
local t = require("tablature")

bench("parse (pipe, default)", function()
  for _ = 1, 5 do t.parse(lines, 1) end
end)

bench("parse + align", function()
  for _ = 1, 5 do
    local p = t.parse(lines, 1)
    t.align(p.rows, p.indent)
  end
end)

bench("parse + sort + align", function()
  for _ = 1, 5 do
    local p = t.parse(lines, 1)
    local s = t.ops.sort(p.rows, 1, "asc", "alpha")
    t.align(s, p.indent)
  end
end)

-- CJK-content variant: every cell has 1 Han character → exercises slow
-- path for display_width.
local function make_cjk_table(n_rows, n_cols)
  local out = {}
  local hdr = "|"
  for c = 1, n_cols do hdr = hdr .. " 列" .. c .. " |" end
  out[#out + 1] = hdr
  local sep = "|"
  for _ = 1, n_cols do sep = sep .. "------|" end
  out[#out + 1] = sep
  for r = 1, n_rows do
    local l = "|"
    for c = 1, n_cols do
      l = l .. " 値" .. r .. " |"
    end
    out[#out + 1] = l
  end
  return out
end

local cjk_lines = make_cjk_table(rows, cols)
bench("parse + align (CJK)", function()
  for _ = 1, 5 do
    local p = t.parse(cjk_lines, 1)
    t.align(p.rows, p.indent)
  end
end)
