local latex_unicode = require("markflow.diagram.latex_unicode")
local math_provider = require("markflow.providers.math")
local terminal = require("markflow.graphics.terminal")
local kitty = require("markflow.graphics.kitty")
local state = require("markflow.state")

local M = {}

local ns_math_gfx = vim.api.nvim_create_namespace("markflow_math_graphics")

-- Per-buffer Kitty math placements: bufnr -> { [block_key] = { image_id, hash, extmark_ids, virt_lines, start_row, end_row, visible, win_w } }
local math_placements = {}

local function clear_extmarks(bufnr, p)
  if not p or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  for _, eid in ipairs(p.extmark_ids or {}) do
    pcall(vim.api.nvim_buf_del_extmark, bufnr, ns_math_gfx, eid)
  end
  p.extmark_ids = {}
end

---@param bufnr integer
function M.clear_buffer(bufnr)
  local map = math_placements[bufnr]
  if map then
    for _, p in pairs(map) do
      if p.image_id then
        kitty.delete(p.image_id)
      end
      clear_extmarks(bufnr, p)
    end
    math_placements[bufnr] = nil
  end
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_clear_namespace(bufnr, ns_math_gfx, 0, -1)
  end
end

function M.clear_all()
  for bufnr in pairs(math_placements) do
    M.clear_buffer(bufnr)
  end
end

local function apply_math_extmarks(bufnr, blk, virt_lines, visible, prev_ids)
  if prev_ids and vim.api.nvim_buf_is_valid(bufnr) then
    for _, eid in ipairs(prev_ids) do
      pcall(vim.api.nvim_buf_del_extmark, bufnr, ns_math_gfx, eid)
    end
  end
  if not visible or not vim.api.nvim_buf_is_valid(bufnr) or #virt_lines == 0 then
    return {}
  end

  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local start_r = math.max(0, blk.start_row)
  local end_r = math.min(blk.end_row, math.max(0, line_count - 1))
  local block_lines = end_r - start_r + 1
  local img_rows = #virt_lines
  local overlay_count = math.min(block_lines, img_rows)
  local ids = {}

  for i = 0, overlay_count - 1 do
    local r = start_r + i
    local line_text = vim.api.nvim_buf_get_lines(bufnr, r, r + 1, false)[1] or ""
    local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, r, 0, {
      end_col = #line_text,
      conceal = "",
      virt_text = virt_lines[i + 1],
      virt_text_pos = "inline",
      virt_text_hide = false,
      priority = 138,
    })
    table.insert(ids, eid)
  end

  if img_rows > overlay_count then
    local overflow = {}
    for i = overlay_count + 1, img_rows do
      table.insert(overflow, virt_lines[i])
    end
    local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, end_r, 0, {
      virt_lines = overflow,
      virt_lines_above = false,
      priority = 138,
    })
    table.insert(ids, eid)
  elseif block_lines > overlay_count then
    -- Conceal any extra raw lines of a multi-line $$...$$ block
    for r = start_r + overlay_count, end_r do
      local line_text = vim.api.nvim_buf_get_lines(bufnr, r, r + 1, false)[1] or ""
      local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, r, 0, {
        end_col = #line_text,
        conceal = "",
        priority = 138,
      })
      table.insert(ids, eid)
    end
  end

  return ids
end

---@param bufnr integer
---@param cursor_row integer
function M.update_cursor(bufnr, cursor_row)
  local map = math_placements[bufnr]
  if not map then
    return
  end
  for _, p in pairs(map) do
    if p.image_id and p.virt_lines then
      local cursor_in = cursor_row >= p.start_row and cursor_row <= p.end_row
      local should_show = not cursor_in
      if should_show ~= p.visible then
        if p.inline_span then
          clear_extmarks(bufnr, p)
          if should_show and vim.api.nvim_buf_is_valid(bufnr) then
            local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, p.start_row, p.inline_span.start_col, {
              end_col = p.inline_span.end_col,
              conceal = "",
              virt_text = p.virt_lines[1],
              virt_text_pos = "inline",
              virt_text_hide = false,
              priority = 138,
            })
            p.extmark_ids = { eid }
          end
        else
          p.extmark_ids = apply_math_extmarks(
            bufnr,
            { start_row = p.start_row, end_row = p.end_row },
            p.virt_lines,
            should_show,
            p.extmark_ids
          )
        end
        p.visible = should_show
      end
    end
  end
end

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

local function fit_math_cells(img_w, img_h, win_w, mcfg)
  local cell = terminal.cell_size_px()
  local scale = mcfg.scale or 2.2
  -- Divide rasterized pixel dimensions by render scale so 2.2x Retina PNG maps cleanly to logical cell size
  local logical_w = img_w / scale
  local logical_h = img_h / scale
  local max_cols = math.max(20, math.min(kitty.MAX_GRID, math.floor(win_w * 0.94)))
  local max_rows = math.max(2, math.min(kitty.MAX_GRID, mcfg.max_rows or 8))

  local raw_cols = logical_w / cell.width
  local raw_rows = logical_h / cell.height
  local ratio = 1.0
  if raw_cols > max_cols then
    ratio = math.min(ratio, max_cols / raw_cols)
  end
  if raw_rows > max_rows then
    ratio = math.min(ratio, max_rows / raw_rows)
  end
  local cols = math.max(2, math.floor(raw_cols * ratio + 0.5))
  local rows = math.max(1, math.floor(raw_rows * ratio + 0.5))
  return cols, rows
