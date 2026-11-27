---Publication-grade LaTeX Math provider using `mathjax-full` + `@resvg/resvg-js` (Node.js).
---Renders authentic TeX/Computer Modern equations directly into in-memory PNG bytes (~30ms)
---with ZERO PNG files created on disk.
local uv = vim.uv or vim.loop
local code_mod = require("markflow.markdown.code")

local M = {}

M.name = "math"

-- In-memory LRU cache: hash -> { width, height, png_b64 }
M.mem_cache = {}
M.inflight = {}

---@return string
function M.local_install_dir()
  return vim.fn.stdpath("data") .. "/markflow-math"
end

---@return string
function M.script_path()
  local src = debug.getinfo(1, "S").source:sub(2)
  local root = vim.fn.fnamemodify(src, ":h:h:h:h")
  return root .. "/scripts/render_math.mjs"
end

---@return boolean
function M.is_available()
  if vim.fn.executable("node") ~= 1 then
    return false
  end
  local dir = M.local_install_dir()
  local has_mj = uv.fs_stat(dir .. "/node_modules/mathjax-full") ~= nil
  local has_resvg = uv.fs_stat(dir .. "/node_modules/@resvg/resvg-js") ~= nil
  return has_mj and has_resvg
end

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
  local display = opts.display ~= false
  return table.concat({
    display and "block" or "inline",
    tostring(opts.color or "#E6EDF3"),
    tostring(opts.font_px or (display and 26 or 22)),
    tostring(opts.scale or 2.2),
  }, ";")
end

---@param source string
---@param opts table
---@return string
function M.cache_key(source, opts)
  return vim.fn.sha256("math|" .. M.fingerprint(opts or {}) .. "|" .. source)
end

---Render a LaTeX expression asynchronously into an in-memory PNG `{ width, height, png_b64 }`.
---@param source string
---@param opts table
---@param cb fun(ok: boolean, data?: { width: integer, height: integer, png_b64: string }, err?: string)
function M.render_mem_async(source, opts, cb)
  opts = opts or {}
  local key = M.cache_key(source, opts)
  if M.mem_cache[key] then
    cb(true, M.mem_cache[key])
    return
  end

  if not M.is_available() then
    cb(false, nil, "math engine not installed (run :MarkFlowInstallMath)")
    return
  end

  if M.inflight[key] then
    table.insert(M.inflight[key], cb)
    return
  end
  M.inflight[key] = { cb }

  local function finish(ok, data, err)
    local cbs = M.inflight[key]
    M.inflight[key] = nil
    if ok and data then
      M.mem_cache[key] = data
    end
    for _, fn in ipairs(cbs or {}) do
      pcall(fn, ok, data, err)
    end
  end

  local display = opts.display ~= false
  vim.system(
    { "node", M.script_path() },
    {
      stdin = source,
      text = true,
      env = {
        MARKFLOW_MATH_DIR = M.local_install_dir(),
        MARKFLOW_MATH_DISPLAY = display and "1" or "0",
        MARKFLOW_MATH_COLOR = opts.color or "#E6EDF3",
        MARKFLOW_MATH_FONT_PX = tostring(opts.font_px or (display and 26 or 22)),
        MARKFLOW_MATH_SCALE = tostring(opts.scale or 2.2),
      },
    },
    function(res)
      vim.schedule(function()
        if res.code ~= 0 then
          finish(false, nil, vim.trim(res.stderr or ("exit " .. tostring(res.code))))
          return
        end
        local ok_json, parsed = pcall(vim.json.decode, res.stdout or "")
        if not ok_json or type(parsed) ~= "table" or not parsed.png_b64 then
          finish(false, nil, "invalid JSON from render_math.mjs")
          return
        end
        finish(true, parsed)
      end)
    end
  )
end

function M.health()
  if M.is_available() then
    return { ok = true, message = "mathjax-full + @resvg/resvg-js ready (" .. M.local_install_dir() .. ")" }
  end
  return {
    ok = false,
    message = "math engine not installed. Run :MarkFlowInstallMath for TeX-grade inline math rendering",
  }
end

---Install mathjax-full and @resvg/resvg-js locally into stdpath("data")/markflow-math.
function M.install()
  if vim.fn.executable("npm") ~= 1 then
    vim.notify("MarkFlowInstallMath: `npm` is required.", vim.log.levels.ERROR)
    return
  end
  local dir = M.local_install_dir()
  vim.fn.mkdir(dir, "p")
  vim.notify("MarkFlow: Installing mathjax-full + @resvg/resvg-js into " .. dir .. " ...", vim.log.levels.INFO)

  vim.system(
    { "npm", "install", "--prefix", dir, "mathjax-full", "@resvg/resvg-js" },
    { text = true },
    function(res)
      vim.schedule(function()
        if res.code == 0 then
          vim.notify("MarkFlow: TeX math engine installed! Refreshing equations...", vim.log.levels.INFO)
          pcall(function()
            require("markflow").refresh()
          end)
        else
          vim.notify(
            "MarkFlowInstallMath failed: " .. vim.trim(res.stderr or res.stdout or ("exit " .. res.code)),
            vim.log.levels.ERROR
          )
        end
      end)
    end
  )
end

return M
