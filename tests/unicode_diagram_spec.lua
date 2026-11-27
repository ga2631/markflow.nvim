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

  it("renders sequenceDiagram arrows cleanly", function()
    local src = [[
sequenceDiagram
    Client->>API: POST /login
    API-->>Client: 200 OK
]]
    local out = unicode.render(src, 120)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("──▶", 1, true) ~= nil)
    assert_true(joined:find("┄┄▶", 1, true) ~= nil)
  end)
end)
