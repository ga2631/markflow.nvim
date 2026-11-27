local config = require("markflow.config")

local M = {}

---@class MarkFlowTerminalCaps
---@field name string
---@field kitty_graphics boolean
---@field tmux boolean

---Detect terminal capabilities from environment variables.
---@return MarkFlowTerminalCaps
function M.detect()
  local term_program = (vim.env.TERM_PROGRAM or ""):lower()
  local term = (vim.env.TERM or ""):lower()
  local is_tmux = (vim.env.TMUX ~= nil and vim.env.TMUX ~= "")
  local is_ghostty = term_program == "ghostty" or (vim.env.GHOSTTY_RESOURCES_DIR ~= nil) or term:find("ghostty", 1, true) ~= nil
  local is_kitty = (vim.env.KITTY_WINDOW_ID ~= nil) or term:find("kitty", 1, true) ~= nil
  local is_wezterm = term_program == "wezterm"

  local name = "unknown"
  if is_ghostty then
    name = "ghostty"
  elseif is_kitty then
    name = "kitty"
  elseif is_wezterm then
    name = "wezterm"
  elseif term_program ~= "" then
    name = term_program
  elseif term ~= "" then
    name = term
  end

  return {
    name = name,
    kitty_graphics = is_ghostty or is_kitty or is_wezterm,
    tmux = is_tmux,
  }
end

local ffi_initialized = false
local function query_ioctl_winsize()
  local ok_ffi, ffi = pcall(require, "ffi")
  if not ok_ffi then
    return nil
  end

  if not ffi_initialized then
    pcall(ffi.cdef, [[
      struct markflow_winsize {
        unsigned short ws_row;
        unsigned short ws_col;
        unsigned short ws_xpixel;
        unsigned short ws_ypixel;
      };
      int ioctl(int fd, unsigned long request, ...);
    ]])
    ffi_initialized = true
  end

  local TIOCGWINSZ = (jit and jit.os == "OSX") and 0x40087468 or 0x5413
  local ws = ffi.new("struct markflow_winsize")
  for _, fd in ipairs({ 1, 0, 2 }) do
    local res = ffi.C.ioctl(fd, TIOCGWINSZ, ws)
    if res == 0 and ws.ws_col > 0 and ws.ws_row > 0 and ws.ws_xpixel > 0 and ws.ws_ypixel > 0 then
      return {
        width = ws.ws_xpixel / ws.ws_col,
        height = ws.ws_ypixel / ws.ws_row,
        source = "ioctl",
      }
    end
  end

  return nil
end

---Get pixel size of a single terminal cell.
---@return { width: number, height: number, source: string }
function M.cell_size_px()
  local ok, res = pcall(query_ioctl_winsize)
  if ok and res and res.width > 0 and res.height > 0 then
    return res
  end

  local fb = config.get().graphics.fallback_cell_px
  return {
    width = fb.width or 9,
    height = fb.height or 18,
    source = "fallback",
  }
end

---Compute terminal (cols, rows) preserving image aspect ratio within window bounds.
---@param img_w integer
---@param img_h integer
---@param win_w integer
---@param win_h integer
---@return integer cols, integer rows
function M.fit_cells(img_w, img_h, win_w, win_h)
  local gcfg = config.get().graphics
  local cell = M.cell_size_px()

  local max_cols = math.max(10, math.min(gcfg.max_cols or 120, math.floor(win_w * (gcfg.max_width_ratio or 0.9))))
  local max_rows = math.max(4, math.min(gcfg.max_rows or 30, math.floor(win_h * (gcfg.max_height_ratio or 0.55))))

  local raw_cols = img_w / cell.width
  local raw_rows = img_h / cell.height

  local scale = 1.0
  if raw_cols > max_cols then
    scale = math.min(scale, max_cols / raw_cols)
  end
  if raw_rows > max_rows then
    scale = math.min(scale, max_rows / raw_rows)
  end

  local cols = math.max(2, math.floor(raw_cols * scale + 0.5))
  local rows = math.max(1, math.floor(raw_rows * scale + 0.5))
  return cols, rows
end

return M
