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

local function clear_placement_extmarks(bufnr, p)
  if not p or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  if p.extmark_ids then
    for _, eid in ipairs(p.extmark_ids) do
      pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, eid)
    end
    p.extmark_ids = {}
  end
  if p.extmark_id then
    pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, p.extmark_id)
    p.extmark_id = nil
  end
end

---Render diagram extmarks:
--- - When `replace_source` is true: overlay diagram rows directly onto the block's buffer lines
---   (`start_row .. end_row`), put overflow diagram rows in `virt_lines` below `end_row`, and
---   conceal only leftover trailing code lines (if code is taller than diagram). This avoids
---   Neovim's `conceal_lines` + adjacent `virt_lines` bug completely.
--- - When `replace_source` is false: attach all diagram rows as `virt_lines` below `end_row`.
---@param bufnr integer
---@param block { start_row: integer, end_row: integer }
---@param virt_lines table[]
---@param visible boolean
---@param replace_source boolean
---@param prev_ids? integer[]
---@return integer[] extmark_ids
local function apply_diagram_extmarks(bufnr, block, virt_lines, visible, replace_source, prev_ids)
  if prev_ids and vim.api.nvim_buf_is_valid(bufnr) then
    for _, eid in ipairs(prev_ids) do
      pcall(vim.api.nvim_buf_del_extmark, bufnr, state.ns_graphics, eid)
    end
  end

  if not visible or not vim.api.nvim_buf_is_valid(bufnr) then
    return {}
  end

  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local ids = {}

  if not replace_source then
    local safe_row = math.min(block.end_row, math.max(0, line_count - 1))
    local eid = vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, safe_row, 0, {
      virt_lines = virt_lines,
      virt_lines_above = false,
      priority = 140,
    })
    table.insert(ids, eid)
    return ids
  end

  -- Replace mode: overlay diagram rows directly onto block lines
  local start_r = math.max(0, block.start_row)
  local end_r = math.min(block.end_row, math.max(0, line_count - 1))
  local block_lines = end_r - start_r + 1
  local img_rows = #virt_lines
  local overlay_count = math.min(block_lines, img_rows)

  for i = 0, overlay_count - 1 do
    local r = start_r + i
    local line_text = vim.api.nvim_buf_get_lines(bufnr, r, r + 1, false)[1] or ""
    local eid = vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, r, 0, {
      end_col = #line_text,
      conceal = "",
      virt_text = virt_lines[i + 1],
      virt_text_pos = "inline",
      virt_text_hide = false,
      priority = 140,
    })
    table.insert(ids, eid)
  end

  -- If diagram is taller than code block, append remaining rows as virt_lines below end_r
  if img_rows > overlay_count then
    local overflow = {}
    for i = overlay_count + 1, img_rows do
      table.insert(overflow, virt_lines[i])
    end
    local eid = vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, end_r, 0, {
      virt_lines = overflow,
      virt_lines_above = false,
      priority = 140,
    })
    table.insert(ids, eid)
  elseif block_lines > overlay_count and vim.fn.has("nvim-0.11.4") == 1 then
    -- Code block is taller than diagram: conceal only the leftover trailing code lines
    local eid = vim.api.nvim_buf_set_extmark(bufnr, state.ns_graphics, start_r + overlay_count, 0, {
      end_row = end_r,
      conceal_lines = "",
      priority = 140,
    })
    table.insert(ids, eid)
  end

  return ids
end

local function place_png(bufnr, block_key, block, hash_key, png_path, win, replace_source, show_diagram)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local img_w, img_h, err = png.dimensions(png_path)
  if not img_w or not img_h then
    cache.invalidate(png_path)
    local st = state.get_buf(bufnr)
    local prev = st.placements[block_key]
    clear_placement_extmarks(bufnr, prev)
    local ext_id = set_status_extmark(
      bufnr,
      block.end_row,
      ("✖ [%s] Invalid PNG: %s"):format(block.provider, tostring(err)),
      "MarkFlowGraphicError",
      nil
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
  clear_placement_extmarks(bufnr, prev)
  local extmark_ids = apply_diagram_extmarks(bufnr, block, virt_lines, show_diagram, replace_source, nil)

  st.placements[block_key] = {
    image_id = image_id,
    hash = hash_key,
    extmark_ids = extmark_ids,
    virt_lines = virt_lines,
    start_row = block.start_row,
    end_row = block.end_row,
    cols = cols,
    rows = rows,
    win_w = win_w,
    win_h = win_h,
    concealed = replace_source and show_diagram,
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
      local replace_source = (pcfg.conceal_source == true) and not cursor_inside
      local show_diagram = not (pcfg.hide_on_cursor and cursor_inside)
      local next_concealed = replace_source and show_diagram

      if show_diagram ~= p.visible or next_concealed ~= p.concealed then
        p.extmark_ids = apply_diagram_extmarks(
          bufnr,
          { start_row = p.start_row, end_row = p.end_row },
          p.virt_lines,
          show_diagram,
          replace_source,
          p.extmark_ids
        )
        p.visible = show_diagram
        p.concealed = next_concealed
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
  if not gcfg or not gcfg.enabled or not gcfg.inline then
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
        local replace_source = (pcfg.conceal_source == true) and not cursor_inside
        local next_concealed = replace_source and show_diagram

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
          -- Already transmitted for this location & window size; only sync visibility/overlay
          if show_diagram ~= prev.visible or next_concealed ~= prev.concealed then
            prev.extmark_ids = apply_diagram_extmarks(
              bufnr,
              block,
              prev.virt_lines,
              show_diagram,
              replace_source,
              prev.extmark_ids
            )
            prev.visible = show_diagram
            prev.concealed = next_concealed
          end
        else
          local png_path = cache.path_for(provider.name, hash_key)
          if cache.exists(png_path) then
            place_png(bufnr, block_key, block, hash_key, png_path, win, replace_source, show_diagram)
          else
            -- Show rendering indicator while async job runs
            clear_placement_extmarks(bufnr, prev)
            local ext_id = set_status_extmark(
              bufnr,
              block.end_row,
              ("⏳ Rendering %s diagram..."):format(provider.name),
              "MarkFlowGraphicStatus",
              nil
            )
            st.placements[block_key] = {
              image_id = prev and prev.image_id or nil,
              hash = hash_key,
              extmark_id = ext_id,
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
                  local replace = (pcfg.conceal_source == true) and not inside
                  place_png(bufnr, block_key, block, hash_key, out_path, win, replace, show)
                  cache.prune()
                else
                  local cur_prev = cur_st.placements[block_key]
                  clear_placement_extmarks(bufnr, cur_prev)
                  set_status_extmark(
                    bufnr,
                    block.end_row,
                    ("✖ [%s] %s"):format(provider.name, tostring(err or "render failed")),
                    "MarkFlowGraphicError",
                    nil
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
      clear_placement_extmarks(bufnr, p)
      st.placements[key] = nil
    end
  end
end

return M
