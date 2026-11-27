local config = require("markflow.config")
local cache = require("markflow.graphics.cache")
local png = require("markflow.graphics.png")
local terminal = require("markflow.graphics.terminal")
local kitty = require("markflow.graphics.kitty")
local providers = require("markflow.providers")

local M = {}

local ns_float = vim.api.nvim_create_namespace("markflow_float_preview")

local float_state = {
  win = nil,
  buf = nil,
  image_id = nil,
  source_buf = nil,
  items = {}, -- { provider, block, index }
  current = 1,
  png_path = nil,
}

local function cleanup_image()
  if float_state.image_id then
    kitty.delete(float_state.image_id)
    float_state.image_id = nil
  end
end

function M.close()
  cleanup_image()
  if float_state.win and vim.api.nvim_win_is_valid(float_state.win) then
    pcall(vim.api.nvim_win_close, float_state.win, true)
  end
  if float_state.buf and vim.api.nvim_buf_is_valid(float_state.buf) then
    pcall(vim.api.nvim_buf_delete, float_state.buf, { force = true })
  end
  float_state.win = nil
  float_state.buf = nil
  float_state.png_path = nil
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
  -- 1. Prefer block containing cursor
  for i, item in ipairs(items) do
    if cursor_row >= item.block.start_row and cursor_row <= item.block.end_row then
      return i
    end
  end
  -- 2. Otherwise pick nearest block by line distance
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

