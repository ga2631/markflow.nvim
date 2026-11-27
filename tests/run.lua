local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
local test_dir = root .. "/tests"

local passed, failed = 0, 0
local failures = {}

_G.describe = function(suite, fn)
  local prev_suite = _G.__current_suite
  _G.__current_suite = prev_suite and (prev_suite .. " > " .. suite) or suite
  fn()
  _G.__current_suite = prev_suite
end

_G.it = function(name, fn)
  local label = (_G.__current_suite or "") .. " :: " .. name
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    io.stdout:write("  PASS  " .. label .. "\n")
  else
    failed = failed + 1
    table.insert(failures, { label = label, err = tostring(err) })
    io.stdout:write("  FAIL  " .. label .. "\n    " .. tostring(err) .. "\n")
  end
end

_G.assert_eq = function(actual, expected, msg)
  if not vim.deep_equal(actual, expected) then
    error(
      string.format(
        "%s\nexpected: %s\nactual:   %s",
        msg or "assert_eq failed",
        vim.inspect(expected),
        vim.inspect(actual)
      ),
      2
    )
  end
end

_G.assert_true = function(val, msg)
  if not val then
    error(msg or "expected truthy value", 2)
  end
end

local target = vim.env.MARKFLOW_TEST_FILE
local files = {}
if target and target ~= "" then
  table.insert(files, target)
else
  files = vim.fn.glob(test_dir .. "/*_spec.lua", false, true)
  table.sort(files)
end

for _, file in ipairs(files) do
  io.stdout:write("\nRunning " .. vim.fn.fnamemodify(file, ":t") .. "\n")
  dofile(file)
end

io.stdout:write(string.format("\nSummary: %d passed, %d failed\n", passed, failed))
if failed > 0 then
  vim.cmd("cquit 1")
else
  vim.cmd("qall!")
end
