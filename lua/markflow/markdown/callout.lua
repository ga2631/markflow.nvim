local M = {}

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
function M.render(bufnr, ns, lines, code_rows, cursor_row, opts)
  local cfg = opts.callout
  if not cfg or not cfg.enabled then
    return
  end

  local anti = opts.anti_conceal
  local lookup = {}
  for _, item in pairs(cfg.items) do
    lookup[item.raw:upper()] = item
  end

  local active_hl = nil

  for idx, line in ipairs(lines) do
    local row = idx - 1
    if code_rows[row] then
      active_hl = nil
    else
      local indent, rest = line:match("^(%s*)>%s?(.*)$")
      if indent then
        local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)
        local tag = rest:match("^(%[![%a]+%])")
        local callout_item = tag and lookup[tag:upper()] or nil

        if callout_item then
          active_hl = callout_item.highlight
          if not is_cursor then
            local gt_col = #indent
            local tag_s, tag_e = line:find(tag, gt_col + 1, true)
            vim.api.nvim_buf_set_extmark(bufnr, ns, row, gt_col, {
              end_col = tag_e or (#indent + 1),
              conceal = "",
              virt_text = {
                { "▎ ", active_hl },
                { callout_item.rendered, active_hl },
              },
              virt_text_pos = "inline",
              priority = 125,
            })
          end
        else
          local bar_hl = active_hl or "MarkFlowQuote"
          if not is_cursor then
            vim.api.nvim_buf_set_extmark(bufnr, ns, row, #indent, {
              end_col = #indent + 1,
              conceal = "",
              virt_text = { { "▎", bar_hl } },
              virt_text_pos = "inline",
              priority = 120,
            })
          end
        end
      else
        active_hl = nil
      end
    end
  end
end

return M
