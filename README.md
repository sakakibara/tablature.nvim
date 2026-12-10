# tablature.nvim

A Neovim plugin for editing plain-text tables. Press Tab to realign,
navigate, sort, insert/delete rows and columns, convert between
dialects, import/export CSV. Works with org, Markdown, AsciiDoc, Jira,
RST grid, and RST simple formats.

```
|name|qty|             | name | qty |
|---+--|       →       |------+-----|
|a|1|                  | a    |   1 |
|beta|22|              | beta |  22 |
```

## Features

- **Six dialects** — `org`, `markdown`, `asciidoc`, `jira`, `rst-grid`,
  `rst-simple`, plus `any` (autodetect)
- **All structural ops** — realign, Tab/S-Tab navigation, insert / delete /
  move row, insert / delete / move column, sort by column, promote /
  demote header, copy cell from row above, edit cell in popup, CSV/TSV
  import/export, dialect convert
- **CJK and emoji width-aware** — Japanese, Korean, Chinese, fullwidth
  ASCII align correctly
- **Multi-line, column-spanning and row-spanning cells** in `rst-grid`;
  column-span underlines and `=` header separators in `rst-simple`
- **No keymap clobbering** — opt-in autocomplete fallback so plugins
  like nvim-cmp / blink.cmp / Copilot keep working
- **Pure transforms** — `parse()` / `align()` are pure functions over
  buffer lines and parsed rows, suitable for tests, exporters, formatters

## Requirements

- Neovim **0.9+** (uses `nvim_open_win` `title` option for the cell
  editor)

## Compatibility

tablature supports Neovim 0.9 and newer. CI tests the oldest supported
release (0.9.5), 0.10.4, the current stable release, and nightly; nightly
is tested but not supported.

tablature has no releases: `main` is the contract. Commit subjects follow
[Conventional Commits](https://www.conventionalcommits.org/), and a change
that breaks a documented command, option, default, or function is marked
with `!` (for example `fix(ops)!:`); its commit message says how to
migrate.

## Install

### With [lazy.nvim](https://github.com/folke/lazy.nvim)

If you do **not** have a `<Tab>` handler from a completion plugin
(no nvim-cmp, blink.cmp, Copilot, etc.):

```lua
{
  "sakakibara/tablature.nvim",
  ft = { "org", "markdown", "rst", "asciidoc" },
  opts = {},  -- triggers tablature.setup({}) — auto-attaches Tab/S-Tab
}
```

If you **do** have a Tab handler from a completion plugin
(common case — almost everyone has cmp/blink):

```lua
{
  "sakakibara/tablature.nvim",
  ft = { "org", "markdown", "rst", "asciidoc" },
  -- no `opts`: tablature does NOT install Tab/S-Tab keymaps.
  -- :Tablature* commands still work; wire your cmp/blink Tab to call
  -- require("tablature").tab() first — see "Integration" below.
}
```

### With `vim.pack` (Neovim 0.12+)

```lua
vim.pack.add({ "https://github.com/sakakibara/tablature.nvim" })
require("tablature").setup({})
```

The `opts = {}` shortcut is a lazy.nvim-only convention; with
`vim.pack` you call `require("tablature").setup(...)` explicitly. The
`:Tablature*` commands work without `setup()`.

## Setup

`setup({})` with all defaults installs a `FileType` autocmd that calls
`attach()` on `org`, `markdown`, `rst`, `asciidoc` buffers, which adds
buffer-local `<Tab>` / `<S-Tab>` mappings on those filetypes only.

```lua
require("tablature").setup({
  -- Filetypes to auto-attach to. Pass `{}` to disable auto-attach
  -- entirely; the :Tablature* commands still work.
  filetypes = { "org", "markdown", "rst", "asciidoc" },

  -- Per-filetype dialect override (default is "any" → autodetect).
  dialects = {
    rst = "rst-grid",
  },

  -- Extra opts merged into every attach() call.
  attach = {
    -- Run this when <Tab> fires outside a table. Useful for falling
    -- through to your snippet engine, completion, or just a literal Tab.
    on_tab_fallback = function()
      vim.api.nvim_feedkeys(
        vim.api.nvim_replace_termcodes("<C-V><Tab>", true, false, true),
        "n", false)
    end,
    on_shift_tab_fallback = function() end,
  },
})
```

## Commands

Registered globally at vim startup. No `setup()` required.

| command                       | action                                       |
|-------------------------------|----------------------------------------------|
| `:TablatureRealign`           | re-align the table at the cursor             |
| `:TablatureSort`              | sort the cursor's block of rows (ascending)  |
| `:TablatureSort!`             | sort descending (the `!` is a bang modifier) |
| `:TablatureConvert <dialect>` | convert the table to another dialect         |
| `:TablaturePromoteHeader`     | mark the current row as a header             |
| `:TablatureDemoteHeader`      | demote the current header back to data       |
| `:TablatureEditCell`          | edit the cell at cursor in a floating popup  |
| `:TablatureImportCsv <path>`  | insert a CSV/TSV file as a table at cursor   |
| `:TablatureExportCsv <path>`  | export the table at cursor to CSV/TSV        |

## Recommended keymaps

Many useful operations don't have user commands (insert/delete/move
row+col, copy-cell-down, etc.) — they're called as Lua functions so
you can wire them to any keys you like.

