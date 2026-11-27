local unicode = require("markflow.diagram.mermaid_unicode")

describe("diagram.mermaid_unicode (zero PNG)", function()
  it("renders flowchart TD with subgraphs and multiline <br/> labels", function()
    local src = [[
flowchart TD
    subgraph S1["1. Collect"]
        A["Crawler<br/>(tiktok.py)"]
        B["Parser"]
        A --> B
    end
    subgraph S2["2. Store"]
        C["Postgres"]
        B --> C
    end
]]
    local out = unicode.render(src, 120)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("╭─ 1. Collect", 1, true) ~= nil)
    assert_true(joined:find("Crawler", 1, true) ~= nil)
    assert_true(joined:find("(tiktok.py)", 1, true) ~= nil)
    assert_true(joined:find("▼", 1, true) ~= nil)
    assert_true(joined:find("╭─ 2. Store", 1, true) ~= nil)
  end)

  it("renders independent subgraphs side-by-side when width allows", function()
    local src = [[
flowchart TD
    subgraph BEFORE["BEFORE"]
        B1["Old Step"]
    end
    subgraph AFTER["AFTER"]
        A1["New Step"]
    end
]]
    local out = unicode.render(src, 120)
    -- Both titles should appear on the same top line
    assert_true(out[1]:find("BEFORE", 1, true) ~= nil and out[1]:find("AFTER", 1, true) ~= nil)
  end)

  it("renders stateDiagram-v2 with connected arrows, back-edges and self-loops", function()
    local src = [[
stateDiagram-v2
    [*] --> fresh: First observation
    fresh --> rising: Score >= 50
    rising --> fresh: Reset
    fresh --> archive: Low score
    archive --> archive: Keep forever
]]
    local out = unicode.render(src, 120)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("START", 1, true) ~= nil)
    assert_true(joined:find("fresh", 1, true) ~= nil)
    assert_true(joined:find("▼", 1, true) ~= nil)
    assert_true(joined:find("▲", 1, true) ~= nil)
    assert_true(joined:find("◀", 1, true) ~= nil)
    assert_true(joined:find("↻", 1, true) ~= nil)
  end)

  it("places flowchart arrow labels on their own line between two vertical stems", function()
    local src = [[
flowchart TD
    A["Request"] -->|validate| B["Response"]
]]
    local out = unicode.render(src, 120)
    local label_idx = nil
    for i, l in ipairs(out) do
      if vim.trim(l) == "validate" then
        label_idx = i
        break
      end
    end
    assert_true(label_idx ~= nil, "expected label on its own line")
    assert_eq(vim.trim(out[label_idx - 1]), "│")
    assert_eq(vim.trim(out[label_idx + 1]), "│")
    assert_eq(vim.trim(out[label_idx + 2]), "▼")
  end)

  it("tags intra-subgraph arrows as white and inter-subgraph arrows as secondary", function()
    local src = [[
flowchart TD
    subgraph S1["Phase 1"]
        A["Step A"] --> B["Step B"]
    end
    subgraph S2["Phase 2"]
        C["Step C"]
    end
    B --> C
]]
    local res = unicode.render_rich(src, 120)
    local has_inner, has_secondary = false, false
    for _, sp in ipairs(res.spans) do
      if sp.hl == "MarkFlowDiagramInnerArrow" then
        has_inner = true
      elseif sp.hl == "MarkFlowDiagramSecondary" then
        has_secondary = true
      end
    end
    assert_true(has_inner, "expected MarkFlowDiagramInnerArrow span inside subgraph")
    assert_true(has_secondary, "expected MarkFlowDiagramSecondary span between subgraphs")
  end)

  it("renders sequenceDiagram with participant boxes, lifelines, arrows, self-calls, and alt blocks", function()
    local src = [[
sequenceDiagram
    participant C as Client
    participant S as API Server
    C->>S: POST /login
    S->>S: Verify JWT
    alt Valid
        S-->>C: 200 OK
    else Invalid
        S-->>C: 401 Unauthorized
    end
]]
    local out = unicode.render(src, 120)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("Client", 1, true) ~= nil)
    assert_true(joined:find("API Server", 1, true) ~= nil)
    assert_true(joined:find("▶", 1, true) ~= nil)
    assert_true(joined:find("◀", 1, true) ~= nil)
    assert_true(joined:find("POST /login", 1, true) ~= nil)
    assert_true(joined:find("Verify JWT", 1, true) ~= nil)
    assert_true(joined:find("[alt] Valid", 1, true) ~= nil)
    assert_true(joined:find("[else] Invalid", 1, true) ~= nil)
  end)
end)
