local terminal = require("markflow.graphics.terminal")

local M = {}

-- Kitty Unicode Placeholder character (U+10EEEE)
M.PLACEHOLDER = vim.fn.nr2char(0x10EEEE)

-- Official Kitty diacritics table for row/column indices (0-indexed)
local DIACRITIC_CODES = {
  0x0305, 0x030D, 0x030E, 0x0310, 0x0312, 0x033D, 0x033E, 0x033F,
  0x0346, 0x034A, 0x034B, 0x034C, 0x0350, 0x0351, 0x0352, 0x0357,
  0x035B, 0x0363, 0x0364, 0x0365, 0x0366, 0x0367, 0x0368, 0x0369,
  0x036A, 0x036B, 0x036C, 0x036D, 0x036E, 0x036F, 0x0483, 0x0484,
  0x0485, 0x0486, 0x0487, 0x0592, 0x0593, 0x0594, 0x0595, 0x0597,
  0x0598, 0x0599, 0x059C, 0x059D, 0x059E, 0x059F, 0x05A0, 0x05A1,
  0x05A8, 0x05A9, 0x05AB, 0x05AC, 0x05AF, 0x05C4, 0x0610, 0x0611,
  0x0612, 0x0613, 0x0614, 0x0615, 0x0616, 0x0617, 0x0657, 0x0658,
  0x0659, 0x065A, 0x065B, 0x065D, 0x065E, 0x06D6, 0x06D7, 0x06D8,
  0x06D9, 0x06DA, 0x06DB, 0x06DC, 0x06DF, 0x06E0, 0x06E1, 0x06E2,
}

M.DIACRITICS = {}
for idx, cp in ipairs(DIACRITIC_CODES) do
  M.DIACRITICS[idx - 1] = vim.fn.nr2char(cp)
end

-- Allocate unique 24-bit image IDs (0x010001 .. 0xFFFFFE)
local next_image_id = 0x010001

---@return integer
function M.alloc_id()
  local id = next_image_id
  next_image_id = next_image_id + 1
  if next_image_id >= 0xFFFFFE then
    next_image_id = 0x010001
  end
  return id
end

---Wrap an escape sequence in tmux DCS passthrough if running inside tmux.
---@param seq string
---@param is_tmux? boolean
---@return string
function M.wrap_tmux(seq, is_tmux)
  if not is_tmux then
    return seq
  end
  return "\27Ptmux;" .. seq:gsub("\27", "\27\27") .. "\27\\"
end

---Build Kitty APC transmit + Unicode virtual placement sequence (two-step a=t + a=p, U=1).
---Note: `p` (placement ID) is intentionally omitted so it defaults to 0, matching
---placeholder cells that encode image_id in `fg` without requiring underline `sp`.
---@param image_id integer
---@param png_path string
---@param cols integer
---@param rows integer
---@return string
function M.encode_transmit_file(image_id, png_path, cols, rows)
  local payload = vim.base64.encode(png_path)
  local transmit = string.format("\27_Ga=t,f=100,t=f,i=%d,q=2;%s\27\\", image_id, payload)
  local place = string.format("\27_Ga=p,i=%d,U=1,c=%d,r=%d,q=2\27\\", image_id, cols, rows)
  return transmit .. place
end

---Build Kitty APC delete image sequence.
---@param image_id integer
---@return string
function M.encode_delete(image_id)
  return string.format("\27_Ga=d,d=I,i=%d,q=2\27\\", image_id)
end

---Send raw escape sequence to the host terminal (prefers Neovim 0.12 nvim_ui_send).
---@param seq string
---@return boolean
function M.write(seq)
  local caps = terminal.detect()
  local wire = M.wrap_tmux(seq, caps.tmux)

  if vim.api.nvim_ui_send then
    local ok = pcall(vim.api.nvim_ui_send, wire)
    if ok then
      return true
    end
  end

  local f = io.open("/dev/tty", "wb")
  if f then
    f:write(wire)
    f:flush()
    f:close()
    return true
  end

  return false
end

---Ensure highlight group encoding the 24-bit image_id in its foreground color.
---@param image_id integer
---@return string hl_group
function M.ensure_hl(image_id)
  local group = string.format("MarkFlowKittyImg_%d", image_id)
  vim.api.nvim_set_hl(0, group, { fg = string.format("#%06x", image_id) })
  return group
end

---Build Neovim virt_lines matrix of Kitty Unicode Placeholders (U+10EEEE + diacritics).
---Per Kitty spec, only the first cell of each row needs row+col(0) diacritics; subsequent
---cells in the same row auto-increment column with plain U+10EEEE.
---@param image_id integer
---@param cols integer
---@param rows integer
---@param left_pad? integer
---@return table[] virt_lines
function M.build_virt_lines(image_id, cols, rows, left_pad)
  local hl = M.ensure_hl(image_id)
  local pad = (left_pad and left_pad > 0) and string.rep(" ", left_pad) or ""
  local col0 = M.DIACRITICS[0]
  local max_rows = math.min(rows, #DIACRITIC_CODES)
  local tail = cols > 1 and string.rep(M.PLACEHOLDER, cols - 1) or ""

  local virt_lines = {}
  for r = 0, max_rows - 1 do
    local row_diacritic = M.DIACRITICS[r]
    local line_str = M.PLACEHOLDER .. row_diacritic .. col0 .. tail
    local chunks = {}
    if pad ~= "" then
      table.insert(chunks, { pad, "Normal" })
    end
    table.insert(chunks, { line_str, hl })
    table.insert(virt_lines, chunks)
  end

  return virt_lines
end

---@param image_id integer
---@param png_path string
---@param cols integer
---@param rows integer
---@return boolean
function M.transmit_file(image_id, png_path, cols, rows)
  local seq = M.encode_transmit_file(image_id, png_path, cols, rows)
  return M.write(seq)
end

---@param image_id integer
---@return boolean
function M.delete(image_id)
  return M.write(M.encode_delete(image_id))
end

return M
