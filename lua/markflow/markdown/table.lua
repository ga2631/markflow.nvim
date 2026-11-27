local M = {}

local function is_pipe_row(line)
  local trimmed = vim.trim(line)
  return trimmed:sub(1, 1) == "|" and trimmed:sub(-1) == "|" and #trimmed >= 3
end

local function is_delim_row(line)
  if not is_pipe_row(line) then
    return false
  end
  local inner = vim.trim(line):sub(2, -2)
  for cell in inner:gmatch("[^|]+") do
    local c = vim.trim(cell)
    if not c:match("^:?%-+:?$") then
      return false
    end
  end
  return true
end

local function split_cells(line)
  local cells = {}
  local inner = vim.trim(line):sub(2, -2)
  local pos = 1
  while true do
    local sep = inner:find("|", pos, true)
    if not sep then
      table.insert(cells, vim.trim(inner:sub(pos)))
      break
    end
    table.insert(cells, vim.trim(inner:sub(pos, sep - 1)))
    pos = sep + 1
  end
  return cells
end

local function build_border(widths, left, mid, right, horiz)
  local parts = { left }
  for i, w in ipairs(widths) do
    table.insert(parts, string.rep(horiz, w + 2))
    table.insert(parts, i < #widths and mid or right)
  end
  return table.concat(parts)
end

local function format_row(cells, widths, vert, hl_cell)
  local virt = { { vert, "MarkFlowTableBorder" } }
  for i, w in ipairs(widths) do
    local text = cells[i] or ""
    local disp = vim.fn.strdisplaywidth(text)
    local pad = math.max(0, w - disp)
    table.insert(virt, { " " .. text .. string.rep(" ", pad + 1), hl_cell })
    table.insert(virt, { vert, "MarkFlowTableBorder" })
  end
  return virt
end

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
function M.render(bufnr, ns, lines, code_rows, cursor_row, opts)
  local tcfg = opts.pipe_table
  if not tcfg or not tcfg.enabled then
    return
  end

  local anti = opts.anti_conceal
  local b = tcfg.border
  local i = 1
  local n = #lines

  while i <= n do
    local row0 = i - 1
    if not code_rows[row0] and is_pipe_row(lines[i]) and i < n and not code_rows[i] and is_delim_row(lines[i + 1]) then
      -- Collect contiguous table lines
      local start_i = i
      local end_i = i + 1
      while end_i < n and not code_rows[end_i] and is_pipe_row(lines[end_i + 1]) do
        end_i = end_i + 1
      end

      -- Parse cells & calculate column widths
      local parsed = {}
      local widths = {}
      for j = start_i, end_i do
        if j ~= start_i + 1 then
          local cells = split_cells(lines[j])
          parsed[j] = cells
          for col_i, cell in ipairs(cells) do
            local w = vim.fn.strdisplaywidth(cell)
            widths[col_i] = math.max(widths[col_i] or 3, w)
          end
        end
      end

      if #widths > 0 then
        local top_line = build_border(widths, b.top_left, b.top_mid, b.top_right, b.horizontal)
        local mid_line = build_border(widths, b.mid_left, b.mid_mid, b.mid_right, b.horizontal)
        local bot_line = build_border(widths, b.bot_left, b.bot_mid, b.bot_right, b.horizontal)

        -- Top rounded border above header
        vim.api.nvim_buf_set_extmark(bufnr, ns, start_i - 1, 0, {
          virt_lines = { { { top_line, "MarkFlowTableBorder" } } },
          virt_lines_above = true,
          priority = 105,
        })

        -- Bottom rounded border below last row
        vim.api.nvim_buf_set_extmark(bufnr, ns, end_i - 1, 0, {
          virt_lines = { { { bot_line, "MarkFlowTableBorder" } } },
          virt_lines_above = false,
          priority = 105,
        })

        for j = start_i, end_i do
          local r = j - 1
          local is_cursor = anti.enabled and r >= (cursor_row - anti.above) and r <= (cursor_row + anti.below)
          if not is_cursor then
            if j == start_i + 1 then
              vim.api.nvim_buf_set_extmark(bufnr, ns, r, 0, {
                end_col = #lines[j],
                conceal = "",
                virt_text = { { mid_line, "MarkFlowTableBorder" } },
                virt_text_pos = "overlay",
                priority = 120,
              })
            else
              local hl_cell = (j == start_i) and "MarkFlowTableHead" or "Normal"
              local virt = format_row(parsed[j] or {}, widths, b.vertical, hl_cell)
              vim.api.nvim_buf_set_extmark(bufnr, ns, r, 0, {
                end_col = #lines[j],
                conceal = "",
                virt_text = virt,
                virt_text_pos = "overlay",
                priority = 120,
              })
            end
          end
        end
      end

      i = end_i + 1
    else
      i = i + 1
    end
  end
end

return M
