local kitty = require("markflow.graphics.kitty")
local terminal = require("markflow.graphics.terminal")

describe("graphics.kitty", function()
  it("encodes two-step a=t + a=p U=1 C=1 sequence without p= so p=0 matches fg-only cells", function()
    local seq = kitty.encode_transmit_file(65537, "/tmp/test.png", 40, 12)
    local expected_b64 = vim.base64.encode("/tmp/test.png")
    local expected = "\27_Ga=t,f=100,t=f,i=65537,q=2;"
      .. expected_b64
      .. "\27\\\27_Ga=p,U=1,i=65537,C=1,c=40,r=12,q=2\27\\"
    assert_eq(seq, expected)
  end)

  it("encodes chunked in-memory direct transmission (t=d) + U=1 placement", function()
    local big_b64 = string.rep("A", 5000)
    local chunks = kitty.encode_transmit_direct(200, big_b64, 30, 3)
    assert_eq(#chunks, 3) -- 2 data chunks (4096 + 904) + 1 a=p placement
    assert_true(chunks[1]:find("a=t,f=100,t=d,i=200,m=1,q=2;", 1, true) ~= nil)
    assert_true(chunks[2]:find("m=0,q=2;", 1, true) ~= nil)
    assert_eq(chunks[3], "\27_Ga=p,U=1,i=200,C=1,c=30,r=3,q=2\27\\")
  end)

  it("encodes delete image sequence", function()
    assert_eq(kitty.encode_delete(65537), "\27_Ga=d,d=I,i=65537,q=2\27\\")
  end)

  it("wraps escape sequences for tmux DCS passthrough", function()
    local raw = "\27_Ga=d,d=I,i=1,q=2\27\\"
    local wrapped = kitty.wrap_tmux(raw, true)
    assert_true(wrapped:sub(1, 7) == "\27Ptmux;")
    assert_true(wrapped:find("\27\27_G", 1, true) ~= nil)
    assert_eq(kitty.wrap_tmux(raw, false), raw)
  end)

  it("builds Unicode placeholder virt_lines with row+col diacritics and image_id highlight", function()
    local vl = kitty.build_virt_lines(0x010002, 5, 3, 2)
    assert_eq(#vl, 3)
    -- Each line has pad chunk + placeholder chunk
    assert_eq(vl[1][1][1], "  ")
    assert_eq(vl[1][2][2], "MarkFlowKittyImg_65538")
    -- Starts with U+10EEEE + row diacritic + col0 diacritic
    assert_true(vl[1][2][1]:find(kitty.PLACEHOLDER, 1, true) == 1)
  end)

  it("computes aspect-ratio-preserving cell bounds", function()
    local cols, rows = terminal.fit_cells(900, 360, 100, 40)
    assert_true(cols > 0 and cols <= 96)
    assert_true(rows > 0 and rows <= 36)
  end)
end)
