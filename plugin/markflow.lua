if vim.g.loaded_markflow then
  return
end
vim.g.loaded_markflow = 1

local function cmd(name, fn, opts)
  vim.api.nvim_create_user_command(name, fn, opts or {})
end

cmd("MarkFlowToggle", function()
  require("markflow").toggle()
end, { desc = "Toggle MarkFlow rendering" })

cmd("MarkFlowEnable", function()
  require("markflow").enable()
end, { desc = "Enable MarkFlow rendering" })

cmd("MarkFlowDisable", function()
  require("markflow").disable()
end, { desc = "Disable MarkFlow rendering" })

cmd("MarkFlowRefresh", function()
  require("markflow").refresh()
end, { desc = "Force refresh MarkFlow rendering and diagrams" })

cmd("MarkFlowPreview", function()
  require("markflow.graphics.float").toggle()
end, { desc = "Preview Mermaid/diagram in a floating window" })

cmd("MarkFlowToc", function()
  require("markflow.toc.sidebar").toggle()
end, { desc = "Toggle MarkFlow Table of Contents sidebar" })

cmd("MarkFlowTocInsert", function()
  require("markflow.toc.in_file").insert_or_update()
end, { desc = "Insert or update in-file Markdown Table of Contents" })

cmd("MarkFlowCacheClear", function()
  local count = require("markflow.graphics.cache").clear()
  vim.notify(("MarkFlow: cleared %d cached diagram(s)."):format(count), vim.log.levels.INFO)
end, { desc = "Clear MarkFlow diagram PNG cache" })

cmd("MarkFlowCacheInfo", function()
  local info = require("markflow.graphics.cache").info()
  vim.notify(
    ("MarkFlow Cache: %d file(s), %.1f KB (%s)"):format(info.count, info.bytes / 1024, info.dir),
    vim.log.levels.INFO
  )
end, { desc = "Show MarkFlow diagram cache stats" })

cmd("MarkFlowInstall", function()
  require("markflow.providers.mermaid").install()
end, { desc = "Install @mermaid-js/mermaid-cli (mmdc) locally for MarkFlow" })

cmd("MarkFlowInstallMath", function()
  require("markflow.providers.math").install()
end, { desc = "Install mathjax-full + @resvg/resvg-js for TeX-grade inline math" })
