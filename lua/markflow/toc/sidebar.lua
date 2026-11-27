local config = require("markflow.config")
local code_mod = require("markflow.markdown.code")

local M = {}

local sidebar_state = {
  win = nil,
  buf = nil,
  source_win = nil,
  source_buf = nil,
  items = {},
}

---@param bufnr integer
---@return { level: integer, text: string, row: integer }[]
function M.extract_headings(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local _, code_rows = code_mod.scan_blocks(lines)
  local headings = {}
  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] then
      local hashes, title = line:match("^(#+)%s+(.-)%s*$")
      if hashes and #hashes <= 6 and title ~= "" then
        title = title:gsub("%s+#+%s*$", "")
        table.insert(headings, {
          level = #hashes,
          text = title,
          row = row,
        })
      end
    end
  end
  return headings
end

local function render_sidebar()
  if not (sidebar_state.buf and vim.api.nvim_buf_is_valid(sidebar_state.buf)) then
    return
  end
  if not (sidebar_state.source_buf and vim.api.nvim_buf_is_valid(sidebar_state.source_buf)) then
    return
  end

  local scfg = config.get().toc.sidebar
  local items = M.extract_headings(sidebar_state.source_buf)
  sidebar_state.items = items

  local display = {}
  local min_level = 6
  for _, item in ipairs(items) do
    if item.level < min_level then
      min_level = item.level
    end
  end

  for idx, item in ipairs(items) do
    local depth = math.max(0, item.level - min_level)
    local prefix = ""
    if depth > 0 then
      local is_last = (idx == #items) or (items[idx + 1].level < item.level)
      local branch = is_last and scfg.guides.last_item or scfg.guides.mid_item
      prefix = string.rep(scfg.guides.nested_top, math.max(0, depth - 1)) .. branch
    else
      prefix = (scfg.icon or "▎") .. " "
    end
    table.insert(display, prefix .. item.text)
  end

  if #display == 0 then
    display = { " (No headings)" }
  end

  vim.bo[sidebar_state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(sidebar_state.buf, 0, -1, false, display)
  vim.bo[sidebar_state.buf].modifiable = false

  -- Highlight heading levels
  local ns = vim.api.nvim_create_namespace("markflow_toc_sidebar")
  vim.api.nvim_buf_clear_namespace(sidebar_state.buf, ns, 0, -1)
  for idx, item in ipairs(items) do
    vim.api.nvim_buf_set_extmark(sidebar_state.buf, ns, idx - 1, 0, {
      end_col = #display[idx],
      hl_group = "MarkFlowH" .. item.level,
    })
  end
end

local function jump_to_selected()
  if not (sidebar_state.win and vim.api.nvim_win_is_valid(sidebar_state.win)) then
    return
  end
  local line_nr = vim.api.nvim_win_get_cursor(sidebar_state.win)[1]
  local item = sidebar_state.items[line_nr]
  if not item then
    return
  end
  if sidebar_state.source_win and vim.api.nvim_win_is_valid(sidebar_state.source_win) then
    vim.api.nvim_set_current_win(sidebar_state.source_win)
    vim.api.nvim_win_set_cursor(sidebar_state.source_win, { item.row + 1, 0 })
    vim.cmd("normal! zz")
  end
end

function M.close()
  if sidebar_state.win and vim.api.nvim_win_is_valid(sidebar_state.win) then
    pcall(vim.api.nvim_win_close, sidebar_state.win, true)
  end
  sidebar_state.win = nil
end

function M.open()
  if sidebar_state.win and vim.api.nvim_win_is_valid(sidebar_state.win) then
    render_sidebar()
    return
  end

  local src_win = vim.api.nvim_get_current_win()
  local src_buf = vim.api.nvim_win_get_buf(src_win)
  sidebar_state.source_win = src_win
  sidebar_state.source_buf = src_buf

  if not (sidebar_state.buf and vim.api.nvim_buf_is_valid(sidebar_state.buf)) then
    sidebar_state.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[sidebar_state.buf].buftype = "nofile"
    vim.bo[sidebar_state.buf].bufhidden = "hide"
    vim.bo[sidebar_state.buf].swapfile = false
    vim.bo[sidebar_state.buf].filetype = "markflow_toc"
    vim.keymap.set("n", "<CR>", jump_to_selected, { buffer = sidebar_state.buf, silent = true, desc = "Jump to heading" })
    vim.keymap.set("n", "q", M.close, { buffer = sidebar_state.buf, silent = true, desc = "Close MarkFlow ToC" })
    vim.keymap.set("n", "<Esc>", M.close, { buffer = sidebar_state.buf, silent = true, desc = "Close MarkFlow ToC" })
  end

  local scfg = config.get().toc.sidebar
  local split_cmd = scfg.position == "left" and "topleft vertical split" or "botright vertical split"
  vim.cmd(split_cmd)
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, sidebar_state.buf)
  vim.api.nvim_win_set_width(win, math.max(scfg.min_width, math.min(scfg.max_width, scfg.width)))

  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = true
  vim.wo[win].winfixwidth = true
  if scfg.transparent then
    vim.wo[win].winhl = "Normal:MarkFlowTocNormal,NormalNC:MarkFlowTocNormal,CursorLine:MarkFlowTocLine"
  end

  sidebar_state.win = win
  render_sidebar()

  -- Keep focus on source window
  if vim.api.nvim_win_is_valid(src_win) then
    vim.api.nvim_set_current_win(src_win)
  end
end

function M.toggle()
  if sidebar_state.win and vim.api.nvim_win_is_valid(sidebar_state.win) then
    M.close()
  else
    M.open()
  end
end

function M.refresh()
  if sidebar_state.win and vim.api.nvim_win_is_valid(sidebar_state.win) then
    render_sidebar()
  end
end

return M