end

local function place_kitty_math(bufnr, block_key, blk, hash_key, data, win_w, cursor_in, mcfg)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  local cols, rows = fit_math_cells(data.width, data.height, win_w, mcfg)
  math_placements[bufnr] = math_placements[bufnr] or {}
  local prev = math_placements[bufnr][block_key]
  if prev and prev.image_id then
    kitty.delete(prev.image_id)
  end

  local image_id = kitty.alloc_id()
  local sent = kitty.transmit_direct(image_id, data.png_b64, cols, rows)
  if not sent then
    return
  end

  local virt_lines = kitty.build_virt_lines(image_id, cols, rows, 2)
  local visible = not cursor_in
  local extmark_ids = apply_math_extmarks(bufnr, blk, virt_lines, visible, prev and prev.extmark_ids or nil)

  math_placements[bufnr][block_key] = {
    image_id = image_id,
    hash = hash_key,
    extmark_ids = extmark_ids,
    virt_lines = virt_lines,
    start_row = blk.start_row,
    end_row = blk.end_row,
    visible = visible,
    win_w = win_w,
  }
end

local function place_kitty_inline_math(bufnr, block_key, row, start_col, end_col, hash_key, data, win_w, cursor_in)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  local cell = terminal.cell_size_px()
  -- Inline formula fits strictly inside 1 terminal row while preserving aspect ratio
  local aspect = (data.height > 0) and (data.width / data.height) or 4
  local max_cols = math.max(10, math.min(kitty.MAX_GRID, math.floor(win_w * 0.75)))
  local cols = math.max(2, math.min(max_cols, math.ceil(aspect * (cell.height / cell.width))))
  local rows = 1

  math_placements[bufnr] = math_placements[bufnr] or {}
  local prev = math_placements[bufnr][block_key]
  if prev and prev.image_id then
    kitty.delete(prev.image_id)
  end

  local image_id = kitty.alloc_id()
  local sent = kitty.transmit_direct(image_id, data.png_b64, cols, rows)
  if not sent then
    return
  end

  local virt_lines = kitty.build_virt_lines(image_id, cols, rows, 0)
  clear_extmarks(bufnr, prev)

  local visible = not cursor_in
  local ids = {}
  if visible then
    local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, row, start_col, {
      end_col = end_col,
      conceal = "",
      virt_text = virt_lines[1],
      virt_text_pos = "inline",
      virt_text_hide = false,
      priority = 138,
    })
    ids = { eid }
  end

  math_placements[bufnr][block_key] = {
    image_id = image_id,
    hash = hash_key,
    extmark_ids = ids,
    virt_lines = virt_lines,
    start_row = row,
    end_row = row,
    inline_span = { start_col = start_col, end_col = end_col },
    visible = visible,
    win_w = win_w,
  }
end