local function set_float_status(buf, win, title, message, hl)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns_float, 0, -1)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "", "  " .. message, "" })
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_set_extmark(buf, ns_float, 1, 0, {
    end_col = #("  " .. message),
    hl_group = hl or "MarkFlowGraphicStatus",
  })
  if win and vim.api.nvim_win_is_valid(win) then
    local w = math.max(54, math.min(vim.o.columns - 6, #message + 10))
    local h = 5
    vim.api.nvim_win_set_config(win, {
      relative = "editor",
      width = w,
      height = h,
      row = math.max(1, math.floor((vim.o.lines - h) / 2) - 1),
      col = math.max(1, math.floor((vim.o.columns - w) / 2)),
      title = title,
      title_pos = "center",
    })
  end
end

local function render_current(force_rerender)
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

  local total = #float_state.items
  local title = string.format(
    " %s Diagram (%d/%d) — [n/p] switch · [o] Preview · [r] rerender · [q] close ",
    item.provider.name:gsub("^%l", string.upper),
    float_state.current,
    total
  )

  local fp = item.provider.fingerprint(item.pcfg)
  local hash_key = cache.hash(item.provider.name, fp, item.block.source)
  local png_path = cache.path_for(item.provider.name, hash_key)
  float_state.png_path = png_path

  if force_rerender then
    cache.invalidate(png_path)
  end

  local function show_png(path)
    if not (float_state.win and vim.api.nvim_win_is_valid(float_state.win)) then
      return
    end
    if not (float_state.buf and vim.api.nvim_buf_is_valid(float_state.buf)) then
      return
    end

    local img_w, img_h, err = png.dimensions(path)
    if not img_w or not img_h then
      cache.invalidate(path)
      set_float_status(float_state.buf, float_state.win, title, "✖ Invalid PNG: " .. tostring(err), "MarkFlowGraphicError")
      return
    end

    local max_w = math.max(20, math.floor(vim.o.columns * 0.92) - 4)
    local max_h = math.max(10, math.floor(vim.o.lines * 0.86) - 4)
    local cell = terminal.cell_size_px()
    local raw_cols = img_w / cell.width
    local raw_rows = img_h / cell.height
    local scale = math.min(max_w / raw_cols, max_h / raw_rows)
    -- Allow scaling up or down cleanly to fill the floating preview comfortably
    local cols = math.max(4, math.min(kitty.MAX_GRID, math.floor(raw_cols * scale + 0.5)))
    local rows = math.max(2, math.min(kitty.MAX_GRID, math.floor(raw_rows * scale + 0.5)))

    local win_w = math.max(58, cols + 4)
    local win_h = math.max(6, rows + 2)
    local left_pad = math.max(1, math.floor((win_w - cols) / 2))

    vim.api.nvim_win_set_config(float_state.win, {
      relative = "editor",
      width = win_w,
      height = win_h,
      row = math.max(1, math.floor((vim.o.lines - win_h) / 2) - 1),
      col = math.max(1, math.floor((vim.o.columns - win_w) / 2)),
      title = title,
      title_pos = "center",
    })

    cleanup_image()
    local image_id = kitty.alloc_id()
    kitty.transmit_file(image_id, path, cols, rows)
    float_state.image_id = image_id

    local virt_lines = kitty.build_virt_lines(image_id, cols, rows, left_pad)
    vim.api.nvim_buf_clear_namespace(float_state.buf, ns_float, 0, -1)
    vim.bo[float_state.buf].modifiable = true
    vim.api.nvim_buf_set_lines(float_state.buf, 0, -1, false, { "" })
    vim.bo[float_state.buf].modifiable = false

    vim.api.nvim_buf_set_extmark(float_state.buf, ns_float, 0, 0, {
      virt_lines = virt_lines,
      virt_lines_above = false,
      priority = 150,
    })
  end

  if cache.exists(png_path) then
    show_png(png_path)
    return
  end

  cleanup_image()
  set_float_status(
    float_state.buf,
    float_state.win,
    title,
    ("⏳ Rendering %s diagram..."):format(item.provider.name),
    "MarkFlowGraphicStatus"
  )

  local job_key = item.provider.name .. ":" .. hash_key
  local is_owner = cache.acquire_job(job_key, function(ok, out_path, err)
    vim.schedule(function()
      if not (float_state.win and vim.api.nvim_win_is_valid(float_state.win)) then
        return
      end
      if float_state.png_path ~= png_path then
        return
      end
      if ok and out_path then
        show_png(out_path)
        cache.prune()
      else
        set_float_status(
          float_state.buf,
          float_state.win,
          title,
          "✖ Render failed: " .. tostring(err or "unknown error"),
          "MarkFlowGraphicError"
        )
      end
    end)
  end)

  if is_owner then
    item.provider.render_async(item.block, png_path, item.pcfg, function(ok, err)
      cache.finish_job(job_key, ok, ok and png_path or nil, err)
    end)
  end
end

---Open the floating diagram preview for the current (or nearest) diagram block.
---@param bufnr? integer
function M.open(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local caps = terminal.detect()
  if not caps.kitty_graphics then
    vim.notify("MarkFlow: Kitty Graphics Protocol not detected in current terminal.", vim.log.levels.WARN)
    return
  end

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
      render_current(false)
    end, "Next diagram")
    map("]", function()
      float_state.current = (float_state.current % #float_state.items) + 1
      render_current(false)
    end, "Next diagram")
    map("p", function()
      float_state.current = ((float_state.current - 2) % #float_state.items) + 1
      render_current(false)
    end, "Previous diagram")
    map("[", function()
      float_state.current = ((float_state.current - 2) % #float_state.items) + 1
      render_current(false)
    end, "Previous diagram")
    map("r", function()
      render_current(true)
    end, "Force re-render diagram")
    map("o", function()
      if float_state.png_path and cache.exists(float_state.png_path) then
        local opener = vim.fn.has("mac") == 1 and "open" or "xdg-open"
        vim.system({ opener, float_state.png_path })
      end
    end, "Open PNG in system viewer")
  end

  if not (float_state.win and vim.api.nvim_win_is_valid(float_state.win)) then
    local w = math.min(80, vim.o.columns - 6)
    local h = 10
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
        cleanup_image()
        float_state.win = nil
      end,
    })
  else
    vim.api.nvim_set_current_win(float_state.win)
  end

  render_current(false)
end

function M.toggle()
  if float_state.win and vim.api.nvim_win_is_valid(float_state.win) then
    M.close()
  else
    M.open()
  end
end

return M
