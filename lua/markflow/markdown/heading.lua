local M = {}

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
---@param win_width integer
function M.render(bufnr, ns, lines, code_rows, cursor_row, opts, win_width)
  local hcfg = opts.heading
  if not hcfg or not hcfg.enabled then
    return
  end

  local anti = opts.anti_conceal
  local width = math.max(20, win_width or 80)

  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] then
      local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)

      -- Horizontal rules / thematic breaks: ---, ***, ___
      local trimmed = vim.trim(line)
      if
        not is_cursor
        and (trimmed:match("^%-+%-+%-$") or trimmed:match("^%*+%*+%*$") or trimmed:match("^_+_+_$"))
      then
        vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
          end_col = #line,
          conceal = "",
          virt_text = { { string.rep("─", width), "MarkFlowRule" } },
          virt_text_pos = "overlay",
          priority = 115,
        })
      end

      local hashes, title = line:match("^(#+)%s+(.*)$")
      if hashes and #hashes <= 6 then
        local level = #hashes
        local hl_bg = "MarkFlowH" .. level .. "Bg"
        local hl_border = "MarkFlowH" .. level .. "Border"

        -- Full-width banner background
        vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
          line_hl_group = hl_bg,
          priority = 110,
        })

        if not is_cursor then
          local icon = hcfg.icons[level] or "▏ "
          -- Conceal the leading `#` prefix + space and replace with graduated accent bar
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
            end_col = #hashes + 1,
            conceal = "",
            virt_text = { { icon, hl_bg } },
            virt_text_pos = "inline",
            priority = 120,
          })
        end

        -- Virtual top/bottom borders for H1/H2 (or configured levels)
        if hcfg.border and hcfg.border[level] and not (is_cursor and not anti.ignore.virtual_lines) then
          local above_char = hcfg.above or "▄"
          local below_char = hcfg.below or "▀"
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
            virt_lines = { { { string.rep(above_char, width), hl_border } } },
            virt_lines_above = true,
            priority = 105,
          })
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
            virt_lines = { { { string.rep(below_char, width), hl_border } } },
            virt_lines_above = false,
            priority = 105,
          })
        end
      end
    end
  end
end

return M
