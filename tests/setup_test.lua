local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

local t = require("tablature")

-- ---------------------------------------------------------------------------
-- setup() with empty filetypes is a no-op (no autocmd installed).

do
  t.setup({ filetypes = {} })
  local ok, autocmds = pcall(vim.api.nvim_get_autocmds, { group = "tablature" })
  if ok then
    assert(#autocmds == 0, "no autocmd when filetypes empty")
  end
  -- A pcall failure means the group doesn't exist, which is also fine.
end

-- ---------------------------------------------------------------------------
-- setup() with default filetypes installs a FileType autocmd.

do
  t.setup({})
  local autocmds = vim.api.nvim_get_autocmds({ group = "tablature" })
  assert(#autocmds > 0, "FileType autocmd installed")
  local has_org = false
  for _, ac in ipairs(autocmds) do
    if ac.event == "FileType" then
      has_org = true
      break
    end
  end
  assert(has_org, "FileType autocmd registered")
end

-- ---------------------------------------------------------------------------
-- setup() runs without error and is idempotent.

do
  t.setup({})
  t.setup({})
  local autocmds = vim.api.nvim_get_autocmds({ group = "tablature" })
  -- The augroup is cleared on each setup() call so count stays bounded.
  assert(#autocmds <= 4, "augroup is cleared on re-setup, got " .. #autocmds)
end

-- ---------------------------------------------------------------------------
-- setting up + opening an org buffer auto-attaches Tab/S-Tab keymaps.

do
  t.setup({ filetypes = { "org" } })
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "| a | b |", "| 1 | 2 |" })
  vim.bo[buf].filetype = "org"

  local maps = vim.api.nvim_buf_get_keymap(buf, "i")
  local tab_mapped = false
  for _, m in ipairs(maps) do
    if m.lhs == "<Tab>" and (m.desc or ""):match("tablature") then
      tab_mapped = true
      break
    end
  end
  assert(tab_mapped, "Tab is buffer-mapped to tablature handler")
  vim.api.nvim_buf_delete(buf, { force = true })
end

io.write("tablature setup ok\n")
os.exit(0)