For "Emacs-style" region-aware bindings — keys like `<M-j>` that act on
a row only when the cursor is inside a table and stay out of the way
otherwise — guard each binding with `tablature.in_table()`. It's a
fast predicate: it reads the current line plus at most a handful of
neighbours, never the full buffer, so it's safe to call on every
keypress.

```lua
local tab = require("tablature")

local function in_table_or(action, fallback)
  return function()
    if tab.in_table() then
      action()
    elseif fallback then
      fallback()
    end
  end
end

-- Move row / column with M-hjkl, like Emacs org-mode's M-S-arrows.
-- Outside a table, fall through to your usual M-j (e.g. window nav).
vim.keymap.set("n", "<M-j>", in_table_or(tab.move_row_down,    function() vim.cmd("wincmd j") end))
vim.keymap.set("n", "<M-k>", in_table_or(tab.move_row_up,      function() vim.cmd("wincmd k") end))
vim.keymap.set("n", "<M-h>", in_table_or(tab.move_column_left, function() vim.cmd("wincmd h") end))
vim.keymap.set("n", "<M-l>", in_table_or(tab.move_column_right,function() vim.cmd("wincmd l") end))

-- If you also use organ.nvim, swap the table-move bindings to
-- <M-S-hjkl> — organ uses <M-hjkl> for headline movement, and that
-- conflict can't be resolved by region-awareness alone (both fire
-- inside an org buffer at the same time). <M-S-hjkl> matches Emacs
-- org-mode's tradition. Caveat: not all terminals send a distinct
-- byte sequence for Alt+Shift+letter (kitty / wezterm / GUI Neovim
-- do; default macOS Terminal.app and Linux console may not).

-- Insert / delete row + column. <Leader>-prefixed because there's no
-- universally-natural single-key binding.
vim.keymap.set("n", "<Leader>tra", function() tab.insert_row_below()    end, { desc = "table: insert row below" })
vim.keymap.set("n", "<Leader>trA", function() tab.insert_row_above()    end, { desc = "table: insert row above" })
vim.keymap.set("n", "<Leader>trd", function() tab.delete_row()          end, { desc = "table: delete row" })
vim.keymap.set("n", "<Leader>tca", function() tab.insert_column_right() end, { desc = "table: insert col right" })
vim.keymap.set("n", "<Leader>tcA", function() tab.insert_column_left()  end, { desc = "table: insert col left" })
vim.keymap.set("n", "<Leader>tcd", function() tab.delete_column()       end, { desc = "table: delete col" })

-- Cell-level UX.
vim.keymap.set({ "n", "i" }, "<S-Down>", in_table_or(tab.copy_cell_down))
vim.keymap.set("n", "<Leader>te",        function() tab.edit_cell() end, { desc = "table: edit cell in popup" })
```

For `<CR>` / `<M-CR>` to insert a new row inside tables (org-style),
chain `tablature.cr()` into your existing handler — see Integration
below.

## Dialect reference

Forced via `opts.dialect` on any function. `any` (the default)
autodetects from the buffer.

```
org           | a |---+---| b |   column alignment follows Emacs org-table-align
markdown      | a |-------| b |   with :--- / ---: / :---: alignment in the separator row
asciidoc      |===                block delimiter; cells use single |
              | a | b |
              |===
jira          ||header||row||     header rows use double |, data rows use single |
              | a | b |
rst-grid      +---+---+           multi-line, column-spanning and row-spanning cells
              | a | b |
              +---+---+
rst-simple    =====  =====        space-aligned cells; === separators, --- column-span underlines
               a      b
              =====  =====
any           autodetect (default)
```

