local uv = vim.uv or vim.loop
local config = require("markflow.config")

local M = {}

---@type table<string, fun(ok: boolean, path?: string, err?: string)[]>
M.inflight = {}

---@param provider_name string
---@return string
function M.provider_dir(provider_name)
  local dir = config.get().graphics.cache_dir .. "/" .. provider_name
  vim.fn.mkdir(dir, "p")
  return dir
end

---Compute deterministic SHA-256 hash key for a diagram/formula block.
---@param provider_name string
---@param fingerprint string
---@param source string
---@return string
function M.hash(provider_name, fingerprint, source)
  return vim.fn.sha256(provider_name .. "|" .. fingerprint .. "|" .. source)
end

---@param provider_name string
---@param hash_key string
---@return string
function M.path_for(provider_name, hash_key)
  return M.provider_dir(provider_name) .. "/" .. hash_key .. ".png"
end

---@param path string
---@return boolean
function M.exists(path)
  local st = uv.fs_stat(path)
  return st ~= nil and st.type == "file" and (st.size or 0) > 0
end

---Remove a single corrupted or stale cache file.
---@param path string
function M.invalidate(path)
  pcall(uv.fs_unlink, path)
end

---Deduplicate concurrent render requests for the same hash key.
---Returns true if this caller owns starting the job; false if attached to an existing job.
---@param key string
---@param cb fun(ok: boolean, path?: string, err?: string)
---@return boolean is_owner
function M.acquire_job(key, cb)
  if M.inflight[key] then
    table.insert(M.inflight[key], cb)
    return false
  end
  M.inflight[key] = { cb }
  return true
end

---@param key string
---@param ok boolean
---@param path? string
---@param err? string
function M.finish_job(key, ok, path, err)
  local callbacks = M.inflight[key]
  M.inflight[key] = nil
  if not callbacks then
    return
  end
  for _, fn in ipairs(callbacks) do
    pcall(fn, ok, path, err)
  end
end

---Prune oldest cache files when count exceeds max_cache_files.
function M.prune()
  local gcfg = config.get().graphics
  local limit = gcfg.max_cache_files or 200
  local base = gcfg.cache_dir
  if not uv.fs_stat(base) then
    return 0
  end

  local files = vim.fn.glob(base .. "/**/*.png", false, true)
  if #files <= limit then
    return 0
  end

  local entries = {}
  for _, f in ipairs(files) do
    local st = uv.fs_stat(f)
    if st then
      table.insert(entries, { path = f, mtime = st.mtime and st.mtime.sec or 0 })
    end
  end

  table.sort(entries, function(a, b)
    return a.mtime < b.mtime
  end)

  local removed = 0
  local to_remove = #entries - limit
  for i = 1, to_remove do
    if pcall(uv.fs_unlink, entries[i].path) then
      removed = removed + 1
    end
  end
  return removed
end

---@return integer removed_count
function M.clear()
  local base = config.get().graphics.cache_dir
  if not uv.fs_stat(base) then
    return 0
  end
  local files = vim.fn.glob(base .. "/**/*.png", false, true)
  local removed = 0
  for _, f in ipairs(files) do
    if pcall(uv.fs_unlink, f) then
      removed = removed + 1
    end
  end
  return removed
end

---@return { dir: string, count: integer, bytes: integer }
function M.info()
  local base = config.get().graphics.cache_dir
  local count, bytes = 0, 0
  if uv.fs_stat(base) then
    local files = vim.fn.glob(base .. "/**/*.png", false, true)
    for _, f in ipairs(files) do
      local st = uv.fs_stat(f)
      if st and st.type == "file" then
        count = count + 1
        bytes = bytes + (st.size or 0)
      end
    end
  end
  return { dir = base, count = count, bytes = bytes }
end

return M
