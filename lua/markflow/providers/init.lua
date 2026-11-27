local M = {}

---@class MarkFlowBlock
---@field start_row integer 0-indexed start line
---@field end_row integer 0-indexed end line
---@field source string raw diagram or formula source
---@field display_mode "block"|"inline"
---@field provider? string

---@class MarkFlowProvider
---@field name string
---@field detect fun(bufnr: integer, lines: string[]): MarkFlowBlock[]
---@field fingerprint fun(opts: table): string
---@field render_async fun(block: MarkFlowBlock, out_png: string, opts: table, cb: fun(ok: boolean, err?: string))
---@field health fun(): { ok: boolean, message: string }

---@type MarkFlowProvider[]
local registry = {}
local initialized = false

---@param provider MarkFlowProvider
function M.register(provider)
  for i, p in ipairs(registry) do
    if p.name == provider.name then
      registry[i] = provider
      return
    end
  end
  table.insert(registry, provider)
end

function M.ensure_defaults()
  if initialized then
    return
  end
  initialized = true
  M.register(require("markflow.providers.mermaid"))
  M.register(require("markflow.providers.math"))
end

---@return MarkFlowProvider[]
function M.list()
  M.ensure_defaults()
  return registry
end

return M