### org column alignment

The `org` dialect reproduces Emacs `org-table-align`, so a file edited in
both places stays byte-stable:

- A column is right-aligned when at least half of its non-empty cells look
  like numbers (`12`, `2.4e-08`, `0xFF`, `2#1010`, `>3.5`, `4.034+-0.02`,
  `12:30`, `nan`, `-inf`), left-aligned otherwise.
- A cell of the form `<l>`, `<r>`, `<c>` (optionally with a width digit,
  `<r10>`) fixes the alignment of its column. The first such cell in the
  column wins, and it is padded like every other cell in it.
- A row is a horizontal rule when the character right after its leading `|`
  is `-`, so `|---+---|` is a rule but `| - |` is a cell holding a dash.
  Rules are emitted with `+` at the column crossings.

### markdown separator row

The `markdown` dialect follows GitHub Flavored Markdown:

- A table has exactly one delimiter row and it sits immediately after the
  header, so an all-dash row further down stays a data row.
- Colons are written back as they were read. A column whose delimiter cell
  carries no colon keeps plain dashes.
- `\|` is a literal pipe inside a cell, not a cell boundary:

```
| a | b |
|:--|---|        b keeps its default alignment
| x \| y | z |   one cell holding `x | y`
```

### rst-simple blank lines

A row of empty cells has nothing to print, so it is written as a
whitespace-only line and read back as one, the way pandoc reads it. A `=`
border followed by a blank line closes the table, so two simple tables a
blank line apart stay two tables.

### Tabs in rst tables

An `rst-grid` or `rst-simple` cell holding a literal tab is read with the
tab expanded to spaces at a stop of 8, counted from the column the tab
occupies in the line. The character is ambiguous in the format itself --
docutils reads it at a stop of 8 and pandoc at 4, so the two disagree about
which cell the text after it belongs to -- and a stop-relative advance has
no width of its own, so a table holding one never settles down. Expanding
it resolves both. The other dialects keep a literal tab as it was written.

`any` stands in for all of them, so it reads and writes org rules and
markers, markdown delimiter colons, and asciidoc `|===` block delimiters.
It is the dialect in force when `:TablatureRealign` runs in a buffer that
`setup()` did not attach a dialect to.

## API

```lua
tablature.setup(opts?)                         -- install FileType autocmd

tablature.realign(bufnr?, line?, opts?)        -- re-align table at line
tablature.tab(bufnr?, opts?)                   -- realign + advance cell
tablature.shift_tab(bufnr?, opts?)             -- realign + retreat cell
tablature.cr(bufnr?, opts?)                    -- insert empty row + cursor → cell 1

tablature.insert_row_above(bufnr?, line?, opts?)
tablature.insert_row_below(bufnr?, line?, opts?)
tablature.delete_row       (bufnr?, line?, opts?)
tablature.move_row_up      (bufnr?, line?, opts?)
tablature.move_row_down    (bufnr?, line?, opts?)

tablature.insert_column_left  (bufnr?, line?, opts?)
tablature.insert_column_right (bufnr?, line?, opts?)
tablature.delete_column       (bufnr?, line?, opts?)
tablature.move_column_left    (bufnr?, line?, opts?)
tablature.move_column_right   (bufnr?, line?, opts?)

tablature.sort                (bufnr?, line?, { col?, dir = "asc"|"desc",
                                                mode = "auto"|"numeric"|"alpha" })
tablature.promote_to_header   (bufnr?, line?, opts?)
tablature.demote_from_header  (bufnr?, line?, opts?)
tablature.copy_cell_down      (bufnr?, opts?)
tablature.edit_cell           (bufnr?, opts?)
tablature.convert             (bufnr?, line?, target_dialect, opts?)
tablature.import_csv          (bufnr?, line?, path, opts?)
tablature.export_csv          (bufnr?, line?, path, opts?)

tablature.in_table(bufnr?, line?, opts?)  -- fast predicate (no full-buffer scan)

tablature.parse(buf_lines, line, opts?)   -- pure: returns { rows, indent, … }
tablature.align(rows, indent, opts?)      -- pure: returns list of lines
tablature.ops                             -- pure-function structural transforms
tablature.io                              -- CSV/TSV parse, serialise, convert
tablature.capabilities                    -- named behaviour flags for dependents

tablature.attach(bufnr?, {
  dialect = "org" | "markdown" | …,
  on_tab_fallback        = function() … end,  -- when Tab fires outside a table
  on_shift_tab_fallback  = function() … end,
})
```

