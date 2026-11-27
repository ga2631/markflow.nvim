local latex_unicode = require("markflow.diagram.latex_unicode")

local M = {}

---Scan lines for display math blocks (`$$...$$`, single-line or multi-line) outside fenced code blocks.
---@param lines string[]
---@param code_rows table<integer, boolean>
---@return { start_row: integer, end_row: integer, source: string }[] blocks, table<integer, boolean> math_rows
function M.scan_blocks(lines, code_rows)
  local blocks = {}
  local math_rows = {}
  local start_row = nil
  local acc = {}

  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] then
      local trimmed = vim.trim(line)
      if not start_row then
        local single = trimmed:match("^%$%$(.+)%$%$$")
        if single and vim.trim(single) ~= "" then
          table.insert(blocks, {
            start_row = row,
            end_row = row,
            source = vim.trim(single),
          })
          math_rows[row] = true
        elseif trimmed == "$$" then
          start_row = row
          acc = {}
          math_rows[row] = true
        end
      else
        math_rows[row] = true
        if trimmed == "$$" then
          local src = vim.trim(table.concat(acc, "\n"))
          if src ~= "" then
            table.insert(blocks, {
              start_row = start_row,
              end_row = row,
              source = src,
            })
          end
          start_row = nil
          acc = {}
        else
          table.insert(acc, line)
        end
      end
    end
  end

  return blocks, math_rows
end

---Find inline code spans (`...`) on a line so we never render `$...$` inside inline code.
local function inline_code_ranges(line)
  local ranges = {}
  local pos = 1
  while true do
    local s, e = line:find("`[^`]+`", pos)
    if not s then
      break
    end
    table.insert(ranges, { s, e })
    pos = e + 1
  end
  return ranges
end

local function in_ranges(col, ranges)
  for _, r in ipairs(ranges) do
    if col >= r[1] and col <= r[2] then
      return true
    end
  end
  return false
end

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
function M.render(bufnr, ns, lines, code_rows, cursor_row, opts)
  local mcfg = opts.math
  if mcfg and mcfg.enabled == false then
    return
  end

  local anti = opts.anti_conceal
  local blocks, math_rows = M.scan_blocks(lines, code_rows)

  -- 1. Display math blocks ($$...$$) rendered as 2D Unicode math
  for _, blk in ipairs(blocks) do
    local cursor_in = anti.enabled
      and cursor_row >= (blk.start_row - anti.above)
      and cursor_row <= (blk.end_row + anti.below)

    if not cursor_in then
      local rendered_lines = latex_unicode.render_block(blk.source)
      if #rendered_lines > 0 then
        local first_line = lines[blk.start_row + 1] or ""
        if #rendered_lines == 1 then
          vim.api.nvim_buf_set_extmark(bufnr, ns, blk.start_row, 0, {
            end_col = #first_line,
            conceal = "",
            virt_text = {
              { "▎ ", "MarkFlowMathBorder" },
              { rendered_lines[1], "MarkFlowMathBlock" },
            },
            virt_text_pos = "inline",
            priority = 125,
          })
        else
          -- Show first math line inline on start_row and remaining 2D lines as virt_lines
          local extra_vl = {}
          for i = 2, #rendered_lines do
            table.insert(extra_vl, {
              { "▎ ", "MarkFlowMathBorder" },
              { rendered_lines[i], "MarkFlowMathBlock" },
            })
          end
          vim.api.nvim_buf_set_extmark(bufnr, ns, blk.start_row, 0, {
            end_col = #first_line,
            conceal = "",
            virt_text = {
              { "▎ ", "MarkFlowMathBorder" },
              { rendered_lines[1], "MarkFlowMathBlock" },
            },
            virt_text_pos = "inline",
            virt_lines = extra_vl,
            virt_lines_above = false,
            priority = 125,
          })
        end

        -- Conceal remaining lines of multi-line $$ ... $$ block
        for r = blk.start_row + 1, blk.end_row do
          local rl = lines[r + 1] or ""
          vim.api.nvim_buf_set_extmark(bufnr, ns, r, 0, {
            end_col = #rl,
            conceal = "",
            priority = 125,
          })
        end
      end
    end
  end

  -- 2. Inline math ($...$) outside fenced code blocks and display math blocks
  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] and not math_rows[row] then
      local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)
      if not is_cursor and line:find("$", 1, true) then
        local code_spans = inline_code_ranges(line)
        local pos = 1
        while pos <= #line do
          local s = line:find("%$", pos)
          if not s then
            break
          end
          -- Skip escaped \$ or double $$
          local prev_ch = s > 1 and line:sub(s - 1, s - 1) or ""
          local next_ch = line:sub(s + 1, s + 1)
          if prev_ch == "\\" or next_ch == "$" or next_ch == "" or next_ch == " " or in_ranges(s, code_spans) then
            pos = s + 1
          else
            -- Find matching closing `$` (not escaped, not preceded by space)
            local e = nil
            local search = s + 1
            while search <= #line do
              local cand = line:find("%$", search)
              if not cand then
                break
              end
              local before = line:sub(cand - 1, cand - 1)
              if before ~= "\\" and before ~= " " and not in_ranges(cand, code_spans) then
                e = cand
                break
              end
              search = cand + 1
            end

            if e and e > s + 1 then
              local raw = line:sub(s + 1, e - 1)
              local rendered = latex_unicode.render_inline(raw)
              if rendered ~= "" then
                vim.api.nvim_buf_set_extmark(bufnr, ns, row, s - 1, {
                  end_col = e,
                  conceal = "",
                  virt_text = { { rendered, "MarkFlowMathInline" } },
                  virt_text_pos = "inline",
                  priority = 122,
                })
              end
              pos = e + 1
            else
              pos = s + 1
            end
          end
        end
      end
    end
  end
end

return M
