local config = require("markflow.config")
local sidebar = require("markflow.toc.sidebar")

local M = {}

---@param text string
---@return string
function M.slugify(text)
  local slug = text:lower()
  slug = slug:gsub("[%p]", function(c)
    if c == "-" or c == "_" then
      return c
    end
    return ""
  end)
  slug = slug:gsub("%s+", "-")
  slug = slug:gsub("%-+", "-")
  slug = slug:gsub("^%-+", ""):gsub("%-+$", "")
  return slug
end

---@param bufnr integer
---@return string[]
function M.generate_lines(bufnr)
  local cfg = config.get().toc.in_file
  local headings = sidebar.extract_headings(bufnr)
  local min_level = 6
  for _, h in ipairs(headings) do
    if h.level <= cfg.max_level and h.level < min_level then
      min_level = h.level
    end
  end

  local seen = {}
  local out = { cfg.start_comment }
  for _, h in ipairs(headings) do
    if h.level <= cfg.max_level then
      local base = M.slugify(h.text)
      local slug = base
      if seen[base] then
        seen[base] = seen[base] + 1
        slug = base .. "-" .. (seen[base] - 1)
      else
        seen[base] = 1
      end
      local indent = string.rep("  ", math.max(0, h.level - min_level))
      table.insert(out, string.format("%s%s [%s](#%s)", indent, cfg.marker, h.text, slug))
    end
  end
  table.insert(out, cfg.end_comment)
  return out
end

---@param bufnr? integer
function M.insert_or_update(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local cfg = config.get().toc.in_file
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local toc_lines = M.generate_lines(bufnr)

  local start_idx, end_idx
  for i, line in ipairs(lines) do
    if vim.trim(line) == cfg.start_comment then
      start_idx = i - 1
    elseif start_idx and vim.trim(line) == cfg.end_comment then
      end_idx = i
      break
    end
  end

  if start_idx and end_idx then
    vim.api.nvim_buf_set_lines(bufnr, start_idx, end_idx, false, toc_lines)
  else
    local row = vim.api.nvim_win_get_cursor(0)[1]
    vim.api.nvim_buf_set_lines(bufnr, row, row, false, toc_lines)
  end
end

return M