Every buffer-aware function returns `true` on success, `false` if the
cursor isn't in a table. `bufnr` may be `0` for the current buffer.

A few of these follow Emacs `org-table-*` closely enough to be worth
spelling out:

- `move_row_up` / `move_row_down` swap the row with the line next to it
  whatever that line is, so in an org table a row and a rule trade places
  and neither jumps over the other. Markdown, jira and asciidoc pin their
  rules and delimiters, so a move that would cross one is refused. In
  `rst-grid` and `rst-simple` a border is not a row: a data row steps over
  it to the next data row, and a move with the cursor on a border is
  refused. At the edge of a table the move is refused too.
- `delete_row` removes one row. In `rst-grid` and `rst-simple` a separator
  is a border drawn between rows rather than a row of its own, so a delete
  that would leave two borders touching collapses them into one — a doubled
  `+---+---+` reads back as an extra empty row. Deleting the last data row
  removes the table.
- `sort` orders only the run of data rows the cursor is in — the rows
  between the nearest rules above and below it. Other blocks, the header
  block included, keep their order. `opts.col` overrides the cursor's
  column.
- The column operations carry a row's column grouping with them, so a cell
  spanning several columns keeps the text it holds. `move_column_left` /
  `move_column_right` are refused when a span in any row reaches across
  exactly one of the two columns: there is no cell to exchange it with, and
  moving the rows that carry no span would leave the table inconsistent
  with itself. An exchange between two columns one span covers happens
  inside that cell, so it stays allowed.
- `insert_row_above` / `insert_row_below` put the new row inside the table.
  In `rst-grid` and `rst-simple` the top and bottom borders are not rows to
  put a row outside of, so an insertion from one lands just inside it.
- `convert` re-states the header in the target's own idiom: an org or
  markdown rule, a `+===+===+` border for `rst-grid`, top / header /
  bottom borders for `rst-simple`, `||header||` for `jira`, and `|===`
  delimiters with no rule row for `asciidoc`. Markdown's delimiter always
  follows the first data row, wherever the source drew its own rule. A rule
  between two body rows survives only into `org` and `rst-grid`, the
  dialects that can spell one. Column spans cross into `rst-grid` and
  `rst-simple` and row spans into `rst-grid`; every other target flattens
  them.

### Capabilities

A plugin that delegates its table editing to tablature cannot choose
which revision a user's plugin manager leaves on disk, and tablature
carries no version constant. `tablature.capabilities` is the supported
way to ask what the installed copy does:

```lua
local ok, tablature = pcall(require, "tablature")
local caps = ok and tablature.capabilities or {}
if caps.org_table_align ~= true then
  -- too old for what this plugin needs
end
```

| Flag | Behaviour |
| --- | --- |
| `org_table_align` | The org dialect aligns byte-identically to Emacs `org-table-align`: `+` at the crossings of a rule row, a numeric column right-aligned, and a `<r>` / `<l>` / `<c>` marker anywhere in a column fixing that column's alignment. |
| `org_positional_hrule` | A row of an org table is a horizontal rule when the character after its leading `\|` is `-`, the way org classifies one while parsing, so a cell holding `-` stays a cell. |

A flag is added when behaviour a dependent relies on changes. A
published flag is never removed and never repurposed, so
`capabilities.<name> == true` keeps meaning what it meant when the
dependent was written, and an absent flag always reads as "this
tablature is older than that behaviour" -- a tablature predating the
table itself has no `capabilities` field at all.

## Integration with autocomplete

If you have a `<Tab>` handler from cmp / blink / Copilot / a snippet
engine, **install tablature without `opts = {}`** and chain
`tablature.tab()` into your own Tab handler so it runs first when
the cursor is in a table.

### nvim-cmp

