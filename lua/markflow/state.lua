local M = {}

M.ns_text = vim.api.nvim_create_namespace("markflow_text")
M.ns_graphics = vim.api.nvim_create_namespace("markflow_graphics")

---@type boolean
M.enabled = true

---@type table<integer, table>
M.buffers = {}

---@type table<integer, table>
M.win_saved_opts = {}

---@param bufnr integer
---@return table
function M.get_buf(bufnr)
  if not M.buffers[bufnr] then
    M.buffers[bufnr] = {
      attached = false,
      enabled = true,
      debounce_timer = nil,
      graphic_timer = nil,
      placements = {}, -- block_key -> { id, hash, extmark_id, start_row, end_row, cols, rows }
      last_cursor_row = -1,
    }
  end
  return M.buffers[bufnr]
end

---@param bufnr integer
function M.clear_buf(bufnr)
  local st = M.buffers[bufnr]
  if not st then
    return
  end
  if st.debounce_timer then
    st.debounce_timer:stop()
    st.debounce_timer:close()
    st.debounce_timer = nil
  end
  if st.graphic_timer then
    st.graphic_timer:stop()
    st.graphic_timer:close()
    st.graphic_timer = nil
  end
  M.buffers[bufnr] = nil
end

return M
