if vim.g.loaded_tablature then
  return
end
vim.g.loaded_tablature = true

local function tab()
  return require("tablature")
end

vim.api.nvim_create_user_command("TablatureRealign", function()
  tab().realign()
end, { desc = "Re-align the table at the cursor" })

vim.api.nvim_create_user_command("TablatureSort", function(opts)
  tab().sort(0, nil, { dir = opts.bang and "desc" or "asc" })
end, { bang = true, desc = "Sort the table by the cursor's column (! for descending)" })

vim.api.nvim_create_user_command("TablatureConvert", function(opts)
  tab().convert(0, nil, opts.args)
end, {
  nargs = 1,
  complete = function()
    return { "org", "markdown", "asciidoc", "jira", "rst-grid", "rst-simple" }
  end,
  desc = "Convert the table at cursor to a different dialect",
})

vim.api.nvim_create_user_command("TablaturePromoteHeader", function()
  tab().promote_to_header()
end, { desc = "Promote the current row to a header" })

vim.api.nvim_create_user_command("TablatureDemoteHeader", function()
  tab().demote_from_header()
end, { desc = "Demote the current header back to a data row" })

vim.api.nvim_create_user_command("TablatureEditCell", function()
  tab().edit_cell()
end, { desc = "Edit the cell at the cursor in a floating popup" })

vim.api.nvim_create_user_command("TablatureImportCsv", function(opts)
  tab().import_csv(0, nil, opts.args)
end, {
  nargs = 1,
  complete = "file",
  desc = "Import a CSV/TSV file as a table at the cursor",
})

vim.api.nvim_create_user_command("TablatureExportCsv", function(opts)
  tab().export_csv(0, nil, opts.args)
end, {
  nargs = 1,
  complete = "file",
  desc = "Export the table at the cursor to a CSV/TSV file",
})
