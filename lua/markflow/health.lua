local M = {}

function M.check()
  local health = vim.health
  health.start("markflow.nvim")

  -- 1. Neovim version
  local v = vim.version()
  if v.major > 0 or v.minor >= 10 then
    health.ok(("Neovim %d.%d.%d"):format(v.major, v.minor, v.patch))
  else
    health.error(("Neovim >= 0.10 required (found %d.%d.%d)"):format(v.major, v.minor, v.patch))
  end

  -- 2. Treesitter markdown parsers
  for _, lang in ipairs({ "markdown", "markdown_inline" }) do
    local ok = pcall(vim.treesitter.language.inspect, lang)
    if ok then
      health.ok(("Treesitter parser '%s' available"):format(lang))
    else
      health.warn(("Treesitter parser '%s' not found (falling back to regex parser)"):format(lang))
    end
  end

  -- 3. Terminal & Kitty Graphics Protocol support
  local terminal = require("markflow.graphics.terminal")
  local caps = terminal.detect()
  if caps.kitty_graphics then
    local cell = terminal.cell_size_px()
    health.ok(
      ("Terminal '%s' supports Kitty Graphics (cell size: %dx%d px, source: %s)"):format(
        caps.name,
        cell.width,
        cell.height,
        cell.source
      )
    )
  else
    health.warn(
      ("Terminal '%s' does not advertise Kitty Graphics support; inline diagrams disabled"):format(caps.name)
    )
  end

  if caps.tmux then
    health.info("Running inside tmux: DCS passthrough will be used (ensure `set -g allow-passthrough on`)")
  end

  -- 4. Providers
  local providers = require("markflow.providers")
  for _, p in ipairs(providers.list()) do
    if p.health then
      local res = p.health()
      if res.ok then
        health.ok(("Provider [%s]: %s"):format(p.name, res.message))
      elseif p.enabled then
        health.warn(("Provider [%s]: %s"):format(p.name, res.message))
      else
        health.info(("Provider [%s] (disabled): %s"):format(p.name, res.message))
      end
    end
  end

  -- 5. Cache directory
  local cache = require("markflow.graphics.cache")
  local info = cache.info()
  health.ok(("Cache dir: %s (%d file(s), %.1f KB)"):format(info.dir, info.count, info.bytes / 1024))
end

return M
