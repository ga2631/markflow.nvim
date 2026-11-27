local terminal = require("markflow.graphics.terminal")

local M = {}

-- Kitty Unicode Placeholder character (U+10EEEE)
M.PLACEHOLDER = vim.fn.nr2char(0x10EEEE)

-- Official Kitty diacritics table for row/column indices (0-indexed)
-- stylua: ignore
local DIACRITIC_HEX = vim.split(
  "0305,030D,030E,0310,0312,033D,033E,033F,0346,034A,034B,034C,0350,0351,0352,0357,035B,0363,0364,0365,0366,0367,0368,0369,036A,036B,036C,036D,036E,036F,0483,0484,0485,0486,0487,0592,0593,0594,0595,0597,0598,0599,059C,059D,059E,059F,05A0,05A1,05A8,05A9,05AB,05AC,05AF,05C4,0610,0611,0612,0613,0614,0615,0616,0617,0657,0658,0659,065A,065B,065D,065E,06D6,06D7,06D8,06D9,06DA,06DB,06DC,06DF,06E0,06E1,06E2,06E4,06E7,06E8,06EB,06EC,0730,0732,0733,0735,0736,073A,073D,073F,0740,0741,0743,0745,0747,0749,074A,07EB,07EC,07ED,07EE,07EF,07F0,07F1,07F3,0816,0817,0818,0819,081B,081C,081D,081E,081F,0820,0821,0822,0823,0825,0826,0827,0829,082A,082B,082C,082D,0951,0953,0954,0F82,0F83,0F86,0F87,135D,135E,135F,17DD,193A,1A17,1A75,1A76,1A77,1A78,1A79,1A7A,1A7B,1A7C,1B6B,1B6D,1B6E,1B6F,1B70,1B71,1B72,1B73,1CD0,1CD1,1CD2,1CDA,1CDB,1CE0,1DC0,1DC1,1DC3,1DC4,1DC5,1DC6,1DC7,1DC8,1DC9,1DCB,1DCC,1DD1,1DD2,1DD3,1DD4,1DD5,1DD6,1DD7,1DD8,1DD9,1DDA,1DDB,1DDC,1DDD,1DDE,1DDF,1DE0,1DE1,1DE2,1DE3,1DE4,1DE5,1DE6,1DFE,20D0,20D1,20D4,20D5,20D6,20D7,20DB,20DC,20E1,20E7,20E9,20F0,2CEF,2CF0,2CF1,2DE0,2DE1,2DE2,2DE3,2DE4,2DE5,2DE6,2DE7,2DE8,2DE9,2DEA,2DEB,2DEC,2DED,2DEE,2DEF,2DF0,2DF1,2DF2,2DF3,2DF4,2DF5,2DF6,2DF7,2DF8,2DF9,2DFA,2DFB,2DFC,2DFD,2DFE,2DFF,A66F,A67C,A67D,A6F0,A6F1,A8E0,A8E1,A8E2,A8E3,A8E4,A8E5,A8E6,A8E7,A8E8,A8E9,A8EA,A8EB,A8EC,A8ED,A8EE,A8EF,A8F0,A8F1,AAB0,AAB2,AAB3,AAB7,AAB8,AABE,AABF,AAC1,FE20,FE21,FE22,FE23,FE24,FE25,FE26,10A0F,10A38,1D185,1D186,1D187,1D188,1D189,1D1AA,1D1AB,1D1AC,1D1AD,1D242,1D243,1D244",
  ","
)

M.MAX_GRID = #DIACRITIC_HEX
M.DIACRITICS = {}
for idx, hex_str in ipairs(DIACRITIC_HEX) do
  M.DIACRITICS[idx - 1] = vim.fn.nr2char(tonumber(hex_str, 16))
end

-- Allocate unique 24-bit image IDs (1 .. 0xFFFFFE)
local next_image_id = 100

---@return integer
function M.alloc_id()
  local id = next_image_id
  next_image_id = next_image_id + 1
  if next_image_id >= 0xFFFFFE then
    next_image_id = 100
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

---Build Kitty APC transmit + Unicode virtual placement sequence (a=t + a=p, U=1, C=1).
---`p` (placement ID) is intentionally omitted (= 0) because Neovim's TUI does not emit
---SGR 58 (underline color `sp`) unless underline is active; with p=0 Ghostty matches
---placeholder cells solely by 24-bit `fg` (image_id) + row/col diacritics.
---@param image_id integer
---@param png_path string
---@param cols integer
---@param rows integer
---@return string
function M.encode_transmit_file(image_id, png_path, cols, rows)
  local payload = vim.base64.encode(png_path)
  local transmit = string.format("\27_Ga=t,f=100,t=f,i=%d,q=2;%s\27\\", image_id, payload)
  local place = string.format("\27_Ga=p,U=1,i=%d,C=1,c=%d,r=%d,q=2\27\\", image_id, cols, rows)
  return transmit .. place
