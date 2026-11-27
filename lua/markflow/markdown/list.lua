local M = {}

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
function M.render(bufnr, ns, lines, code_rows, cursor_row, opts)
  local anti = opts.anti_conceal
  local cb_cfg = opts.checkbox
  local b_cfg = opts.bullet

  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] then
      local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)
      if not is_cursor then
        -- 1. Checkboxes: - [ ] / - [x] / - [X]
        local indent, marker, state_char = line:match("^(%s*)([-*+])%s+%[([%sxX])%]%s")
        if indent and cb_cfg and cb_cfg.enabled then
          local checked = state_char:lower() == "x"
          local spec = checked and cb_cfg.checked or cb_cfg.unchecked
          local start_col = #indent
          local end_col = #indent + #marker + 5 -- "- [x] " -> marker + " [x] "
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, start_col, {
            end_col = math.min(end_col, #line),
            conceal = "",
            virt_text = { { spec.icon, spec.highlight } },
            virt_text_pos = "inline",
            priority = 120,
          })
        elseif b_cfg and b_cfg.enabled then
          -- 2. Unordered bullets: -, *, +
          local b_indent, b_marker = line:match("^(%s*)([-*+])%s+")
          if b_indent and b_marker then
            local depth = math.floor(#b_indent / 2)
            local icons = b_cfg.icons
            local icon = icons[(depth % #icons) + 1] or "●"
            vim.api.nvim_buf_set_extmark(bufnr, ns, row, #b_indent, {
              end_col = #b_indent + #b_marker,
              conceal = "",
              virt_text = { { icon, b_cfg.highlight } },
              virt_text_pos = "inline",
              priority = 120,
            })
          end
        end
      end
    end
  end
end

return M
