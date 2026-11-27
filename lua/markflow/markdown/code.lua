local M = {}

---@class MarkFlowCodeBlock
---@field start_row integer 0-indexed opening fence row
---@field end_row integer 0-indexed closing fence row
---@field lang string
---@field fence string

---Scan lines for fenced code blocks (``` or ~~~).
---@param lines string[]
---@return MarkFlowCodeBlock[] blocks, table<integer, boolean> code_rows
function M.scan_blocks(lines)
  local blocks = {}
  local code_rows = {}
  local current = nil

  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not current then
      local indent, fence, info = line:match("^(%s*)([`~][`~][`~]+)(.*)$")
      if fence then
        local lang = vim.trim(info or ""):match("^(%S+)") or ""
        current = {
          start_row = row,
          end_row = row,
          lang = lang,
          fence = fence:sub(1, 1),
          fence_len = #fence,
          indent = #indent,
        }
        code_rows[row] = true
      end
    else
      code_rows[row] = true
      local close_fence = line:match("^%s*([" .. current.fence .. "]+)%s*$")
      if close_fence and #close_fence >= current.fence_len then
        current.end_row = row
        table.insert(blocks, current)
        current = nil
      end
    end
  end

  -- Unclosed block extends to EOF
  if current then
    current.end_row = #lines - 1
    table.insert(blocks, current)
  end

  return blocks, code_rows
end

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param blocks MarkFlowCodeBlock[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
---@param win_width integer
function M.render(bufnr, ns, lines, blocks, code_rows, cursor_row, opts, win_width)
  local ccfg = opts.code
  if not ccfg or not ccfg.enabled then
    return
  end

  local anti = opts.anti_conceal
  local width = math.max(20, win_width or 80)
  local lang_pad = string.rep(" ", ccfg.language_pad or 1)

  -- 1. Fenced code blocks
  local replace_mermaid = opts.graphics
    and opts.graphics.enabled
    and opts.graphics.inline
    and opts.providers
    and opts.providers.mermaid
    and opts.providers.mermaid.enabled
    and opts.providers.mermaid.conceal_source

  for _, block in ipairs(blocks) do
    local cursor_in_block = cursor_row >= block.start_row and cursor_row <= block.end_row
    local skip_for_diagram = replace_mermaid and block.lang:lower() == "mermaid" and not cursor_in_block
    if not skip_for_diagram then
      for row = block.start_row, block.end_row do
        local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)

        -- Unified code background across header + body + footer
        if not is_cursor or anti.ignore.code_background then
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
            line_hl_group = "MarkFlowCode",
            priority = 100,
          })
        end

        if not is_cursor then
          if row == block.start_row then
            local hint = (block.lang:lower() == "mermaid" and opts.graphics and opts.graphics.enabled and not opts.graphics.inline)
                and " · <leader>mp preview"
              or ""
            local label = block.lang ~= "" and (lang_pad .. block.lang .. hint .. " ") or ""
            local border_len = math.max(0, width - vim.fn.strdisplaywidth(label))
            local virt = {}
            if label ~= "" then
              table.insert(virt, { label, "MarkFlowCodeLanguage" })
            end
            if ccfg.border == "thin" and border_len > 0 then
              table.insert(virt, { string.rep("─", border_len), "MarkFlowCodeBorder" })
            end
            vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
              end_col = #(lines[row + 1] or ""),
              conceal = "",
              virt_text = virt,
              virt_text_pos = "overlay",
              priority = 120,
            })
          elseif row == block.end_row then
            if ccfg.border == "thin" then
              vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
                end_col = #(lines[row + 1] or ""),
                conceal = "",
                virt_text = { { string.rep("─", width), "MarkFlowCodeBorder" } },
                virt_text_pos = "overlay",
                priority = 120,
              })
            end
          end
        end
      end
    end
  end

  -- 2. Inline code pills (`...`) outside fenced code blocks
  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] then
      local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)
      local pos = 1
      while true do
        local s, e = line:find("`[^`]+`", pos)
        if not s then
          break
        end
        vim.api.nvim_buf_set_extmark(bufnr, ns, row, s - 1, {
          end_col = e,
          hl_group = "MarkFlowCodeInline",
          priority = 115,
        })
        if not is_cursor then
          -- Conceal opening & closing backticks
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, s - 1, {
            end_col = s,
            conceal = "",
            priority = 120,
          })
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, e - 1, {
            end_col = e,
            conceal = "",
            priority = 120,
          })
        end
        pos = e + 1
      end
    end
  end
end

return M