---@param bufnr integer
---@param ns integer
---@param lines string[]
---@param code_rows table<integer, boolean>
---@param cursor_row integer
---@param opts MarkFlowConfig
---@param win_width? integer
function M.render(bufnr, ns, lines, code_rows, cursor_row, opts, win_width)
  local mcfg = opts.math or {}
  if mcfg.enabled == false then
    M.clear_buffer(bufnr)
    return
  end

  local anti = opts.anti_conceal
  local blocks, math_rows = M.scan_blocks(lines, code_rows)
  local use_kitty = (mcfg.inline_kitty ~= false) and terminal.detect().kitty_graphics and math_provider.is_available()
  local win_w = win_width or 100
  local seen = {}

  -- 1. Display math blocks ($$...$$)
  if use_kitty then
    math_placements[bufnr] = math_placements[bufnr] or {}
    for idx, blk in ipairs(blocks) do
      local block_key = "math:" .. tostring(idx)
      seen[block_key] = true
      local cursor_in = anti.enabled
        and cursor_row >= (blk.start_row - anti.above)
        and cursor_row <= (blk.end_row + anti.below)
      local hash_key = math_provider.cache_key(blk.source, mcfg)
      local prev = math_placements[bufnr][block_key]

      if
        prev
        and prev.hash == hash_key
        and prev.start_row == blk.start_row
        and prev.end_row == blk.end_row
        and prev.win_w == win_w
        and prev.image_id
      then
        local should_show = not cursor_in
        if should_show ~= prev.visible then
          prev.extmark_ids = apply_math_extmarks(bufnr, blk, prev.virt_lines, should_show, prev.extmark_ids)
          prev.visible = should_show
        end
      else
        math_provider.render_mem_async(blk.source, mcfg, function(ok, data)
          if not ok or not data or not vim.api.nvim_buf_is_valid(bufnr) then
            return
          end
          local st = state.buffers[bufnr]
          if not state.enabled or (st and not st.enabled) then
            return
          end
          local cur_r = (st and st.last_cursor_row) or cursor_row
          local cur_in = anti.enabled and cur_r >= (blk.start_row - anti.above) and cur_r <= (blk.end_row + anti.below)
          place_kitty_math(bufnr, block_key, blk, hash_key, data, win_w, cur_in, mcfg)
        end)
      end
    end
  else
    -- Fallback: pure-Lua 2D Unicode math renderer when MathJax or Kitty graphics is unavailable
    for _, blk in ipairs(blocks) do
      local cursor_in = anti.enabled
        and cursor_row >= (blk.start_row - anti.above)
        and cursor_row <= (blk.end_row + anti.below)

      if not cursor_in then
        local rendered_lines = latex_unicode.render_block(blk.source)
        if #rendered_lines > 0 then
          local first_line = lines[blk.start_row + 1] or ""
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
            virt_lines = #extra_vl > 0 and extra_vl or nil,
            virt_lines_above = false,
            priority = 125,
          })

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
  end

  -- 2. Inline math ($...$) inside prose lines (outside fenced code blocks and display math blocks)
  local inline_opts = vim.tbl_extend("force", mcfg, { display = false, color = mcfg.inline_color or "#D2A8FF" })
  local inline_idx = 0
  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] and not math_rows[row] and line:find("$", 1, true) then
      local is_cursor = anti.enabled and row >= (cursor_row - anti.above) and row <= (cursor_row + anti.below)
      local code_spans = inline_code_ranges(line)
      local pos = 1
      while pos <= #line do
        local s = line:find("%$", pos)
        if not s then
          break
        end
        local prev_ch = s > 1 and line:sub(s - 1, s - 1) or ""
        local next_ch = line:sub(s + 1, s + 1)
        if prev_ch == "\\" or next_ch == "$" or next_ch == "" or next_ch == " " or in_ranges(s, code_spans) then
          pos = s + 1
        else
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
            inline_idx = inline_idx + 1
            if use_kitty then
              local block_key = "inline:" .. tostring(inline_idx)
              seen[block_key] = true
              local hash_key = math_provider.cache_key(raw, inline_opts)
              local prev = math_placements[bufnr][block_key]

              if
                prev
                and prev.hash == hash_key
                and prev.start_row == row
                and prev.inline_span
                and prev.inline_span.start_col == (s - 1)
                and prev.inline_span.end_col == e
                and prev.win_w == win_w
                and prev.image_id
              then
                local should_show = not is_cursor
                if should_show ~= prev.visible then
                  clear_extmarks(bufnr, prev)
                  if should_show then
                    local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, row, s - 1, {
                      end_col = e,
                      conceal = "",
                      virt_text = prev.virt_lines[1],
                      virt_text_pos = "inline",
                      virt_text_hide = false,
                      priority = 138,
                    })
                    prev.extmark_ids = { eid }
                  end
                  prev.visible = should_show
                end
              else
                -- Show lightweight Unicode in ns_math_gfx until async TeX render replaces it
                local temp_ids = {}
                if not is_cursor then
                  local fallback_u = latex_unicode.render_inline(raw)
                  if fallback_u ~= "" then
                    local eid = vim.api.nvim_buf_set_extmark(bufnr, ns_math_gfx, row, s - 1, {
                      end_col = e,
                      conceal = "",
                      virt_text = { { fallback_u, "MarkFlowMathInline" } },
                      virt_text_pos = "inline",
                      priority = 122,
                    })
                    temp_ids = { eid }
                  end
                end
                clear_extmarks(bufnr, prev)
                math_placements[bufnr][block_key] = {
                  image_id = prev and prev.image_id or nil,
                  hash = hash_key,
                  extmark_ids = temp_ids,
                  start_row = row,
                  end_row = row,
                  inline_span = { start_col = s - 1, end_col = e },
                  visible = not is_cursor,
                  win_w = win_w,
                }
                local start_c, end_c = s - 1, e
                math_provider.render_mem_async(raw, inline_opts, function(ok, data)
                  if not ok or not data or not vim.api.nvim_buf_is_valid(bufnr) then
                    return
                  end
                  local st = state.buffers[bufnr]
                  if not state.enabled or (st and not st.enabled) then
                    return
                  end
                  local cur_r = (st and st.last_cursor_row) or cursor_row
                  local cur_in = anti.enabled and cur_r >= (row - anti.above) and cur_r <= (row + anti.below)
                  place_kitty_inline_math(bufnr, block_key, row, start_c, end_c, hash_key, data, win_w, cur_in)
                end)
              end
            elseif not is_cursor then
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
            end
            pos = e + 1
          else
            pos = s + 1
          end
        end
      end
    end
  end

  -- Clean up any stale Kitty math placements (both display & inline)
  if use_kitty and math_placements[bufnr] then
    for key, p in pairs(math_placements[bufnr]) do
      if not seen[key] then
        if p.image_id then
          kitty.delete(p.image_id)
        end
        clear_extmarks(bufnr, p)
        math_placements[bufnr][key] = nil
      end
    end
  end
end

return M
