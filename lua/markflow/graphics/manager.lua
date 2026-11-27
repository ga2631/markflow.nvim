local config = require("markflow.config")
local state = require("markflow.state")
local cache = require("markflow.graphics.cache")
local png = require("markflow.graphics.png")
local terminal = require("markflow.graphics.terminal")
local kitty = require("markflow.graphics.kitty")

local M = {}

local active_jobs = 0
local job_queue = {}

local function drain_queue()
  local limit = config.get().graphics.max_concurrent_jobs or 2
  while active_jobs < limit and #job_queue > 0 do
    local item = table.remove(job_queue, 1)
    active_jobs = active_jobs + 1
    item.run(function()
      vim.schedule(function()
        active_jobs = math.max(0, active_jobs - 1)
        drain_queue()
      end)
    end)
  end
end

---@param bufnr integer
function M.clear_buffer(bufnr)
  local st = state.buffers[bufnr]
  if st and st.placements then
    for _, p in pairs(st.placements) do
      if p.image_id then
        kitty.delete(p.image_id)
      end
    end
    st.placements = {}
  end
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_clear_namespace(bufnr, state.ns_graphics, 0, -1)
  end
end

function M.clear_all()
  for bufnr in pairs(state.buffers) do
    M.clear_buffer(bufnr)
  end
end

local function set_status_extmark(bufnr, row, text, hl_group, existing_id)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local safe_row = math.min(row, math.max(0, line_count - 1))
  return vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, safe_row, 0, {
    id = existing_id,
    virt_lines = { { { "  " .. text, hl_group } } },
    virt_lines_above = false,
    priority = 130,
  })
end

local function clear_conceal(bufnr, prev)
  if prev and prev.conceal_extmark_id and vim.api.nvim_buf_is_valid(bufnr) then
    pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, prev.conceal_extmark_id)
    prev.conceal_extmark_id = nil
  end
end

local function apply_source_conceal(bufnr, block, should_conceal, existing_id)
  if not should_conceal or vim.fn.has("nvim-0.11.4") ~= 1 then
    if existing_id and vim.api.nvim_buf_is_valid(bufnr) then
      pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, existing_id)
    end
    return nil
  end
  if block.end_row <= block.start_row then
    return nil
  end
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local start_r = block.start_row + 1
  local end_r = math.min(block.end_row, line_count - 1)
  if end_r < start_r then
    return nil
  end
  return vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, start_r, 0, {
    id = existing_id,
    end_row = end_r,
    conceal_lines = "",
    priority = 135,
  })
end

local function apply_diagram_extmark(bufnr, anchor_row, virt_lines, visible, existing_id)
  if not visible then
    if existing_id and vim.api.nvim_buf_is_valid(bufnr) then
      pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, existing_id)
    end
    return nil
  end
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local safe_row = math.min(anchor_row, math.max(0, line_count - 1))
  return vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, safe_row, 0, {
    id = existing_id,
    virt_lines = virt_lines,
    virt_lines_above = false,
    priority = 130,
  })
end

