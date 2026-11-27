local config = require("markflow.config")
local highlights = require("markflow.highlights")
local state = require("markflow.state")
local engine = require("markflow.engine")
local graphics = require("markflow.graphics.manager")
local providers = require("markflow.providers")

local M = {}

local is_setup = false

local function is_target_ft(ft)
  for _, allowed in ipairs(config.get().filetypes or { "markdown" }) do
    if ft == allowed then
      return true
    end
  end
  return false
end

---@param user_opts? table
function M.setup(user_opts)
  config.setup(user_opts)
  state.enabled = config.get().enabled
  highlights.setup()
  providers.ensure_defaults()

  local group = vim.api.nvim_create_augroup("markflow_core", { clear = true })

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = config.get().filetypes,
    callback = function(ev)
      engine.attach(ev.buf)
    end,
  })

  vim.api.nvim_create_autocmd("UIEnter", {
    group = group,
    callback = function()
      vim.schedule(function()
        M.refresh()
      end)
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      graphics.clear_all()
      require("markflow.markdown.math").clear_all()
      require("markflow.graphics.float").close()
    end,
  })

  is_setup = true

  -- Attach immediately to any already-open markdown buffers
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and is_target_ft(vim.bo[bufnr].filetype) then
      engine.attach(bufnr)
    end
  end
end

---@param provider MarkFlowProvider
function M.register_provider(provider)
  providers.register(provider)
end

function M.enable()
  if not is_setup then
    M.setup()
  end
  state.enabled = true
  for bufnr, st in pairs(state.buffers) do
    st.enabled = true
    engine.render(bufnr, true)
  end
end

function M.disable()
  state.enabled = false
  for bufnr, st in pairs(state.buffers) do
    st.enabled = false
    engine.render(bufnr, false)
  end
end

function M.toggle()
  if state.enabled then
    M.disable()
  else
    M.enable()
  end
end

function M.refresh(bufnr)
  local math_md = require("markflow.markdown.math")
  if bufnr then
    graphics.clear_buffer(bufnr)
    math_md.clear_buffer(bufnr)
    engine.render(bufnr, true)
    return
  end
  local cur = vim.api.nvim_get_current_buf()
  local refreshed = false
  for b in pairs(state.buffers) do
    if vim.api.nvim_buf_is_valid(b) then
      graphics.clear_buffer(b)
      math_md.clear_buffer(b)
      engine.render(b, true)
      refreshed = true
    end
  end
  if not refreshed and vim.api.nvim_buf_is_valid(cur) then
    graphics.clear_buffer(cur)
    math_md.clear_buffer(cur)
    engine.render(cur, true)
  end
end

return M
