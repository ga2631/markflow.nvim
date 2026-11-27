---Extensible Math / LaTeX provider skeleton.
---Implement `render_async` (e.g., via `typst` or `latex` + `dvisvgm`/`pdftoppm`) and enable
---`providers.math.enabled = true` in setup() to render `$$...$$` display equations inline
---using the shared Kitty Graphics + SHA-256 Cache + PNG IHDR pipeline.
local code_mod = require("markflow.markdown.code")

local M = {}

M.name = "math"

---Detect `$$ ... $$` display math blocks outside fenced code blocks.
---@param _bufnr integer
---@param lines string[]
---@return MarkFlowBlock[]
function M.detect(_bufnr, lines)
  local _, code_rows = code_mod.scan_blocks(lines)
  local blocks = {}
  local start_row = nil
  local acc = {}

  for idx, line in ipairs(lines) do
    local row = idx - 1
    if not code_rows[row] then
      local trimmed = vim.trim(line)
      if not start_row then
        local single = trimmed:match("^%$%$(.+)%$%$$")
        if single and vim.trim(single) ~= "" then
          table.insert(blocks, {
            start_row = row,
            end_row = row,
            source = vim.trim(single),
            display_mode = "block",
          })
        elseif trimmed == "$$" then
          start_row = row
          acc = {}
        end
      else
        if trimmed == "$$" then
          local src = vim.trim(table.concat(acc, "\n"))
          if src ~= "" then
            table.insert(blocks, {
              start_row = start_row,
              end_row = row,
              source = src,
              display_mode = "block",
            })
          end
          start_row = nil
          acc = {}
        else
          table.insert(acc, line)
        end
      end
    end
  end

  return blocks
end

---@param opts table
---@return string
function M.fingerprint(opts)
  return table.concat({
    tostring(opts.theme or "dark"),
    tostring(opts.scale or 2),
  }, ";")
end

---@param _block MarkFlowBlock
---@param _out_png string
---@param _opts table
---@param cb fun(ok: boolean, err?: string)
function M.render_async(_block, _out_png, _opts, cb)
  cb(false, "math provider backend not configured yet (stub ready for typst/latex)")
end

function M.health()
  return { ok = true, message = "skeleton ready (enable after configuring LaTeX/Typst backend)" }
end

return M
