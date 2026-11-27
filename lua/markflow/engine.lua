local uv = vim.uv or vim.loop
local config = require("markflow.config")
local state = require("markflow.state")
local heading = require("markflow.markdown.heading")
local code = require("markflow.markdown.code")
local list = require("markflow.markdown.list")
local callout = require("markflow.markdown.callout")
local pipe_table = require("markflow.markdown.table")
local math_md = require("markflow.markdown.math")
local graphics = require("markflow.graphics.manager")
local providers = require("markflow.providers")
local toc_sidebar = require("markflow.toc.sidebar")

local M = {}

local function apply_win_options(win, rendered)
  if not vim.api.nvim_win_is_valid(win) then
    return
  end
  local wopts = config.get().win_options
  if not wopts then
    return
  end
  for opt, vals in pairs(wopts) do
    local target = rendered and vals.rendered or vals.default
    if target ~= nil then
      pcall(vim.api.nvim_set_option_value, opt, target, { scope = "local", win = win })
    end
  end
end

---@param bufnr integer
---@return integer|nil win, integer cursor_row, integer win_width
local function resolve_win_context(bufnr)
  local cur_win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_buf(cur_win) == bufnr then
    local row = vim.api.nvim_win_get_cursor(cur_win)[1] - 1
    return cur_win, row, vim.api.nvim_win_get_width(cur_win)
  end

  local wins = vim.fn.win_findbuf(bufnr)
  if wins and #wins > 0 and vim.api.nvim_win_is_valid(wins[1]) then
    local w = wins[1]
    local row = vim.api.nvim_win_get_cursor(w)[1] - 1
    return w, row, vim.api.nvim_win_get_width(w)
  end

  return nil, -1, 80
end

---Render text Markdown extmarks synchronously.
---@param bufnr integer
---@param include_graphics? boolean
function M.render(bufnr, include_graphics)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local st = state.get_buf(bufnr)
  local win, cursor_row, win_width = resolve_win_context(bufnr)

  if not state.enabled or not st.enabled then
    vim.api.nvim_buf_clear_namespace(bufnr, state.ns_text, 0, -1)
    graphics.clear_buffer(bufnr)
    math_md.clear_buffer(bufnr)
    if win then
      apply_win_options(win, false)
    end
    return
  end

  local opts = config.get()
  if win then
    apply_win_options(win, true)
  end

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local blocks, code_rows = code.scan_blocks(lines)

  vim.api.nvim_buf_clear_namespace(bufnr, state.ns_text, 0, -1)

  heading.render(bufnr, state.ns_text, lines, code_rows, cursor_row, opts, win_width)
  code.render(bufnr, state.ns_text, lines, blocks, code_rows, cursor_row, opts, win_width)
  list.render(bufnr, state.ns_text, lines, code_rows, cursor_row, opts)
  callout.render(bufnr, state.ns_text, lines, code_rows, cursor_row, opts)
  pipe_table.render(bufnr, state.ns_text, lines, code_rows, cursor_row, opts)
  math_md.render(bufnr, state.ns_text, lines, code_rows, cursor_row, opts, win_width)

  st.last_cursor_row = cursor_row

  if include_graphics then
    graphics.render_buffer(bufnr, win or 0, providers.list(), lines, cursor_row)
  end
end

local function schedule_render(bufnr, delay_ms, include_graphics)
  local st = state.get_buf(bufnr)
  if st.debounce_timer then
    st.debounce_timer:stop()
  else
    st.debounce_timer = uv.new_timer()
  end

  st.debounce_timer:start(delay_ms, 0, function()
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        M.render(bufnr, include_graphics)
      end
    end)
  end)
end

local function schedule_graphics(bufnr)
  local st = state.get_buf(bufnr)
  local delay = (config.get().providers.mermaid and config.get().providers.mermaid.debounce_ms) or 500
  if st.graphic_timer then
    st.graphic_timer:stop()
  else
    st.graphic_timer = uv.new_timer()
  end

  st.graphic_timer:start(delay, 0, function()
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        local win, cursor_row = resolve_win_context(bufnr)
        local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
        graphics.render_buffer(bufnr, win or 0, providers.list(), lines, cursor_row)
      end
    end)
  end)
end

---@param bufnr integer
function M.attach(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  local st = state.get_buf(bufnr)
  if st.attached then
    M.render(bufnr, true)
    return
  end
  st.attached = true

  -- Disable vertical indent guides (snacks.indent, mini.indentscope, ibl) in markdown buffers
  if config.get().disable_indent_guides then
    vim.b[bufnr].snacks_indent = false
    vim.b[bufnr].miniindentscope_disable = true
    vim.b[bufnr].ibl_enabled = false
  end

  local group = vim.api.nvim_create_augroup("markflow_buf_" .. bufnr, { clear = true })
  local debounce = config.get().debounce_ms or 80

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "WinResized" }, {
    group = group,
    buffer = bufnr,
    callback = function()
      M.render(bufnr, true)
    end,
  })

  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "ModeChanged" }, {
    group = group,
    buffer = bufnr,
    callback = function()
      local _, row = resolve_win_context(bufnr)
      if row ~= st.last_cursor_row then
        M.render(bufnr, false)
        graphics.update_cursor(bufnr, row)
        math_md.update_cursor(bufnr, row)
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    buffer = bufnr,
    callback = function()
      schedule_render(bufnr, debounce, false)
      schedule_graphics(bufnr)
      toc_sidebar.refresh()
    end,
  })

  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    buffer = bufnr,
    callback = function()
      M.render(bufnr, true)
      toc_sidebar.refresh()
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWipeout", "BufUnload" }, {
    group = group,
    buffer = bufnr,
    callback = function()
      graphics.clear_buffer(bufnr)
      math_md.clear_buffer(bufnr)
      state.clear_buf(bufnr)
    end,
  })

  M.render(bufnr, true)
end

return M
