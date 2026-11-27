local latex = require("markflow.diagram.latex_unicode")
local markflow = require("markflow")
local engine = require("markflow.engine")
local state = require("markflow.state")

describe("LaTeX / Math Unicode renderer", function()
  it("renders the user's trend_score_v2 display equation with 2D stacked sums and hat accents", function()
    local expr = [[S_{\text{total}} = S_{\text{intrinsic}} + S_{\text{cohort}} = \sum_{i=1}^{4} w_i \cdot \hat{v}_i + \sum_{j=1}^{2} w_j \cdot \hat{v}_j \cdot B_j]]
    local lines = latex.render_block(expr)
    local joined = table.concat(lines, "\n")
    assert_eq(#lines, 3, "expected 3-row 2D block for stacked summation limits")
    assert_true(joined:find("∑", 1, true) ~= nil)
    assert_true(joined:find("i=1", 1, true) ~= nil and joined:find("4", 1, true) ~= nil)
    assert_true(joined:find("j=1", 1, true) ~= nil and joined:find("2", 1, true) ~= nil)
    assert_true(joined:find("wᵢ · v\204\130ᵢ", 1, true) ~= nil)
    assert_true(joined:find("Bⱼ", 1, true) ~= nil)
    assert_true(joined:find("Sₜₒₜₐₗ", 1, true) ~= nil)
  end)

  it("renders 2D stacked fractions cleanly in display math", function()
    local expr = [[B = \min\left(1.0, \frac{\text{uniqExact}(\text{creator\_id})}{\text{count}(\text{content\_id})}\right)]]
    local lines = latex.render_block(expr)
    local joined = table.concat(lines, "\n")
    assert_eq(#lines, 3)
    assert_true(joined:find("uniqExact(creator_id)", 1, true) ~= nil)
    assert_true(joined:find("───", 1, true) ~= nil)
    assert_true(joined:find("count(content_id)", 1, true) ~= nil)
  end)

  it("renders inline math ($...$) with Greek letters, relations, and operators", function()
    assert_eq(latex.render_inline([=[C \in [0.0, 1.0]]=]), "C ∈ [0.0, 1.0]")
    assert_eq(latex.render_inline([[\text{score} \ge 55.0]]), "score ≥ 55.0")
    assert_eq(latex.render_inline([[\alpha^2 + \beta^2 = \gamma^2]]), "α² + β² = γ²")
  end)

  it("applies inline and display math extmarks in Markdown buffer with anti_conceal", function()
    markflow.setup({ graphics = { enabled = false } })
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].filetype = "markdown"
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "Intro line",
      "Inline math $x^2 + y^2 = z^2$ and `code $not_math$`",
      "$$S_{\\text{total}} = \\sum_{i=1}^{4} w_i$$",
    })
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_win_set_cursor(0, { 1, 0 }) -- cursor on row 0

    engine.render(buf, false)
    local marks = vim.api.nvim_buf_get_extmarks(buf, state.ns_text, 0, -1, { details = true })
    local found_inline, found_block = false, false
    for _, m in ipairs(marks) do
      local d = m[4]
      if d and d.virt_text then
        for _, vt in ipairs(d.virt_text) do
          if vt[2] == "MarkFlowMathInline" and vt[1]:find("x²", 1, true) then
            found_inline = true
          elseif vt[2] == "MarkFlowMathBlock" then
            found_block = true
          end
        end
      end
    end
    assert_true(found_inline, "expected inline math extmark")
    assert_true(found_block, "expected display math extmark")

    vim.api.nvim_buf_delete(buf, { force = true })
  end)
end)
