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

  it("renders sequenceDiagram with wrapped labels, dashed white loop walls, and double-bordered notes", function()
    local src = [[
sequenceDiagram
    participant C as Client
    participant S as API Server
    Note over C,S: Session handshake starts here
    C->>S: POST /api/v1/auth/login with long credentials payload
    loop Retry up to 3 times
        S->>S: Verify JWT token
        S-->>C: 200 OK
    end
]]
    local res = unicode.render_rich(src, 90)
    local joined = table.concat(res.lines, "\n")
    -- Long message is wrapped across multiple lines without stretching overly wide
    local max_line_w = 0
    for _, l in ipairs(res.lines) do
      max_line_w = math.max(max_line_w, vim.fn.strdisplaywidth(l))
    end
    assert_true(max_line_w <= 95, "sequence diagram should stay compact instead of stretching")
    -- Dashed loop frame with vertical ┆ walls
    assert_true(joined:find("╭┄ [loop]", 1, true) ~= nil)
    assert_true(joined:find("┆", 1, true) ~= nil)
    assert_true(joined:find("╰┄", 1, true) ~= nil)
    -- Distinct double-bordered Note with ✎ icon
    assert_true(joined:find("╔═", 1, true) ~= nil)
    assert_true(joined:find("✎", 1, true) ~= nil)
    assert_true(joined:find("╚═", 1, true) ~= nil)
    -- White area box spans & secondary note spans present
    local has_white_area, has_note_sec = false, false
    for _, sp in ipairs(res.spans) do
      if sp.hl == "MarkFlowDiagramInnerArrow" then
        has_white_area = true
      elseif sp.hl == "MarkFlowDiagramSecondary" then
        has_note_sec = true
      end
    end
    assert_true(has_white_area, "expected white MarkFlowDiagramInnerArrow spans for loop area")
    assert_true(has_note_sec, "expected MarkFlowDiagramSecondary spans for note box")
  end)

  it("honors <br> and <br/> line breaks in sequenceDiagram messages, notes, and participants", function()
    local src = [[
sequenceDiagram
    participant C as Web<br/>Client
    participant S as API<br>Server
    Note over C,S: Line A<br>Line B
    C->>S: First line<br/>Second line
]]
    local out = unicode.render(src, 100)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("<br", 1, true) == nil, "raw <br> tags should be converted to newlines")
    assert_true(joined:find("First line", 1, true) ~= nil)
    assert_true(joined:find("Second line", 1, true) ~= nil)
    assert_true(joined:find("Line A", 1, true) ~= nil)
    assert_true(joined:find("Line B", 1, true) ~= nil)
    assert_true(joined:find("Web", 1, true) ~= nil and joined:find("Client", 1, true) ~= nil)
  end)

  it("keeps main operational spine vertical and branches side/false path to the right for ID{...}", function()
    local src = [[
flowchart TD
    A["Start"] --> B{Is valid?}
    B -->|true| C["Continue Main"]
    B -->|false| D["Return 400"]
    C --> E["Done"]
]]
    local out = unicode.render(src, 100)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("╱", 1, true) ~= nil)
    assert_true(joined:find("╲", 1, true) ~= nil)
    assert_true(joined:find("‹", 1, true) ~= nil)
    assert_true(joined:find("›", 1, true) ~= nil)
    -- Side branch arrow (`── false ──▶`) appears on the same band as decision node, keeping main flow vertical
    assert_true(joined:find("false ──▶", 1, true) ~= nil, "expected right side-branch arrow for false")
    assert_true(joined:find("true", 1, true) ~= nil)
    assert_true(joined:find("Continue Main", 1, true) ~= nil and joined:find("Return 400", 1, true) ~= nil)
    assert_true(joined:find("Done", 1, true) ~= nil)
  end)

  it("renders multi-branch DiffState{...} decision node without dropping or duplicating side targets", function()
    local src = [[
flowchart TD
    A["Load"] --> DiffState{Diff State?}
    DiffState -->|changed| C["Apply Update"]
    DiffState -->|new| D["Insert Record"]
    DiffState -->|unchanged| E["Skip"]
    C --> F["Finish"]
    D --> F
]]
    local out = unicode.render(src, 120)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("Diff State?", 1, true) ~= nil)
    assert_true(joined:find("Apply Update", 1, true) ~= nil)
    assert_true(joined:find("Insert Record", 1, true) ~= nil)
    assert_true(joined:find("Skip", 1, true) ~= nil)
    assert_true(joined:find("Finish", 1, true) ~= nil)
    -- Insert Record must appear only once (not duplicated onto main spine)
    local _, count = joined:gsub("Insert Record", "")
    assert_eq(count, 1)
  end)

  it("preserves & inside node labels and renders DiffStale{...} branches with shared CommitTx merge", function()
    local src = [[
flowchart TD
    ParseEnv[Đọc danh sách ProxyEndpoint] --> BeginTx[Mở Transaction PostgreSQL & Upsert env-proxy-provider]
    BeginTx --> DiffStale{Có route cũ bị gỡ khỏi Env?}
    DiffStale -->|Không| CommitTx[Commit Transaction & Ghi Structured Log]
    DiffStale -->|Có stale_route_ids| ReleaseLeases[Release toàn bộ active leases]
    ReleaseLeases --> CommitTx
]]
    local out = unicode.render(src, 140)
    local joined = table.concat(out, "\n")
    assert_true(joined:find("Mở Transaction PostgreSQL & Upsert env-proxy-provider", 1, true) ~= nil)
    assert_true(joined:find("Không ──▶", 1, true) ~= nil, "expected Không side branch on DiffStale")
    assert_true(joined:find("Có stale_route_ids", 1, true) ~= nil)
    assert_true(joined:find("Commit Transaction & Ghi Structured Log", 1, true) ~= nil)
  end)
end)
