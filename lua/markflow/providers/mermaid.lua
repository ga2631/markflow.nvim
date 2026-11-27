local uv = vim.uv or vim.loop
local code_mod = require("markflow.markdown.code")

local M = {}

M.name = "mermaid"

---@return string
function M.local_install_dir()
  return vim.fn.stdpath("data") .. "/markflow"
end

---@param opts? table
---@return string|nil
function M.resolve_cmd(opts)
  opts = opts or {}
  if opts.cmd and opts.cmd ~= "" then
    if vim.fn.executable(opts.cmd) == 1 then
      return opts.cmd
    end
    return nil
  end

  if vim.fn.executable("mmdc") == 1 then
    return "mmdc"
  end

  local local_bin = M.local_install_dir() .. "/node_modules/.bin/mmdc"
  if vim.fn.executable(local_bin) == 1 then
    return local_bin
  end

  return nil
end

---Detect ```mermaid fenced code blocks.
---@param _bufnr integer
---@param lines string[]
---@return MarkFlowBlock[]
function M.detect(_bufnr, lines)
  local code_blocks = code_mod.scan_blocks(lines)
  local out = {}

  for _, blk in ipairs(code_blocks) do
    if blk.lang:lower() == "mermaid" and blk.end_row > blk.start_row + 1 then
      local body = {}
      for row = blk.start_row + 1, blk.end_row - 1 do
        table.insert(body, lines[row + 1] or "")
      end
      local source = vim.trim(table.concat(body, "\n"))
      if source ~= "" then
        table.insert(out, {
          start_row = blk.start_row,
          end_row = blk.end_row,
          source = source,
          display_mode = "block",
        })
      end
    end
  end

  return out
end

---@param opts table
---@return string
function M.fingerprint(opts)
  return table.concat({
    tostring(opts.theme or "dark"),
    tostring(opts.background or "transparent"),
    tostring(opts.scale or 2),
    tostring(opts.width or 1400),
    tostring(opts.font_size or "18px"),
    tostring(opts.padding or 8),
    table.concat(opts.extra_args or {}, ","),
  }, ";")
end

---Render a Mermaid diagram asynchronously to a PNG file via mmdc.
---@param block MarkFlowBlock
---@param out_png string
---@param opts table
---@param cb fun(ok: boolean, err?: string)
function M.render_async(block, out_png, opts, cb)
  local cmd = M.resolve_cmd(opts)
  if not cmd then
    cb(false, "mmdc not found (run :MarkFlowInstall)")
    return
  end

  local tmp_in = vim.fn.tempname() .. ".mmd"
  local tmp_cfg = vim.fn.tempname() .. ".json"
  local tmp_out = out_png .. ".tmp.png"

  local fd, open_err = uv.fs_open(tmp_in, "w", 384)
  if not fd then
    cb(false, "failed to create temp mermaid file: " .. tostring(open_err))
    return
  end
  uv.fs_write(fd, block.source, -1)
  uv.fs_close(fd)

  local pad = opts.padding or 8
  local mermaid_cfg = vim.json.encode({
    theme = opts.theme or "dark",
    themeVariables = {
      fontSize = opts.font_size or "18px",
      fontFamily = "sans-serif",
    },
    flowchart = {
      useMaxWidth = true,
      htmlLabels = true,
      padding = pad,
      nodeSpacing = 28,
      rankSpacing = 32,
    },
    sequence = {
      useMaxWidth = true,
    },
    state = {
      padding = pad,
    },
  })
  local cfd = uv.fs_open(tmp_cfg, "w", 384)
  if cfd then
    uv.fs_write(cfd, mermaid_cfg, -1)
    uv.fs_close(cfd)
  end

  local args = {
    cmd,
    "-i",
    tmp_in,
    "-o",
    tmp_out,
    "-t",
    opts.theme or "dark",
    "-b",
    opts.background or "transparent",
    "-s",
    tostring(opts.scale or 2),
    "-w",
    tostring(opts.width or 1400),
    "-c",
    tmp_cfg,
  }
  for _, extra in ipairs(opts.extra_args or {}) do
    table.insert(args, extra)
  end

  vim.system(args, { text = true }, function(res)
    pcall(uv.fs_unlink, tmp_in)
    pcall(uv.fs_unlink, tmp_cfg)
    if res.code ~= 0 then
      pcall(uv.fs_unlink, tmp_out)
      local msg = vim.trim((res.stderr or res.stdout or ""):gsub("\n+", " "))
      if #msg > 140 then
        msg = msg:sub(1, 140) .. "..."
      end
      cb(false, msg ~= "" and msg or ("mmdc exited with code " .. tostring(res.code)))
      return
    end

    local ok_mv, mv_err = uv.fs_rename(tmp_out, out_png)
    if not ok_mv then
      pcall(uv.fs_unlink, tmp_out)
      cb(false, "failed to save PNG: " .. tostring(mv_err))
      return
    end

    cb(true)
  end)
end

function M.health()
  local cmd = M.resolve_cmd()
  if cmd then
    return { ok = true, message = "mmdc available at " .. cmd }
  end
  return {
    ok = false,
    message = "mmdc not found. Run :MarkFlowInstall or `npm install -g @mermaid-js/mermaid-cli`",
  }
end

---Install @mermaid-js/mermaid-cli into stdpath("data")/markflow.
function M.install()
  if vim.fn.executable("npm") ~= 1 then
    vim.notify("MarkFlowInstall: `npm` is required to install @mermaid-js/mermaid-cli.", vim.log.levels.ERROR)
    return
  end

  local dir = M.local_install_dir()
  vim.fn.mkdir(dir, "p")
  vim.notify("MarkFlow: Installing @mermaid-js/mermaid-cli into " .. dir .. " ...", vim.log.levels.INFO)

  vim.system(
    { "npm", "install", "--prefix", dir, "@mermaid-js/mermaid-cli" },
    { text = true },
    function(res)
      vim.schedule(function()
        if res.code == 0 then
          vim.notify("MarkFlow: @mermaid-js/mermaid-cli installed successfully! Refreshing diagrams...", vim.log.levels.INFO)
          pcall(function()
            require("markflow").refresh()
          end)
        else
          vim.notify(
            "MarkFlowInstall failed: " .. vim.trim(res.stderr or res.stdout or ("exit " .. res.code)),
            vim.log.levels.ERROR
          )
        end
      end)
    end
  )
end

return M
