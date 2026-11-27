local uv = vim.uv or vim.loop

local M = {}

local PNG_SIG = "\137PNG\r\n\26\n"

---@param bytes string
---@param offset integer 1-indexed start offset
---@return integer
local function read_u32_be(bytes, offset)
  local b1, b2, b3, b4 = bytes:byte(offset, offset + 3)
  return b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
end

---Read PNG pixel dimensions directly from the 24-byte IHDR header (zero external tools).
---@param path string
---@return integer|nil width, integer|nil height, string|nil err
function M.dimensions(path)
  local fd, open_err = uv.fs_open(path, "r", 438)
  if not fd then
    return nil, nil, "open failed: " .. tostring(open_err)
  end

  local header, read_err = uv.fs_read(fd, 24, 0)
  uv.fs_close(fd)

  if not header or #header < 24 then
    return nil, nil, "truncated PNG header: " .. tostring(read_err or "too short")
  end

  if header:sub(1, 8) ~= PNG_SIG then
    return nil, nil, "invalid PNG signature"
  end

  if header:sub(13, 16) ~= "IHDR" then
    return nil, nil, "missing IHDR chunk"
  end

  local width = read_u32_be(header, 17)
  local height = read_u32_be(header, 21)

  if width <= 0 or height <= 0 then
    return nil, nil, "invalid PNG dimensions"
  end

  return width, height, nil
end

return M