```lua
local cmp = require("cmp")

cmp.setup({
  mapping = cmp.mapping.preset.insert({
    ["<Tab>"] = cmp.mapping(function(fallback)
      if require("tablature").tab() then return end          -- handled by tablature
      if cmp.visible() then cmp.select_next_item()
      else fallback() end
    end, { "i", "s" }),

    ["<S-Tab>"] = cmp.mapping(function(fallback)
      if require("tablature").shift_tab() then return end
      if cmp.visible() then cmp.select_prev_item()
      else fallback() end
    end, { "i", "s" }),
  }),
})
```

### blink.cmp

`blink.cmp` keymap entries are lists of handlers; a function returning
`true` claims the keypress, `false` / `nil` falls through:

```lua
require("blink.cmp").setup({
  keymap = {
    preset = "super-tab",  -- or "default", "enter" — whichever you use

    ["<Tab>"] = {
      function() return require("tablature").tab() end,
      "select_next",
      "snippet_forward",
      "fallback",
    },
    ["<S-Tab>"] = {
      function() return require("tablature").shift_tab() end,
      "select_prev",
      "snippet_backward",
      "fallback",
    },
  },
})
```

### Copilot / snippet engines

Same pattern: in your `<Tab>` mapping, call `require("tablature").tab()`
first; if it returns `false`, fall through to the next handler.

### `<CR>` / `<M-CR>` for new-row inside tables (org-style)

```lua
vim.keymap.set("i", "<CR>", function()
  if require("tablature").cr() then return end  -- new row inside a table
  return vim.fn.feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "n")
end, { expr = false })
```

## Troubleshooting

### Tab doesn't move between cells

You're probably missing the keymap. Either call `setup({})` (and
re-open the file so the FileType autocmd fires), or chain
`tablature.tab()` into your existing Tab handler — see Integration.

### Tab works in tables but breaks completion outside tables

You called `setup({})` with default filetypes. That installs an
unconditional buffer-local `<Tab>` mapping that shadows your cmp /
blink global mapping. Either pass `filetypes = {}` to disable auto-
attach and wire Tab via your completion config, or pass an
`attach.on_tab_fallback` that triggers your completion when Tab fires
outside a table.

### `require("tablature").tab()` returns `false` even though I'm in a table

Make sure the dialect is correct. `tablature.tab()` defaults to
autodetect, but if your table has unusual whitespace it may not match.
Pass `{ dialect = "markdown" }` (or whichever) explicitly.

### Realign messes up CJK / emoji column widths

Make sure your terminal's `'ambiwidth'` setting matches your font.
Tablature uses `strdisplaywidth` which respects `'ambiwidth'`. If
columns are off by 1 for CJK, `:set ambiwidth=double`.

### `:TablatureRealign` says "not in a table"

Cursor must be on a line that's part of the table (a data row, a
separator, or a border for `rst-grid`). For `rst-simple`, the cursor
must be inside the `=====` band.

### Big tables (10k+ rows) feel slow on Tab

See Performance. Realign is O(rows × cols) — a 10k-row table with 20
cols takes ~400ms per realign on Apple silicon. For tables that big,
consider editing the source format (CSV, JSON) and only realigning
when needed.

## Performance

Several layers of optimisation:

- **Bounded buffer reads** — for buffers > 8k lines, `realign` reads a
  ~4k-line window around the cursor instead of the whole buffer. A
  5-row table embedded in a 50k-line file realigns in <0.2 ms instead
  of scaling with buffer size.
- **Fast `in_table()` predicate** — used to short-circuit operations
  before the heavier parse. Reads only the current line plus a few
  cheap neighbour reads for `rst-simple`. Safe to call on every
  keypress.
- **ASCII fast-path** for cell width math (byte length, skipping
  `strdisplaywidth`). CJK and emoji still go through `strdisplaywidth`
  for correctness.
- **Single-pass column-count + width** in `align()`. Replaces three
  iterations over rows with one.
- **Byte-level cell splitting** instead of `gmatch`-based pattern
  matching, JIT-friendly.

Indicative numbers (table-size dominated, no big-buffer overhead):

| table size            | parse + align (per call) |
|-----------------------|--------------------------|
| 100 rows × 5 cols     | < 1 ms                   |
| 1,000 rows × 10 cols  | ~7 ms                    |
| 10,000 rows × 20 cols | ~350 ms                  |

Run `nvim --headless -l scripts/bench.lua [ROWS] [COLS]` to measure on
your hardware.

## Tests

```sh
for t in tests/*_test.lua; do
  nvim --headless -l "$t"
done
```

Each test file prints `<name> ok` or asserts.
