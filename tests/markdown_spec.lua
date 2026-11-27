local markflow = require("markflow")
local state = require("markflow.state")
local engine = require("markflow.engine")
local toc_in_file = require("markflow.toc.in_file")
local toc_sidebar = require("markflow.toc.sidebar")

describe("markdown renderer & ToC", function()
  markflow.setup({ graphics = { enabled = false } })

  it("renders headings, tables, code blocks, callouts, checkboxes, bullets and respects anti_conceal", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].filetype = "markdown"
    local sample = {
      "# Title H1",
      "## Section H2",
      "",
      "| Name | Value |",
      "| --- | --- |",
      "| Alpha | 100 |",
      "",
      "```lua",
      "local x = 1",
      "```",
      "",
      "> [!NOTE]",
      "> Important detail with `inline_code`",
      "",
      "- [ ] Todo item",
      "- [x] Done item",
      "- Bullet 1",
      "  - Nested bullet",
    }
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, sample)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_win_set_cursor(0, { 3, 0 }) -- blank line so nothing is anti-concealed

    engine.render(buf, false)
    local marks = vim.api.nvim_buf_get_extmarks(buf, state.ns_text, 0, -1, { details = true })
    assert_true(#marks > 10, "expected extmarks for headings, table, code, callout, list")

    -- Move cursor to H1 (row 0) and verify anti_conceal skips the heading icon conceal
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    engine.render(buf, false)
    local h1_marks = vim.api.nvim_buf_get_extmarks(buf, state.ns_text, { 0, 0 }, { 0, -1 }, { details = true })
    local has_conceal = false
    for _, m in ipairs(h1_marks) do
      if m[4] and m[4].conceal ~= nil then
        has_conceal = true
      end
    end
    assert_eq(has_conceal, false, "cursor row should not be concealed when anti_conceal is enabled")

    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  it("extracts headings ignoring fenced code blocks and generates in-file ToC", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "# Main Guide",
      "## Getting Started",
      "```bash",
      "# Not a heading",
      "```",
      "### Install",
    })

    local headings = toc_sidebar.extract_headings(buf)
    assert_eq(#headings, 3)
    assert_eq(headings[1].text, "Main Guide")
    assert_eq(headings[2].text, "Getting Started")
    assert_eq(headings[3].text, "Install")

    local toc = toc_in_file.generate_lines(buf)
    assert_eq(toc[1], "<!-- markflow-toc-start -->")
    assert_eq(toc[2], "- [Main Guide](#main-guide)")
    assert_eq(toc[3], "  - [Getting Started](#getting-started)")
    assert_eq(toc[4], "    - [Install](#install)")
    assert_eq(toc[5], "<!-- markflow-toc-end -->")

    vim.api.nvim_buf_delete(buf, { force = true })
  end)
end)
