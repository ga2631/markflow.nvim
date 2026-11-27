local config = require("markflow.config")
local providers = require("markflow.providers")
local mermaid_unicode = require("markflow.diagram.mermaid_unicode")

local M = {}

local ns_float = vim.api.nvim_create_namespace("markflow_float_preview")

local float_state = {
  win = nil,
  buf = nil,
  source_buf = nil,
  items = {}, -- { provider, block }
  current = 1,
  rendered_lines = {},
}

function M.close()
  if float_state.win and vim.api.nvim_win_is_valid(float_state.win) then
    pcall(vim.api.nvim_win_close, float_state.win, true)
  end
  if float_state.buf and vim.api.nvim_buf_is_valid(float_state.buf) then
    pcall(vim.api.nvim_buf_delete, float_state.buf, { force = true })
  end
  float_state.win = nil
  float_state.buf = nil
  float_state.rendered_lines = {}
end

local function collect_blocks(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local items = {}
  for _, provider in ipairs(providers.list()) do
    local pcfg = config.get().providers[provider.name] or {}
    if pcfg.enabled then
      for _, block in ipairs(provider.detect(bufnr, lines)) do
        block.provider = provider.name
        table.insert(items, { provider = provider, pcfg = pcfg, block = block })
      end
    end
  end
  table.sort(items, function(a, b)
    return a.block.start_row < b.block.start_row
  end)
  return items
end

local function pick_initial_index(items, cursor_row)
  for i, item in ipairs(items) do
    if cursor_row >= item.block.start_row and cursor_row <= item.block.end_row then
      return i
    end
  end
  local best_i, best_dist = 1, math.huge
  for i, item in ipairs(items) do
    local dist = math.min(math.abs(cursor_row - item.block.start_row), math.abs(cursor_row - item.block.end_row))
    if dist < best_dist then
      best_dist = dist
      best_i = i
    end
  end
  return best_i
end

local function has_box_drawing(s)
  for _, sym in ipairs({ "╭", "╮", "╰", "╯", "─", "│", "┆", "├", "┤", "┬", "┴", "┼", "╱", "╲", "‹", "›" }) do
    if s:find(sym, 1, true) then
      return true
    end
  end
  return false
end

local function highlight_diagram_buf(buf, lines, extra_spans, left_pad_bytes, top_pad_rows)
  vim.api.nvim_buf_clear_namespace(buf, ns_float, 0, -1)
  local sg_open = "╭─ "
  local sg_dash = " ─"

  for idx, line in ipairs(lines) do
    if #line > 0 then
      local row = idx - 1
      -- 1. Unified structure color for all borders, arrows, connectors, and secondary labels
      vim.api.nvim_buf_set_extmark(buf, ns_float, row, 0, {
        end_col = #line,
        hl_group = "MarkFlowDiagramLine",
        priority = 100,
      })

      -- 2. Highlight subgraph titles inside `╭─ <title> ─`
      local pos = 1
      while true do
        local s = line:find(sg_open, pos, true)
        if not s then
          break
        end
        local title_start = s + #sg_open
        local e = line:find(sg_dash, title_start, true)
        if e and e > title_start then
          vim.api.nvim_buf_set_extmark(buf, ns_float, row, title_start - 1, {
            end_col = e - 1,
            hl_group = "MarkFlowDiagramText",
            priority = 120,
          })
          pos = e + #sg_dash
        else
          pos = title_start
        end
      end

      -- 3. Highlight main text strictly inside node/state/decision boxes (`│ <text> │`, `‹ <text> ›`, `╱ <text> ╲`)
      local walls = {}
      local search_pos = 1
      while search_pos <= #line do
        local best_s, best_e
        for _, wsym in ipairs({ "│", "├", "┤", "‹", "›", "╱", "╲" }) do
          local s, e = line:find(wsym, search_pos, true)
          if s and (not best_s or s < best_s) then
            best_s, best_e = s, e
          end
        end
        if not best_s then
          break
        end
        table.insert(walls, { s = best_s, e = best_e })
        search_pos = best_e + 1
      end

      for i = 1, #walls - 1 do
        local inner_s = walls[i].e + 1
        local inner_e = walls[i + 1].s - 1
        if inner_e >= inner_s then
          local seg = line:sub(inner_s, inner_e)
          local trimmed = vim.trim(seg)
          if trimmed ~= "" and not has_box_drawing(trimmed) then
            vim.api.nvim_buf_set_extmark(buf, ns_float, row, inner_s - 1, {
              end_col = inner_e,
              hl_group = "MarkFlowDiagramText",
              priority = 120,
            })
          end
        end
      end
    end
  end

  -- 4. Apply explicit structural spans from renderer (e.g. intra-subgraph white arrows,
  --    inter-subgraph secondary arrows, sequence message labels)
  local pad_b = left_pad_bytes or 0
  local pad_r = top_pad_rows or 0
  for _, sp in ipairs(extra_spans or {}) do
    local row = (sp.row - 1) + pad_r
    local line = lines[row + 1]
    if line then
      local cs = math.max(0, math.min(#line, sp.col_start + pad_b))
      local ce = math.max(cs, math.min(#line, sp.col_end + pad_b))
      if ce > cs then
        vim.api.nvim_buf_set_extmark(buf, ns_float, row, cs, {
          end_col = ce,
          hl_group = sp.hl,
          priority = 130,
        })
      end
    end
  end
end

local function render_current()
  if not (float_state.win and vim.api.nvim_win_is_valid(float_state.win)) then
    return
  end
  if not (float_state.buf and vim.api.nvim_buf_is_valid(float_state.buf)) then
    return
  end

  local item = float_state.items[float_state.current]
  if not item then
    return
  end

  local max_w = math.max(60, math.floor(vim.o.columns * 0.92) - 4)
  local max_h = math.max(12, math.floor(vim.o.lines * 0.86) - 4)

  local rendered = mermaid_unicode.render_rich(item.block.source, max_w)
  local diagram_lines = rendered.lines
  local padded = { "" }
  local content_w = 56
  for _, l in ipairs(diagram_lines) do
    local line = "  " .. l
    table.insert(padded, line)
    content_w = math.max(content_w, vim.fn.strdisplaywidth(line) + 2)
  end
  table.insert(padded, "")
  float_state.rendered_lines = diagram_lines

  local total = #float_state.items
  local title = string.format(
    " %s (%d/%d) — [n/p] switch · [j/k] scroll · [y] copy · [q] close ",
    item.provider.name:gsub("^%l", string.upper),
    float_state.current,
    total
  )

  local win_w = math.min(max_w, math.max(content_w, vim.fn.strdisplaywidth(title) + 2))
  local win_h = math.min(max_h, math.max(8, #padded))

  vim.api.nvim_win_set_config(float_state.win, {
    relative = "editor",
    width = win_w,
    height = win_h,
    row = math.max(1, math.floor((vim.o.lines - win_h) / 2) - 1),
    col = math.max(1, math.floor((vim.o.columns - win_w) / 2)),
    title = title,
    title_pos = "center",
  })

  vim.bo[float_state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(float_state.buf, 0, -1, false, padded)
  vim.bo[float_state.buf].modifiable = false
  highlight_diagram_buf(float_state.buf, padded, rendered.spans, 2, 1)
  pcall(vim.api.nvim_win_set_cursor, float_state.win, { 1, 0 })
end

---Open the floating Unicode diagram viewer (zero PNG, zero external CLI).
---@param bufnr? integer
function M.open(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local items = collect_blocks(bufnr)
  if #items == 0 then
    vim.notify("MarkFlow: No Mermaid/diagram blocks found in this buffer.", vim.log.levels.INFO)
    return
  end

  local cursor_row = vim.api.nvim_win_get_cursor(0)[1] - 1
  float_state.source_buf = bufnr
  float_state.items = items
  float_state.current = pick_initial_index(items, cursor_row)

  if not (float_state.buf and vim.api.nvim_buf_is_valid(float_state.buf)) then
    float_state.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[float_state.buf].buftype = "nofile"
    vim.bo[float_state.buf].bufhidden = "wipe"
    vim.bo[float_state.buf].swapfile = false
    vim.bo[float_state.buf].filetype = "markflow_preview"
    vim.b[float_state.buf].snacks_indent = false
    vim.b[float_state.buf].miniindentscope_disable = true
    vim.b[float_state.buf].ibl_enabled = false

    local map = function(lhs, fn, desc)
      vim.keymap.set("n", lhs, fn, { buffer = float_state.buf, silent = true, nowait = true, desc = desc })
    end
    map("q", M.close, "Close diagram preview")
    map("<Esc>", M.close, "Close diagram preview")
    map("n", function()
      float_state.current = (float_state.current % #float_state.items) + 1
      render_current()
    end, "Next diagram")
    map("]", function()
      float_state.current = (float_state.current % #float_state.items) + 1
      render_current()
    end, "Next diagram")
    map("p", function()
      float_state.current = ((float_state.current - 2) % #float_state.items) + 1
      render_current()
    end, "Previous diagram")
    map("[", function()
      float_state.current = ((float_state.current - 2) % #float_state.items) + 1
      render_current()
    end, "Previous diagram")
    map("y", function()
      local text = table.concat(float_state.rendered_lines, "\n")
      vim.fn.setreg("+", text)
      vim.fn.setreg('"', text)
      vim.notify("MarkFlow: Copied Unicode diagram to clipboard.", vim.log.levels.INFO)
    end, "Copy Unicode diagram")
  end

  if not (float_state.win and vim.api.nvim_win_is_valid(float_state.win)) then
    local w = math.min(80, vim.o.columns - 6)
    local h = 12
    float_state.win = vim.api.nvim_open_win(float_state.buf, true, {
      relative = "editor",
      width = w,
      height = h,
      row = math.max(1, math.floor((vim.o.lines - h) / 2) - 1),
      col = math.max(1, math.floor((vim.o.columns - w) / 2)),
      style = "minimal",
      border = "rounded",
      title = " MarkFlow Preview ",
      title_pos = "center",
    })
    vim.wo[float_state.win].cursorline = false
    vim.wo[float_state.win].list = false
    vim.wo[float_state.win].wrap = false
    vim.wo[float_state.win].winhl = "Normal:NormalFloat,FloatBorder:FloatBorder"

    vim.api.nvim_create_autocmd("WinClosed", {
      pattern = tostring(float_state.win),
      once = true,
      callback = function()
        float_state.win = nil
      end,
    })
  else
    vim.api.nvim_set_current_win(float_state.win)
  end

  render_current()
end

function M.toggle()
  if float_state.win and vim.api.nvim_win_is_valid(float_state.win) then
    M.close()
  else
    M.open()
  end
end

return M
