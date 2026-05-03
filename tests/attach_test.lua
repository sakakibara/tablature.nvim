local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

local function with_win(lines, cursor, fn)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_win_set_cursor(0, cursor)
  local ok, err = pcall(fn, buf)
  vim.api.nvim_buf_delete(buf, { force = true })
  if not ok then
    error(err)
  end
end

-- ---------------------------------------------------------------------------
-- attach installs buffer-local Tab + S-Tab.

do
  with_win({ "| a | b |", "|---|---|", "| 1 | 2 |" }, { 3, 2 }, function(buf)
    t.attach(buf, { dialect = "org" })
    local maps = vim.api.nvim_buf_get_keymap(buf, "i")
    local has_tab, has_stab = false, false
    for _, m in ipairs(maps) do
      if m.lhs == "<Tab>" then
        has_tab = true
      end
      if m.lhs == "<S-Tab>" then
        has_stab = true
      end
    end
    assert(has_tab and has_stab, "Tab + S-Tab buffer-mapped")
  end)
end

-- ---------------------------------------------------------------------------
-- on_tab_fallback fires when Tab is pressed outside a table.

do
  local fired = false
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "no table here" })
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })

  t.attach(buf, {
    dialect = "org",
    on_tab_fallback = function()
      fired = true
    end,
  })

  -- Find and invoke the buffer-local Tab callback directly.
  local maps = vim.api.nvim_buf_get_keymap(buf, "i")
  local cb
  for _, m in ipairs(maps) do
    if m.lhs == "<Tab>" then
      cb = m.callback
      break
    end
  end
  assert(cb, "Tab callback present")
  cb()
  assert(fired, "on_tab_fallback fired outside table")
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- ---------------------------------------------------------------------------
-- on_tab_fallback does NOT fire when Tab is pressed inside a table.

do
  local fired = false
  with_win({ "| a | b |", "|---|---|", "| 1 | 2 |" }, { 1, 2 }, function(buf)
    t.attach(buf, {
      dialect = "org",
      on_tab_fallback = function()
        fired = true
      end,
    })
    local maps = vim.api.nvim_buf_get_keymap(buf, "i")
    local cb
    for _, m in ipairs(maps) do
      if m.lhs == "<Tab>" then
        cb = m.callback
        break
      end
    end
    cb()
    assert(not fired, "fallback skipped inside table")
  end)
end

io.write("tablature attach ok\n")
os.exit(0)
