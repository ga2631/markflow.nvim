local config = require("markflow.config")
local cache = require("markflow.graphics.cache")
local uv = vim.uv or vim.loop

describe("graphics.cache", function()
  local tmp_dir = vim.fn.tempname() .. "_mf_cache"
  config.setup({ graphics = { cache_dir = tmp_dir, max_cache_files = 2 } })

  it("produces deterministic SHA-256 hashes sensitive to fingerprint and source", function()
    local h1 = cache.hash("mermaid", "dark;transparent;2", "graph TD; A-->B;")
    local h2 = cache.hash("mermaid", "dark;transparent;2", "graph TD; A-->B;")
    local h3 = cache.hash("mermaid", "default;transparent;2", "graph TD; A-->B;")
    assert_eq(h1, h2)
    assert_true(h1 ~= h3)
    assert_eq(#h1, 64)
  end)

  it("deduplicates concurrent in-flight jobs", function()
    local results = {}
    local owner1 = cache.acquire_job("job_a", function(ok, p)
      table.insert(results, { ok = ok, path = p })
    end)
    local owner2 = cache.acquire_job("job_a", function(ok, p)
      table.insert(results, { ok = ok, path = p })
    end)
    assert_eq(owner1, true)
    assert_eq(owner2, false)

    cache.finish_job("job_a", true, "/tmp/demo.png")
    assert_eq(#results, 2)
    assert_eq(results[1].path, "/tmp/demo.png")
    assert_eq(results[2].path, "/tmp/demo.png")
  end)

  it("tracks cache info and clears cached PNGs", function()
    local p1 = cache.path_for("mermaid", "aaa")
    local fd = assert(uv.fs_open(p1, "w", 384))
    uv.fs_write(fd, "12345678", -1)
    uv.fs_close(fd)

    assert_eq(cache.exists(p1), true)
    local info = cache.info()
    assert_eq(info.count, 1)
    assert_eq(info.bytes, 8)

    local cleared = cache.clear()
    assert_eq(cleared, 1)
    assert_eq(cache.exists(p1), false)
  end)
end)
