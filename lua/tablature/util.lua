local M = {}

function M.trim(s)
  return (s and s:match("^%s*(.-)%s*$")) or ""
end

-- ASCII fast-path: pure-ASCII strings have display width == byte length,
-- skipping a host call into Vim's wcwidth tables. Big speedup on
-- code-heavy tables where most cells are plain ASCII.
local function is_ascii(s)
  return s:find("[^\1-\127]") == nil
end

function M.display_width(s)
  if not s or s == "" then
    return 0
  end
  if is_ascii(s) then
    return #s
  end
  if vim and vim.fn and vim.fn.strdisplaywidth then
    return vim.fn.strdisplaywidth(s)
  end
  return #s
end

function M.pad_to(s, w)
  local d = w - M.display_width(s)
  if d <= 0 then
    return s
  end
  return s .. string.rep(" ", d)
end

function M.pad_left(s, w)
  local d = w - M.display_width(s)
  if d <= 0 then
    return s
  end
  return string.rep(" ", d) .. s
end

function M.pad_center(s, w)
  local d = w - M.display_width(s)
  if d <= 0 then
    return s
  end
  local left = math.floor(d / 2)
  return string.rep(" ", left) .. s .. string.rep(" ", d - left)
end

function M.pad_aligned(s, w, align)
  if align == "r" then
    return M.pad_left(s, w)
  elseif align == "c" then
    return M.pad_center(s, w)
  end
  return M.pad_to(s, w)
end

return M