local function place_png(bufnr, block_key, block, hash_key, png_path, win, should_conceal, show_diagram, anchor_row)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local img_w, img_h, err = png.dimensions(png_path)
  if not img_w or not img_h then
    cache.invalidate(png_path)
    local st = state.get_buf(bufnr)
    local prev = st.placements[block_key]
    clear_conceal(bufnr, prev)
    local ext_id = set_status_extmark(
      bufnr,
      block.end_row,
      ("✖ [%s] Invalid PNG: %s"):format(block.provider, tostring(err)),
      "MarkFlowGraphicError",
      prev and prev.extmark_id or nil
    )
    st.placements[block_key] = { hash = hash_key, extmark_id = ext_id }
    return
  end

  local win_w = (win and vim.api.nvim_win_is_valid(win)) and vim.api.nvim_win_get_width(win) or 100
  local win_h = (win and vim.api.nvim_win_is_valid(win)) and vim.api.nvim_win_get_height(win) or 40
  local cols, rows = terminal.fit_cells(img_w, img_h, win_w, win_h)

  local st = state.get_buf(bufnr)
  local prev = st.placements[block_key]
  if prev and prev.image_id then
    kitty.delete(prev.image_id)
  end

  local image_id = kitty.alloc_id()
  local sent = kitty.transmit_file(image_id, png_path, cols, rows)
  if not sent then
    -- UI not attached yet (early startup); wait for UIEnter refresh
    return
  end

  local virt_lines = kitty.build_virt_lines(image_id, cols, rows, 2)
  local ext_id = apply_diagram_extmark(bufnr, anchor_row, virt_lines, show_diagram, prev and prev.extmark_id or nil)
  local conceal_id = apply_source_conceal(
    bufnr,
    block,
    should_conceal,
    prev and prev.conceal_extmark_id or nil
  )

  st.placements[block_key] = {
    image_id = image_id,
    hash = hash_key,
    extmark_id = ext_id,
    conceal_extmark_id = conceal_id,
    virt_lines = virt_lines,
    anchor_row = anchor_row,
    start_row = block.start_row,
    end_row = block.end_row,
    cols = cols,
    rows = rows,
    win_w = win_w,
    win_h = win_h,
    concealed = should_conceal,
    visible = show_diagram,
  }
end

---Toggle between diagram preview and raw source when cursor enters/leaves rendered blocks.
---@param bufnr integer
---@param cursor_row integer
function M.update_cursor(bufnr, cursor_row)
  local st = state.buffers[bufnr]
  if not st or not st.placements then
    return
  end
  for key, p in pairs(st.placements) do
    local provider_name = key:match("^([^:]+):")
    local pcfg = config.get().providers[provider_name] or {}
    if p.image_id and p.virt_lines then
      local cursor_inside = cursor_row >= p.start_row and cursor_row <= p.end_row
      local should_conceal = (pcfg.conceal_source == true) and not cursor_inside
      local show_diagram = not (pcfg.hide_on_cursor and cursor_inside)

      if show_diagram ~= p.visible then
        p.extmark_id = apply_diagram_extmark(bufnr, p.anchor_row, p.virt_lines, show_diagram, p.extmark_id)
        p.visible = show_diagram
      end
      if should_conceal ~= p.concealed then
        p.conceal_extmark_id = apply_source_conceal(
          bufnr,
          { start_row = p.start_row, end_row = p.end_row },
          should_conceal,
          p.conceal_extmark_id
        )
        p.concealed = should_conceal
      end
    end
  end
end