end

---Build Kitty APC delete image sequence.
---@param image_id integer
---@return string
function M.encode_delete(image_id)
  return string.format("\27_Ga=d,d=I,i=%d,q=2\27\\", image_id)
end

---Send raw escape sequence to the host terminal (prefers Neovim 0.12 nvim_ui_send).
---Returns false if no UI is attached yet (e.g., during early startup before UIEnter).
---@param seq string
---@return boolean
function M.write(seq)
  local caps = terminal.detect()
  local wire = M.wrap_tmux(seq, caps.tmux)

  if vim.api.nvim_ui_send then
    if #vim.api.nvim_list_uis() == 0 then
      return false
    end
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

---Ensure highlight group encoding 24-bit image_id in `fg` (placement_id defaults to 0).
---@param image_id integer
---@return string hl_group
function M.ensure_hl(image_id)
  local group = string.format("MarkFlowKittyImg_%d", image_id)
  vim.api.nvim_set_hl(0, group, {
    fg = image_id,
    bg = "NONE",
    nocombine = true,
  })
  return group
end

---Build Neovim virt_lines matrix of Kitty Unicode Placeholders (U+10EEEE + row/col diacritics).
---Emits explicit row & col diacritics on every cell so Neovim partial redraws never break Ghostty.
---@param image_id integer
---@param cols integer
---@param rows integer
---@param left_pad? integer
---@return table[] virt_lines
function M.build_virt_lines(image_id, cols, rows, left_pad)
  local hl = M.ensure_hl(image_id)
  local pad = (left_pad and left_pad > 0) and string.rep(" ", left_pad) or ""
  local max_rows = math.min(rows, M.MAX_GRID)
  local max_cols = math.min(cols, M.MAX_GRID)

  local virt_lines = {}
  for r = 0, max_rows - 1 do
    local row_d = M.DIACRITICS[r]
    local cells = {}
    for c = 0, max_cols - 1 do
      cells[c + 1] = M.PLACEHOLDER .. row_d .. M.DIACRITICS[c]
    end
    local chunks = {}
    if pad ~= "" then
      table.insert(chunks, { pad })
    end
    table.insert(chunks, { table.concat(cells), hl })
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
  local c = math.min(cols, M.MAX_GRID)
  local r = math.min(rows, M.MAX_GRID)
  local payload = vim.base64.encode(png_path)
  local transmit = string.format("\27_Ga=t,f=100,t=f,i=%d,q=2;%s\27\\", image_id, payload)
  local place = string.format("\27_Ga=p,U=1,i=%d,C=1,c=%d,r=%d,q=2\27\\", image_id, c, r)
  return M.write(transmit) and M.write(place)
end

---Build Kitty APC direct-transmission (t=d, in-memory base64 PNG chunks) + U=1 virtual placement.
---Zero files written to disk; works locally on Ghostty/Kitty and over SSH.
---@param image_id integer
---@param png_b64 string
---@param cols integer
---@param rows integer
---@return string[] chunks
function M.encode_transmit_direct(image_id, png_b64, cols, rows)
  local chunk_size = 4096
  local out = {}
  local len = #png_b64
  local offset = 1
  local first = true

  while offset <= len do
    local chunk = png_b64:sub(offset, offset + chunk_size - 1)
    offset = offset + chunk_size
    local more = (offset <= len) and 1 or 0
    if first then
      table.insert(out, string.format("\27_Ga=t,f=100,t=d,i=%d,m=%d,q=2;%s\27\\", image_id, more, chunk))
      first = false
    else
      table.insert(out, string.format("\27_Gm=%d,q=2;%s\27\\", more, chunk))
    end
  end

  table.insert(out, string.format("\27_Ga=p,U=1,i=%d,C=1,c=%d,r=%d,q=2\27\\", image_id, cols, rows))
  return out
end

---@param image_id integer
---@param png_b64 string
---@param cols integer
---@param rows integer
---@return boolean
function M.transmit_direct(image_id, png_b64, cols, rows)
  local c = math.min(cols, M.MAX_GRID)
  local r = math.min(rows, M.MAX_GRID)
  local chunks = M.encode_transmit_direct(image_id, png_b64, c, r)
  for _, seq in ipairs(chunks) do
    if not M.write(seq) then
      return false
    end
  end
  return true
end

---@param image_id integer
---@return boolean
function M.delete(image_id)
  return M.write(M.encode_delete(image_id))
end

return M
