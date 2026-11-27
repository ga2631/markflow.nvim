local png = require("markflow.graphics.png")
local uv = vim.uv or vim.loop

local function write_bytes(path, data)
  local fd = assert(uv.fs_open(path, "w", 384))
  uv.fs_write(fd, data, -1)
  uv.fs_close(fd)
end

local function make_png_header(w, h)
  local function u32_be(n)
    return string.char(
      math.floor(n / 16777216) % 256,
      math.floor(n / 65536) % 256,
      math.floor(n / 256) % 256,
      n % 256
    )
  end
  return "\137PNG\r\n\26\n" .. u32_be(13) .. "IHDR" .. u32_be(w) .. u32_be(h) .. "\8\6\0\0\0"
end

describe("graphics.png", function()
  it("reads width and height from valid PNG IHDR", function()
    local path = vim.fn.tempname() .. ".png"
    write_bytes(path, make_png_header(1280, 720))
    local w, h, err = png.dimensions(path)
    uv.fs_unlink(path)
    assert_eq(err, nil)
    assert_eq(w, 1280)
    assert_eq(h, 720)
  end)

  it("rejects non-PNG files", function()
    local path = vim.fn.tempname() .. ".txt"
    write_bytes(path, "not a png file at all 1234567890")
    local w, h, err = png.dimensions(path)
    uv.fs_unlink(path)
    assert_eq(w, nil)
    assert_eq(h, nil)
    assert_true(err ~= nil and err:find("signature", 1, true) ~= nil)
  end)

  it("rejects truncated files", function()
    local path = vim.fn.tempname() .. ".png"
    write_bytes(path, "\137PNG\r\n\26\nshort")
    local w, h, err = png.dimensions(path)
    uv.fs_unlink(path)
    assert_eq(w, nil)
    assert_eq(h, nil)
    assert_true(err ~= nil and err:find("truncated", 1, true) ~= nil)
  end)
end)