---Render all graphic blocks detected by enabled providers for a buffer.
---@param bufnr integer
---@param win integer
---@param providers MarkFlowProvider[]
---@param lines string[]
---@param cursor_row integer
function M.render_buffer(bufnr, win, providers, lines, cursor_row)
  local gcfg = config.get().graphics
  if not gcfg or not gcfg.enabled then
    M.clear_buffer(bufnr)
    return
  end

  local caps = terminal.detect()
  if not caps.kitty_graphics then
    return
  end

  local win_w = (win and vim.api.nvim_win_is_valid(win)) and vim.api.nvim_win_get_width(win) or 100
  local win_h = (win and vim.api.nvim_win_is_valid(win)) and vim.api.nvim_win_get_height(win) or 40

  local st = state.get_buf(bufnr)
  local seen_keys = {}

  for _, provider in ipairs(providers) do
    local pcfg = config.get().providers[provider.name] or {}
    if pcfg.enabled then
      local blocks = provider.detect(bufnr, lines)
      local fp = provider.fingerprint(pcfg)

      for idx, block in ipairs(blocks) do
        block.provider = provider.name
        local block_key = string.format("%s:%d", provider.name, idx)
        local cursor_inside = cursor_row >= block.start_row and cursor_row <= block.end_row
        local show_diagram = not (pcfg.hide_on_cursor and cursor_inside)
        local should_conceal = (pcfg.conceal_source == true) and not cursor_inside
        local anchor_row = (pcfg.conceal_source == true) and block.start_row or block.end_row

        seen_keys[block_key] = true
        local hash_key = cache.hash(provider.name, fp, block.source)
        local prev = st.placements[block_key]

        if
          prev
          and prev.hash == hash_key
          and prev.start_row == block.start_row
          and prev.end_row == block.end_row
          and prev.image_id
          and prev.win_w == win_w
          and prev.win_h == win_h
        then
          -- Already transmitted for this location & window size; only sync visibility/conceal
          if show_diagram ~= prev.visible then
            prev.extmark_id = apply_diagram_extmark(bufnr, anchor_row, prev.virt_lines, show_diagram, prev.extmark_id)
            prev.visible = show_diagram
          end
          if should_conceal ~= prev.concealed then
            prev.conceal_extmark_id = apply_source_conceal(bufnr, block, should_conceal, prev.conceal_extmark_id)
            prev.concealed = should_conceal
          end
        else
          local png_path = cache.path_for(provider.name, hash_key)
          if cache.exists(png_path) then
            place_png(bufnr, block_key, block, hash_key, png_path, win, should_conceal, show_diagram, anchor_row)
          else
            -- Show rendering indicator while async job runs
            local ext_id = set_status_extmark(
              bufnr,
              anchor_row,
              ("⏳ Rendering %s diagram..."):format(provider.name),
              "MarkFlowGraphicStatus",
              prev and prev.extmark_id or nil
            )
            st.placements[block_key] = {
              image_id = prev and prev.image_id or nil,
              hash = hash_key,
              extmark_id = ext_id,
              conceal_extmark_id = prev and prev.conceal_extmark_id or nil,
              start_row = block.start_row,
              end_row = block.end_row,
            }

            local job_key = provider.name .. ":" .. hash_key
            local is_owner = cache.acquire_job(job_key, function(ok, out_path, err)
              vim.schedule(function()
                if not vim.api.nvim_buf_is_valid(bufnr) then
                  return
                end
                local cur_st = state.buffers[bufnr]
                if not cur_st or not cur_st.enabled or not state.enabled then
                  return
                end
                if ok and out_path then
                  local cur_row = cur_st.last_cursor_row or -1
                  local inside = cur_row >= block.start_row and cur_row <= block.end_row
                  local show = not (pcfg.hide_on_cursor and inside)
                  local conceal = (pcfg.conceal_source == true) and not inside
                  place_png(bufnr, block_key, block, hash_key, out_path, win, conceal, show, anchor_row)
                  cache.prune()
                else
                  local cur_prev = cur_st.placements[block_key]
                  clear_conceal(bufnr, cur_prev)
                  set_status_extmark(
                    bufnr,
                    block.end_row,
                    ("✖ [%s] %s"):format(provider.name, tostring(err or "render failed")),
                    "MarkFlowGraphicError",
                    cur_prev and cur_prev.extmark_id or nil
                  )
                end
              end)
            end)

            if is_owner then
              table.insert(job_queue, {
                run = function(done)
                  provider.render_async(block, png_path, pcfg, function(ok, err)
                    cache.finish_job(job_key, ok, ok and png_path or nil, err)
                    done()
                  end)
                end,
              })
              drain_queue()
            end
          end
        end
      end
    end
  end

  -- Clean up placements for blocks that were removed
  for key, p in pairs(st.placements) do
    if not seen_keys[key] then
      if p.image_id then
        kitty.delete(p.image_id)
      end
      if p.extmark_id and vim.api.nvim_buf_is_valid(bufnr) then
        pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, p.extmark_id)
      end
      clear_conceal(bufnr, p)
      st.placements[key] = nil
    end
  end
end

return M
