local mermaid = require("markflow.providers.mermaid")
local math_provider = require("markflow.providers.math")
local providers = require("markflow.providers")

describe("providers (mermaid + extensible math)", function()
  it("detects mermaid fenced blocks and ignores non-mermaid fences", function()
    local lines = {
      "# Diagram",
      "```lua",
      "print('hi')",
      "```",
      "```mermaid",
      "flowchart LR",
      "  A[Start] --> B[End]",
      "```",
    }
    local blocks = mermaid.detect(0, lines)
    assert_eq(#blocks, 1)
    assert_eq(blocks[1].start_row, 4)
    assert_eq(blocks[1].end_row, 7)
    assert_true(blocks[1].source:find("flowchart LR", 1, true) ~= nil)
  end)

  it("detects display math $$...$$ blocks while ignoring code fences", function()
    local lines = {
      "$$",
      "E = mc^2",
      "$$",
      "```tex",
      "$$ignored$$",
      "```",
      "$$a^2 + b^2 = c^2$$",
    }
    local blocks = math_provider.detect(0, lines)
    assert_eq(#blocks, 2)
    assert_eq(blocks[1].source, "E = mc^2")
    assert_eq(blocks[2].source, "a^2 + b^2 = c^2")
  end)

  it("registers default and custom providers cleanly", function()
    local list = providers.list()
    local names = {}
    for _, p in ipairs(list) do
      names[p.name] = true
    end
    assert_true(names["mermaid"])
    assert_true(names["math"])
  end)

  it("drains queued jobs on main loop without fast-event vim.fn errors", function()
    local uv = vim.uv or vim.loop
    local config = require("markflow.config")
    local manager = require("markflow.graphics.manager")
    local terminal = require("markflow.graphics.terminal")

    local orig_detect = terminal.detect
    terminal.detect = function()
      return { name = "ghostty", kitty_graphics = true, tmux = false }
    end

    local tmp_cache = vim.fn.tempname() .. "_mf_queue_test"
    config.setup({
      graphics = { enabled = true, inline = true, cache_dir = tmp_cache, max_concurrent_jobs = 1 },
      providers = { mock_fast = { enabled = true } },
    })

    local completed = 0
    local callback_err = nil
    local mock_provider = {
      name = "mock_fast",
      detect = function()
        return {
          { start_row = 0, end_row = 1, source = "A", display_mode = "block" },
          { start_row = 2, end_row = 3, source = "B", display_mode = "block" },
          { start_row = 4, end_row = 5, source = "C", display_mode = "block" },
        }
      end,
      fingerprint = function()
        return "v1"
      end,
      render_async = function(_block, _out_png, _opts, cb)
        -- Must be safe to call vim.fn.* even when started from queue drain
        local ok, err = pcall(vim.fn.tempname)
        if not ok then
          callback_err = err
        end
        local timer = uv.new_timer()
        timer:start(10, 0, function()
          timer:stop()
          timer:close()
          completed = completed + 1
          cb(false, "mock done")
        end)
      end,
    }

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "1", "2", "3", "4", "5", "6" })
    manager.render_buffer(buf, 0, { mock_provider }, { "1", "2", "3", "4", "5", "6" }, 0)

    local ok_wait = vim.wait(2000, function()
      return completed == 3
    end, 20)

    terminal.detect = orig_detect
    vim.api.nvim_buf_delete(buf, { force = true })

    assert_true(ok_wait, "all 3 queued jobs should finish")
    assert_eq(callback_err, nil, "queued job must not hit E5560 fast-event error")
  end)

  it("toggles between diagram preview and raw code on cursor enter/leave", function()
    local config = require("markflow.config")
    local state = require("markflow.state")
    local manager = require("markflow.graphics.manager")

    config.setup({
      providers = {
        mermaid = { enabled = true, conceal_source = true, hide_on_cursor = true },
      },
    })

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "intro",
      "```mermaid",
      "flowchart TD",
      "  A --> B",
      "```",
      "outro",
    })

    local st = state.get_buf(buf)
    local vl = { { { "  " }, { "X", "Normal" } } }
    st.placements["mermaid:1"] = {
      image_id = 100,
      hash = "abc",
      virt_lines = vl,
      anchor_row = 1,
      start_row = 1,
      end_row = 4,
      visible = true,
      concealed = true,
    }

    -- Cursor enters mermaid block (row 1) -> hide diagram, reveal raw code
    manager.update_cursor(buf, 1)
    assert_eq(st.placements["mermaid:1"].visible, false)
    assert_eq(st.placements["mermaid:1"].concealed, false)

    -- Cursor leaves mermaid block (row 0) -> show diagram, conceal raw code
    manager.update_cursor(buf, 0)
    assert_eq(st.placements["mermaid:1"].visible, true)
    assert_eq(st.placements["mermaid:1"].concealed, true)
    assert_true(st.placements["mermaid:1"].extmark_ids and #st.placements["mermaid:1"].extmark_ids > 0)

    vim.api.nvim_buf_delete(buf, { force = true })
    state.clear_buf(buf)
  end)
end)
