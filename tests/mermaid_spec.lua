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
end)
