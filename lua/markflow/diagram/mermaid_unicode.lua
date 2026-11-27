---Pure-Lua Mermaid -> Unicode Box-Drawing renderer (zero PNG, zero external CLI).
---Supports:
---  - flowchart / graph (TD, TB, LR, RL) with subgraphs, <br/> multiline labels,
---    chained arrows (A --> B --> C), fan-in/fan-out (A & B --> C), dashed arrows (-.->)
---  - stateDiagram / stateDiagram-v2 (states, transitions, labels, self-loops)
---  - sequenceDiagram (participants, lifelines, sync/async arrows)
local M = {}

local function disp_w(s)
  return vim.fn.strdisplaywidth(s or "")
end

local function pad_right(s, width)
  local pad = math.max(0, width - disp_w(s))
  return s .. string.rep(" ", pad)
end

local function center_str(s, width)
  local w = disp_w(s)
  if w >= width then
    return s
  end
  local left = math.floor((width - w) / 2)
  local right = width - w - left
  return string.rep(" ", left) .. s .. string.rep(" ", right)
end

local function clean_label(raw)
  if not raw then
    return {}
  end
  local s = vim.trim(raw)
  -- Strip surrounding quotes if present
  if (s:sub(1, 1) == '"' and s:sub(-1) == '"') or (s:sub(1, 1) == "'" and s:sub(-1) == "'") then
    s = s:sub(2, -2)
  end
  s = s:gsub("<[Bb][Rr]%s*/?>", "\n")
  local out = {}
  for line in (s .. "\n"):gmatch("([^\n]*)\n") do
    table.insert(out, vim.trim(line))
  end
  if #out == 0 then
    out = { s }
  end
  return out
end

---Draw a rounded Unicode box around multiline text.
---@param text_lines string[]
---@param min_inner? integer
---@return string[] lines, integer width
local function draw_box(text_lines, min_inner)
  local inner_w = min_inner or 12
  for _, l in ipairs(text_lines) do
    inner_w = math.max(inner_w, disp_w(l))
  end
  local top = "╭" .. string.rep("─", inner_w + 2) .. "╮"
  local bot = "╰" .. string.rep("─", inner_w + 2) .. "╯"
  local out = { top }
  for _, l in ipairs(text_lines) do
    table.insert(out, "│ " .. pad_right(l, inner_w) .. " │")
  end
  table.insert(out, bot)
  return out, inner_w + 4
end

---Draw an angled diamond/decision box for conditional (true/false) nodes `{...}`.
---@param text_lines string[]
---@param min_inner? integer
---@return string[] lines, integer width
local function draw_decision_box(text_lines, min_inner)
  local inner_w = min_inner or 12
  for _, l in ipairs(text_lines) do
    inner_w = math.max(inner_w, disp_w(l))
  end
  local top = " ╱" .. string.rep("─", inner_w) .. "╲ "
  local bot = " ╲" .. string.rep("─", inner_w) .. "╱ "
  local out = { top }
  if #text_lines == 1 then
    table.insert(out, "‹ " .. center_str(text_lines[1], inner_w) .. " ›")
  else
    local mid = math.ceil(#text_lines / 2)
    for i, l in ipairs(text_lines) do
      local left_w = (i <= mid) and "╱ " or "╲ "
      local right_w = (i <= mid) and " ╲" or " ╱"
      table.insert(out, left_w .. center_str(l, inner_w) .. right_w)
    end
  end
  table.insert(out, bot)
  return out, inner_w + 4
end

---Draw a titled outer frame around child lines (for subgraphs).
---@param title string
---@param child_lines string[]
---@return string[] lines, integer width
local function draw_frame(title, child_lines)
  local inner_w = math.max(disp_w(title) + 4, 24)
  for _, l in ipairs(child_lines) do
    inner_w = math.max(inner_w, disp_w(l))
  end
  local header_prefix = "╭─ " .. title .. " "
  local rem = math.max(1, inner_w + 4 - disp_w(header_prefix) - 1)
  local top = header_prefix .. string.rep("─", rem) .. "╮"
  local bot = "╰" .. string.rep("─", inner_w + 2) .. "╯"
  local out = { top }
  for _, l in ipairs(child_lines) do
    table.insert(out, "│ " .. pad_right(l, inner_w) .. " │")
  end
  table.insert(out, bot)
  return out, inner_w + 4
end

---Place two blocks side-by-side with a gap.
---@param left_lines string[]
---@param right_lines string[]
---@param gap? integer
---@return string[]
local function side_by_side(left_lines, right_lines, gap)
  gap = gap or 3
  local lw = 0
  for _, l in ipairs(left_lines) do
    lw = math.max(lw, disp_w(l))
  end
  local max_h = math.max(#left_lines, #right_lines)
  local out = {}
  local sep = string.rep(" ", gap)
  for i = 1, max_h do
    local l = left_lines[i] or ""
    local r = right_lines[i] or ""
    table.insert(out, pad_right(l, lw) .. sep .. r)
  end
  return out
end

---Parse a single node token like `ID["Text"]`, `ID(Text)`, `ID{Text}`, or bare `ID`.
---Determines shape by the first opening delimiter right after `ID` so nested brackets inside
---labels (e.g. `DiffState{Check [v1]}`) never misclassify the node shape.
---@param token string
---@return string|nil id, string[]|nil label_lines, string|nil shape
local function parse_node_token(token)
  local s = vim.trim(token)
  if s == "" then
    return nil, nil, nil
  end
  local id, delim, rest = s:match("^([%w_%-]+)%s*([%[%(%{])(.*)$")
  if id and delim then
    if delim == "{" then
      local inner = rest:match("^(.*)%}$")
      if inner then
        inner = inner:gsub("^%{(.*)%}$", "%1")
        return id, clean_label(inner), "decision"
      end
    elseif delim == "[" then
      local inner = rest:match("^(.*)%]$")
      if inner then
        inner = inner:gsub("^%[(.*)%]$", "%1")
        return id, clean_label(inner), "box"
      end
    elseif delim == "(" then
      local inner = rest:match("^%[(.*)%]%)$") or rest:match("^%((.*)%)%)$") or rest:match("^(.*)%)$")
      if inner then
        return id, clean_label(inner), "box"
      end
    end
  end
  -- Bare ID
  local bare = s:match("^([%w_%-]+)$")
  if bare then
    return bare, nil, nil
  end
  return nil, nil, nil
end

---Render flowchart / graph diagrams.
---Returns lines and optional highlight spans:
---  - Arrows with labels render as: `│` / `label` / `│` / `▼`
---  - When subgraphs exist: intra-subgraph arrows use `MarkFlowDiagramInnerArrow` (white),
---    inter-subgraph arrows use `MarkFlowDiagramSecondary` (secondary color).
---@param raw_lines string[]
---@param max_width integer
---@return string[] lines, table[] spans
local function render_flowchart(raw_lines, max_width)
  local nodes = {} -- id -> { id, lines, subgraph }
  local node_order = {}
  local subgraphs = {} -- list of { id, title, nodes = {} }
  local sub_map = {}
  local edges = {} -- { from, to, style, label }
  local cur_sub = nil

  local function ensure_node(id, label_lines, sub, shape)
    if not nodes[id] then
      nodes[id] = {
        id = id,
        lines = label_lines or { id },
        subgraph = sub,
        shape = shape or "box",
      }
      table.insert(node_order, id)
      if sub then
        table.insert(sub.nodes, id)
      end
    else
      if label_lines and #label_lines > 0 then
        nodes[id].lines = label_lines
      end
      if shape == "decision" then
        nodes[id].shape = "decision"
      end
      if sub and not nodes[id].subgraph then
        nodes[id].subgraph = sub
        table.insert(sub.nodes, id)
      end
    end
  end

  -- Split `A & B` only on top-level `&` outside brackets `[...]`, `(...)`, `{...}` and quotes `"..."`
  -- so labels like `BeginTx[Mở Transaction & Upsert]` are never broken!
  local function split_amp(segment)
    local raw_parts = {}
    local cur = {}
    local depth = 0
    local in_quote = false
    for i = 1, #segment do
      local ch = segment:sub(i, i)
      if ch == '"' then
        in_quote = not in_quote
        table.insert(cur, ch)
      elseif not in_quote then
        if ch == "[" or ch == "(" or ch == "{" then
          depth = depth + 1
          table.insert(cur, ch)
        elseif ch == "]" or ch == ")" or ch == "}" then
          depth = math.max(0, depth - 1)
          table.insert(cur, ch)
        elseif ch == "&" and depth == 0 then
          table.insert(raw_parts, table.concat(cur))
          cur = {}
        else
          table.insert(cur, ch)
        end
      else
        table.insert(cur, ch)
      end
    end
    table.insert(raw_parts, table.concat(cur))

    local ids = {}
    for _, part in ipairs(raw_parts) do
      local id, lbl, shape = parse_node_token(part)
      if id then
        ensure_node(id, lbl, cur_sub, shape)
        table.insert(ids, id)
      end
    end
    return ids
  end

  for idx = 2, #raw_lines do
    local line = vim.trim(raw_lines[idx])
    if line == "" or line:match("^%%%%") or line:match("^direction%s+") or line:match("^classDef%s+") or line:match("^style%s+") then
      -- skip comments/styling directives
    elseif line:match("^subgraph%s+") then
      local rest = line:gsub("^subgraph%s+", "")
      local sid, stitle = rest:match("^([%w_%-]+)%s*%[(.*)%]$")
      if not sid then
        sid = rest:match("^([%w_%-]+)") or ("sg_" .. tostring(#subgraphs + 1))
        stitle = rest
      end
      local title_str = table.concat(clean_label(stitle), " ")
      cur_sub = { id = sid, title = title_str, nodes = {} }
      table.insert(subgraphs, cur_sub)
      sub_map[sid] = cur_sub
    elseif line == "end" then
      cur_sub = nil
    else
      -- Check if line contains arrows (--> / -.-> / ==> / -- text --> / -. text .->)
      local has_arrow = line:find("%-%->") or line:find("%-%.%->") or line:find("==>") or line:find("%.%->")
      if has_arrow then
        -- Normalize inline label forms `-- text -->` and `-. text .->` to `-->|text|` / `-.->|text|`
        local norm = line:gsub("%s+%-%-%s+([^%-][^>]-)%s+%-%->", " -->| %1 |")
        norm = norm:gsub("%s+%-%.%s+(.-)%s+%.%->", " -.->| %1 |")

        -- Tokenize chained arrows: A --> B --> C, A -.-> B, A -->|lbl| B
        local parts = {}
        local arrows = {}
        local pos = 1
        while pos <= #norm do
          local s1, e1 = norm:find("%-%.%->", pos)
          local s2, e2 = norm:find("%-%->", pos)
          local s3, e3 = norm:find("==>", pos)
          local best_s, best_e, style
          for _, cand in ipairs({
            { s1, e1, "dashed" },
            { s2, e2, "solid" },
            { s3, e3, "thick" },
          }) do
            if cand[1] and (not best_s or cand[1] < best_s) then
              best_s, best_e, style = cand[1], cand[2], cand[3]
            end
          end
          if not best_s then
            table.insert(parts, vim.trim(norm:sub(pos)))
            break
          end
          table.insert(parts, vim.trim(norm:sub(pos, best_s - 1)))
          local after = norm:sub(best_e + 1)
          local lbl, lbl_end = after:match("^%s*|([^|]*)|()")
          if lbl then
            table.insert(arrows, { style = style, label = vim.trim(lbl) })
            pos = best_e + lbl_end
          else
            table.insert(arrows, { style = style, label = nil })
            pos = best_e + 1
          end
        end

        for i = 1, #arrows do
          local left_ids = split_amp(parts[i] or "")
          local right_ids = split_amp(parts[i + 1] or "")
          for _, from_id in ipairs(left_ids) do
            for _, to_id in ipairs(right_ids) do
              table.insert(edges, {
                from = from_id,
                to = to_id,
                style = arrows[i].style,
                label = arrows[i].label,
              })
            end
          end
        end
      else
        local id, lbl, shape = parse_node_token(line)
        if id then
          ensure_node(id, lbl, cur_sub, shape)
        end
      end
    end
  end

  -- Auto-mark nodes with true/false (or yes/no) outgoing branches as decision shapes
  for _, e in ipairs(edges) do
    if e.label and nodes[e.from] then
      local low = e.label:lower()
      if low == "true" or low == "false" or low == "yes" or low == "no" then
        nodes[e.from].shape = "decision"
      end
    end
  end

  -- Helper to render a list of nodes vertically along the main operational spine,
  -- keeping conditional/side branches cleanly separated to the right of decision nodes (`›── label ──▶ [box]`).
  -- Returns lines, col_w, and a map `arrow_rows[1-indexed row] = true` for connector rows.
  local function render_node_column(ids)
    local in_col = {}
    local in_degree = {}
    for _, id in ipairs(ids) do
      in_col[id] = true
      in_degree[id] = 0
    end
    for _, e in ipairs(edges) do
      if in_col[e.to] and e.from ~= e.to then
        in_degree[e.to] = (in_degree[e.to] or 0) + 1
      end
    end

    local function all_outgoing(id)
      local list = {}
      local seen_to = {}
      for _, e in ipairs(edges) do
        if e.from == id and e.to ~= id and not seen_to[e.to] then
          seen_to[e.to] = true
          table.insert(list, e)
        end
      end
      return list
    end

    local function count_outgoing(id)
      local c = 0
      for _, e in ipairs(edges) do
        if e.from == id and e.to ~= id then
          c = c + 1
        end
      end
      return c
    end

    local function find_edge(from_id, to_id)
      for _, e in ipairs(edges) do
        if e.from == from_id and e.to == to_id then
          return e
        end
      end
      return nil
    end

    local function is_negative_label(lbl)
      if not lbl then
        return false
      end
      local low = vim.trim(lbl):lower()
      return low == "false"
        or low == "no"
        or low == "không"
        or low == "khong"
        or low == "sai"
        or low == "fail"
        or low == "error"
        or low == "invalid"
        or low == "reject"
        or low:match("^false%s") ~= nil
    end

    local function is_positive_label(lbl)
      if not lbl then
        return false
      end
      local low = vim.trim(lbl):lower()
      return low == "true"
        or low == "yes"
        or low == "có"
        or low == "co"
        or low == "ok"
        or low == "pass"
        or low == "valid"
        or low == "success"
        or low:match("^true%s") ~= nil
        or low:match("^có%s") ~= nil
    end

    -- Choose which outgoing edge stays on the main vertical spine and which branch(es) go to the right side.
    local function split_main_and_side(id, outs, rendered_map)
      if #outs < 2 then
        return outs[1], {}
      end
      local main_idx = 1
      local best_score = -1000
      for i, e in ipairs(outs) do
        local score = 0
        if in_col[e.to] and not rendered_map[e.to] then
          score = score + 20
        end
        if is_positive_label(e.label) then
          score = score + 15
        elseif is_negative_label(e.label) then
          score = score - 15
        end
        if count_outgoing(e.to) > 0 then
          score = score + 10
        end
        -- Slight tie-breaker favoring first declared branch
        score = score - i * 0.1
        if score > best_score then
          best_score = score
          main_idx = i
        end
      end
      local sides = {}
      for i, e in ipairs(outs) do
        if i ~= main_idx then
          table.insert(sides, e)
        end
      end
      return outs[main_idx], sides
    end

    -- Compute uniform main-spine box width
    local main_w = 20
    for _, id in ipairs(ids) do
      local drawer = (nodes[id].shape == "decision") and draw_decision_box or draw_box
      local _, bw = drawer(nodes[id].lines, 18)
      main_w = math.max(main_w, bw)
    end
    for _, e in ipairs(edges) do
      if in_col[e.from] and in_col[e.to] and e.label and e.label ~= "" then
        for _, ll in ipairs(clean_label(e.label)) do
          main_w = math.max(main_w, disp_w(ll) + 4)
        end
      end
    end

    local out = {}
    local arrow_rows = {}
    local rendered = {}
    local total_w = main_w

    local function push_line(text, is_arrow)
      table.insert(out, text)
      total_w = math.max(total_w, disp_w(text))
      if is_arrow then
        arrow_rows[#out] = true
      end
    end

    local function next_unrendered(start_idx)
      for k = start_idx, #ids do
        if not rendered[ids[k]] then
          return ids[k]
        end
      end
      return nil
    end

    -- Walk nodes following main spine first so side-branch leaf nodes stay off the main spine
    local queue = {}
    for _, id in ipairs(ids) do
      table.insert(queue, id)
    end

    local idx = 1
    while idx <= #queue do
      local id = queue[idx]
      if not rendered[id] then
        rendered[id] = true
        local outs = all_outgoing(id)
        local main_edge, side_edges = split_main_and_side(id, outs, rendered)

        -- Draw main node box (decision or normal)
        local drawer = (nodes[id].shape == "decision") and draw_decision_box or draw_box
        local main_box = drawer(nodes[id].lines, main_w - 4)

        if #side_edges > 0 then
          -- Render ALL side branches cleanly to the right of the decision box,
          -- keeping the main operational spine straight down on the left!
          local side_rows = {} -- list of { connector = string, box = string[], conn_w = integer }
          for _, se in ipairs(side_edges) do
            local target_id = se.to
            local dash = (se.style == "dashed") and "┄" or "─"
            local lbl_text = (se.label and se.label ~= "") and table.concat(clean_label(se.label), " ") or ""
            local connector
            if lbl_text ~= "" then
              connector = dash .. dash .. " " .. lbl_text .. " " .. dash .. dash .. "▶ "
            else
              connector = string.rep(dash, 5) .. "▶ "
            end

            local side_box
            local target_outs = all_outgoing(target_id)
            local is_exclusive_side = (in_degree[target_id] or 0) <= 1
            local is_single_merge_or_leaf = (#target_outs == 0)
              or (#target_outs == 1 and target_outs[1].to ~= id)
            if in_col[target_id] and not rendered[target_id] and is_exclusive_side and is_single_merge_or_leaf then
              rendered[target_id] = true
              local s_drawer = (nodes[target_id].shape == "decision") and draw_decision_box or draw_box
              side_box = s_drawer(nodes[target_id].lines, 14)
            else
              local ref_prefix = rendered[target_id] and "↺ " or "↘ "
              local ref_title = (nodes[target_id] and nodes[target_id].lines and nodes[target_id].lines[1]) or target_id
              side_box = draw_box({ ref_prefix .. ref_title }, 14)
            end
            table.insert(side_rows, { connector = connector, box = side_box, conn_w = disp_w(connector) })
          end

          -- First side branch aligns with the decision box middle row
          local first_sr = side_rows[1]
          local main_mid = math.ceil(#main_box / 2)
          local side_mid = math.ceil(#first_sr.box / 2)
          local top_shift_main = math.max(0, side_mid - main_mid)
          local top_shift_side = math.max(0, main_mid - side_mid)
          local block_h = math.max(#main_box + top_shift_main, #first_sr.box + top_shift_side)
          local join_row = math.max(main_mid, side_mid)

          local has_more_sides = #side_rows > 1
          for r = 1, block_h do
            local ml = main_box[r - top_shift_main] or ""
            local sl = first_sr.box[r - top_shift_side] or ""
            local mid_str
            if r == join_row then
              mid_str = first_sr.connector
            elseif has_more_sides and r > join_row then
              mid_str = "│" .. string.rep(" ", math.max(0, first_sr.conn_w - 1))
            else
              mid_str = string.rep(" ", first_sr.conn_w)
            end
            push_line(pad_right(ml, main_w) .. mid_str .. sl, false)
          end

          -- Render any additional side branches (3-way / N-way decision nodes like DiffState{...})
          local has_main_next = main_edge and in_col[main_edge.to] and not rendered[main_edge.to]
          local main_stem_col = math.floor((main_w - 1) / 2) + 1
          local main_stem_pad = has_main_next
              and (string.rep(" ", math.max(0, main_stem_col - 1)) .. "│" .. string.rep(" ", math.max(0, main_w - main_stem_col)))
            or string.rep(" ", main_w)

          for si = 2, #side_rows do
            local sr = side_rows[si]
            local is_last = (si == #side_rows)
            local smid = math.ceil(#sr.box / 2)
            local branch_char = is_last and "╰" or "├"
            local dash_bytes = sr.connector:sub(1, 3) == "┄" and #"┄" or #"─"
            local sub_conn = branch_char .. sr.connector:sub(dash_bytes + 1)
            local sub_cw = disp_w(sub_conn)
            for r = 1, #sr.box do
              local mid_str
              if r == smid then
                mid_str = sub_conn
              elseif (not is_last) or r < smid then
                mid_str = "│" .. string.rep(" ", math.max(0, sub_cw - 1))
              else
                mid_str = string.rep(" ", sub_cw)
              end
              push_line(main_stem_pad .. mid_str .. sr.box[r], false)
            end
          end
        else
          for _, bl in ipairs(main_box) do
            push_line(pad_right(bl, main_w), false)
          end
        end

        -- Determine next node on main vertical spine
        local next_main = nil
        if main_edge and in_col[main_edge.to] and not rendered[main_edge.to] then
          next_main = main_edge.to
          -- Ensure next_main is processed immediately next on the main spine
          table.insert(queue, idx + 1, next_main)
        else
          next_main = next_unrendered(idx + 1)
        end

        if next_main then
          local edge_info = find_edge(id, next_main) or (main_edge and main_edge.to == next_main and main_edge or nil)
          local stem = (edge_info and edge_info.style == "dashed") and "┆" or "│"
          if edge_info and edge_info.label and edge_info.label ~= "" then
            local lbl_lines = clean_label(edge_info.label)
            push_line(center_str(stem, main_w), true)
            for _, ll in ipairs(lbl_lines) do
              push_line(center_str(ll, main_w), true)
            end
            push_line(center_str(stem, main_w), true)
          else
            push_line(center_str(stem, main_w), true)
          end
          push_line(center_str("▼", main_w), true)
        end
      end
      idx = idx + 1
    end

    -- Pad all lines to uniform total_w for clean subgraph framing
    for i, l in ipairs(out) do
      out[i] = pad_right(l, total_w)
    end
    return out, total_w, arrow_rows
  end

  local spans = {} -- { row (1-indexed), col_start (0-indexed byte), col_end (exclusive byte), hl }

  -- Case 1: Diagram has subgraphs
  if #subgraphs > 0 then
    local cross_edges = 0
    local cross_between = {} -- "i:j" -> edge
    local sg_index = {}
    for i, sg in ipairs(subgraphs) do
      sg_index[sg] = i
    end
    for _, e in ipairs(edges) do
      local sf = nodes[e.from] and nodes[e.from].subgraph
      local st = nodes[e.to] and nodes[e.to].subgraph
      if sf and st and sf ~= st then
        cross_edges = cross_edges + 1
        local key = tostring(sg_index[sf]) .. ":" .. tostring(sg_index[st])
        if not cross_between[key] or (e.label and e.label ~= "") then
          cross_between[key] = e
        end
      end
    end

    local rendered_subs = {}
    local total_side_w = 0
    for _, sg in ipairs(subgraphs) do
      local col_lines, _, arrow_rows = render_node_column(sg.nodes)
      local frame_lines, fw = draw_frame(sg.title, col_lines)
      table.insert(rendered_subs, { lines = frame_lines, width = fw, sg = sg, arrow_rows = arrow_rows })
      total_side_w = total_side_w + fw + 3
    end

    -- Helper to record white intra-subgraph arrow spans (strictly inside outer `│ ... │` frame walls)
    local bar_bytes = #"│"
    local function add_inner_arrow_span(row_idx, line, byte_offset, frame_line)
      local inner_start = byte_offset + bar_bytes
      local inner_end = byte_offset + #frame_line - bar_bytes
      if inner_end > inner_start then
        table.insert(spans, {
          row = row_idx,
          col_start = inner_start,
          col_end = inner_end,
          hl = "MarkFlowDiagramInnerArrow",
        })
      end
    end

    -- If 2 independent subgraphs (e.g. BEFORE vs AFTER) fit side-by-side, place horizontally!
    if #rendered_subs == 2 and cross_edges == 0 and total_side_w <= (max_width or 140) then
      local left_rs, right_rs = rendered_subs[1], rendered_subs[2]
      local out = side_by_side(left_rs.lines, right_rs.lines, 3)
      local lw = left_rs.width
      for row_idx = 1, #out do
        -- frame line index `row_idx` corresponds to child line `row_idx - 1`
        local child_idx = row_idx - 1
        if left_rs.arrow_rows[child_idx] and left_rs.lines[row_idx] then
          add_inner_arrow_span(row_idx, out[row_idx], 0, left_rs.lines[row_idx])
        end
        if right_rs.arrow_rows[child_idx] and right_rs.lines[row_idx] then
          local left_str = left_rs.lines[row_idx] or ""
          local pad_len = math.max(0, lw - disp_w(left_str))
          local right_byte_offset = #left_str + pad_len + 3
          add_inner_arrow_span(row_idx, out[row_idx], right_byte_offset, right_rs.lines[row_idx])
        end
      end
      return out, spans
    end

    -- Otherwise stack subgraphs top-to-bottom with secondary-colored connecting arrows
    local max_fw = 0
    for _, rs in ipairs(rendered_subs) do
      max_fw = math.max(max_fw, rs.width)
    end

    local out = {}
    for i, rs in ipairs(rendered_subs) do
      for fl_idx, l in ipairs(rs.lines) do
        table.insert(out, l)
        if rs.arrow_rows[fl_idx - 1] then
          add_inner_arrow_span(#out, l, 0, l)
        end
      end
      if i < #rendered_subs then
        if cross_edges > 0 then
          local w = math.min(max_fw, rs.width)
          local ce = cross_between[tostring(i) .. ":" .. tostring(i + 1)]
          local stem = (ce and ce.style == "dashed") and "┆" or "│"
          local function push_secondary(text)
            table.insert(out, text)
            table.insert(spans, {
              row = #out,
              col_start = 0,
              col_end = #text,
              hl = "MarkFlowDiagramSecondary",
            })
          end
          if ce and ce.label and ce.label ~= "" then
            push_secondary(center_str(stem, w))
            push_secondary(center_str(ce.label, w))
            push_secondary(center_str(stem, w))
          else
            push_secondary(center_str(stem, w))
          end
          push_secondary(center_str("▼", w))
        else
          table.insert(out, "")
        end
      end
    end
    return out, spans
  end

  -- Case 2: Flat flowchart (no subgraphs)
  local out = render_node_column(node_order)
  return out, spans
end

---Render stateDiagram / stateDiagram-v2 as a connected Unicode graph:
---  - Topological spine (start -> intermediate -> sink states) connected with ▼
---  - Back-edges routed on dedicated left-side lanes (╭──► ... ╰──)
---  - Forward skip-edges routed on dedicated right-side lanes (├──╮ ... ◄──╯)
---  - Self-loops drawn directly on each state box (↻ label)
---@param raw_lines string[]
---@return string[]
local function render_state_diagram(raw_lines)
  local state_set = {}
  local parse_order = {}
  local edges = {} -- { from, to, label }

  local function ensure_state(name)
    if not state_set[name] then
      state_set[name] = true
      table.insert(parse_order, name)
    end
  end

  for idx = 2, #raw_lines do
    local line = vim.trim(raw_lines[idx])
    if line ~= "" and not line:match("^%%%%") and not line:match("^direction%s+") then
      local src, dst, lbl = line:match("^(.-)%s*%-%->%s*([^:]+):?(.*)$")
      if src and dst then
        src = vim.trim(src)
        dst = vim.trim(dst)
        lbl = vim.trim(lbl or "")
        ensure_state(src)
        ensure_state(dst)
        table.insert(edges, { from = src, to = dst, label = lbl })
      end
    end
  end

  if #parse_order == 0 then
    return draw_frame("stateDiagram", raw_lines)
  end

  -- 1. Order states along primary lifecycle spine:
  --    Start at [*] (or first state), follow non-sink transitions first, push sink/terminal states last.
  local out_non_self = {}
  for _, s in ipairs(parse_order) do
    out_non_self[s] = {}
  end
  for _, e in ipairs(edges) do
    if e.from ~= e.to then
      table.insert(out_non_self[e.from], e.to)
    end
  end

  local is_sink = {}
  for _, s in ipairs(parse_order) do
    if #out_non_self[s] == 0 and s ~= "[*]" then
      is_sink[s] = true
    end
  end

  local ordered = {}
  local visited = {}
  local function dfs_spine(s)
    if visited[s] then
      return
    end
    visited[s] = true
    table.insert(ordered, s)
    -- Visit non-sink targets first so main spine stays contiguous
    for _, nxt in ipairs(out_non_self[s] or {}) do
      if not is_sink[nxt] and not visited[nxt] then
        dfs_spine(nxt)
      end
    end
  end

  if state_set["[*]"] then
    dfs_spine("[*]")
  end
  for _, s in ipairs(parse_order) do
    if not is_sink[s] and not visited[s] then
      dfs_spine(s)
    end
  end
  for _, s in ipairs(parse_order) do
    if not visited[s] then
      visited[s] = true
      table.insert(ordered, s)
    end
  end

  local idx_of = {}
  for i, s in ipairs(ordered) do
    idx_of[s] = i
  end

  -- 2. Classify edges: spine (i -> i+1), self-loop (i -> i), skip-forward (i -> j, j > i+1), back-edge (i -> j, j < i)
  local spine_edge = {} -- i -> edge
  local self_loops = {} -- i -> edge[]
  local skip_edges = {} -- { from_i, to_i, label }
  local back_edges = {} -- { from_i, to_i, label }

  for _, e in ipairs(edges) do
    local fi, ti = idx_of[e.from], idx_of[e.to]
    if fi == ti then
      self_loops[fi] = self_loops[fi] or {}
      table.insert(self_loops[fi], e)
    elseif ti == fi + 1 and not spine_edge[fi] then
      spine_edge[fi] = e
    elseif ti > fi then
      table.insert(skip_edges, { from_i = fi, to_i = ti, label = e.label })
    else
      table.insert(back_edges, { from_i = fi, to_i = ti, label = e.label })
    end
  end

  -- Sort skip/back edges by span (shorter spans get inner lanes so lines don't cross unnecessarily)
  table.sort(skip_edges, function(a, b)
    return (a.to_i - a.from_i) < (b.to_i - b.from_i)
  end)
  table.sort(back_edges, function(a, b)
    return (a.from_i - a.to_i) < (b.from_i - b.to_i)
  end)

  -- 3. Compute layout coordinates on a 2D character grid
  local box_inner_w = 14
  for _, s in ipairs(ordered) do
    local display = (s == "[*]") and "● START" or s
    box_inner_w = math.max(box_inner_w, disp_w(display) + 2)
  end
  local box_w = box_inner_w + 4 -- ╭ + space + inner + space + ╮

  local left_lanes = #back_edges
  local left_margin = left_lanes > 0 and (left_lanes * 6 + 5) or 2
  local box_left = left_margin
  local box_right = box_left + box_w - 1
  local spine_x = box_left + math.floor(box_w / 2)

  -- Vertical placement of each box (each box is 3 rows tall; gap between boxes is 3 rows for arrow + label)
  local box_top = {}
  local box_mid = {}
  local box_bot = {}
  local cur_y = 1
  for i = 1, #ordered do
    box_top[i] = cur_y
    box_mid[i] = cur_y + 1
    box_bot[i] = cur_y + 2
    cur_y = cur_y + 6
  end
  local total_h = box_bot[#ordered]

  -- 2D sparse cell grid (1-indexed y, x)
  local grid = {}
  local max_x = box_right + 2
  local function set_cell(y, x, ch)
    if y < 1 or x < 1 then
      return
    end
    grid[y] = grid[y] or {}
    grid[y][x] = ch
    if x > max_x then
      max_x = x
    end
  end
  local function get_cell(y, x)
    return grid[y] and grid[y][x] or nil
  end
  local function put_text(y, x, str)
    local cx = x
    local chars = vim.fn.split(str, "\\zs")
    for _, ch in ipairs(chars) do
      local w = disp_w(ch)
      set_cell(y, cx, ch)
      for k = 1, w - 1 do
        set_cell(y, cx + k, "") -- wide char continuation
      end
      cx = cx + math.max(1, w)
    end
    return cx
  end

  local function draw_hline(y, x1, x2)
    local a, b = math.min(x1, x2), math.max(x1, x2)
    for x = a, b do
      local existing = get_cell(y, x)
      if existing == "│" then
        set_cell(y, x, "┼")
      elseif not existing or existing == " " then
        set_cell(y, x, "─")
      end
    end
  end

  local function draw_vline(x, y1, y2)
    local a, b = math.min(y1, y2), math.max(y1, y2)
    for y = a, b do
      local existing = get_cell(y, x)
      if existing == "─" then
        set_cell(y, x, "┼")
      elseif not existing or existing == " " then
        set_cell(y, x, "│")
      end
    end
  end

  -- 4. Draw state boxes
  for i, s in ipairs(ordered) do
    local display = (s == "[*]") and "● START" or s
    local top_y, mid_y, bot_y = box_top[i], box_mid[i], box_bot[i]
    set_cell(top_y, box_left, "╭")
    draw_hline(top_y, box_left + 1, box_right - 1)
    set_cell(top_y, box_right, "╮")

    set_cell(mid_y, box_left, "│")
    put_text(mid_y, box_left + 2, center_str(display, box_inner_w))
    set_cell(mid_y, box_right, "│")

    set_cell(bot_y, box_left, "╰")
    draw_hline(bot_y, box_left + 1, box_right - 1)
    set_cell(bot_y, box_right, "╯")
  end

  -- 5. Draw spine arrows (i -> i+1)
  for i = 1, #ordered - 1 do
    local e = spine_edge[i]
    if e then
      set_cell(box_bot[i], spine_x, "┬")
      set_cell(box_bot[i] + 1, spine_x, "│")
      set_cell(box_bot[i] + 2, spine_x, "│")
      set_cell(box_top[i + 1] - 1, spine_x, "▼")
      if e.label and e.label ~= "" then
        put_text(box_bot[i] + 1, spine_x + 2, e.label)
      end
    end
  end

  -- 6. Draw right-side skip-edges (from_i -> to_i where to_i > from_i + 1)
  local right_lane_base = box_right + 6
  local lane_step = 6
  local legend = {}
  for lane_idx, e in ipairs(skip_edges) do
    local lx = right_lane_base + (lane_idx - 1) * lane_step
    local y_from = box_mid[e.from_i]
    local y_to = box_mid[e.to_i]
    set_cell(y_from, box_right, "├")
    draw_hline(y_from, box_right + 1, lx - 1)
    set_cell(y_from, lx, "╮")
    draw_vline(lx, y_from + 1, y_to - 1)
    set_cell(y_to, lx, "╯")
    draw_hline(y_to, box_right + 2, lx - 1)
    set_cell(y_to, box_right + 1, "◀")
    if e.label and e.label ~= "" then
      local tag = string.format("[%d]", #legend + 1)
      put_text(y_from - 1, math.max(box_right + 2, lx - 1), tag)
      table.insert(legend, string.format("  %s  %s ──▶ %s : %s", tag, ordered[e.from_i], ordered[e.to_i], e.label))
    end
  end

  -- 7. Draw left-side back-edges (from_i -> to_i where to_i < from_i)
  for lane_idx, e in ipairs(back_edges) do
    local lx = box_left - 5 - (lane_idx - 1) * lane_step
    local y_from = box_mid[e.from_i]
    local y_to = box_mid[e.to_i]
    set_cell(y_from, box_left, "┤")
    draw_hline(y_from, lx + 1, box_left - 1)
    set_cell(y_from, lx, "╰")
    draw_vline(lx, y_to + 1, y_from - 1)
    set_cell(y_to, lx, "╭")
    draw_hline(y_to, lx + 1, box_left - 2)
    set_cell(y_to, box_left - 1, "▶")
    local label_y = math.floor((y_from + y_to) / 2)
    set_cell(label_y, lx, "▲")
    if e.label and e.label ~= "" then
      local tag = string.format("[%d]", #legend + 1)
      put_text(label_y, math.max(1, lx - 4), tag)
      table.insert(legend, string.format("  %s  %s ──▶ %s : %s", tag, ordered[e.from_i], ordered[e.to_i], e.label))
    end
  end

  -- 8. Place self-loop indicators cleanly to the right of all right-side lanes
  local right_info_x = right_lane_base + math.max(0, #skip_edges) * lane_step + 2
  for i = 1, #ordered do
    local loops = self_loops[i]
    if loops and #loops > 0 then
      local parts = {}
      for _, le in ipairs(loops) do
        table.insert(parts, le.label ~= "" and ("↻ " .. le.label) or "↻")
      end
      put_text(box_mid[i], right_info_x, table.concat(parts, " | "))
    end
  end

  -- Flatten 2D grid to lines
  local out = {}
  for y = 1, total_h do
    local row_chars = {}
    for x = 1, max_x do
      local ch = get_cell(y, x)
      if ch == nil then
        table.insert(row_chars, " ")
      elseif ch ~= "" then
        table.insert(row_chars, ch)
      end
    end
    local line = table.concat(row_chars):gsub("%s+$", "")
    table.insert(out, line)
  end

  -- Append transition legend for routed skip/back edges so full labels are always readable
  if #legend > 0 then
    table.insert(out, "")
    table.insert(out, "  Transitions:")
    for _, l in ipairs(legend) do
      table.insert(out, l)
    end
  end

  return out
end

local function wrap_text(str, max_w)
  max_w = math.max(8, max_w or 28)
  local raw = vim.trim(str or "")
  if raw == "" then
    return {}
  end
  -- Honor explicit <br>, <br/>, <br /> line breaks first, then word-wrap each segment
  local normalized = raw:gsub("<[Bb][Rr]%s*/?>", "\n")
  local out = {}
  for segment in (normalized .. "\n"):gmatch("([^\n]*)\n") do
    local s = vim.trim(segment)
    if s == "" then
      -- skip empty break segment
    elseif disp_w(s) <= max_w then
      table.insert(out, s)
    else
      local cur = ""
      for word in s:gmatch("%S+") do
        if cur == "" then
          if disp_w(word) <= max_w then
            cur = word
          else
            local piece = ""
            for _, ch in ipairs(vim.fn.split(word, "\\zs")) do
              if disp_w(piece .. ch) > max_w and piece ~= "" then
                table.insert(out, piece)
                piece = ch
              else
                piece = piece .. ch
              end
            end
            cur = piece
          end
        elseif disp_w(cur .. " " .. word) <= max_w then
          cur = cur .. " " .. word
        else
          table.insert(out, cur)
          cur = word
        end
      end
      if cur ~= "" then
        table.insert(out, cur)
      end
    end
  end
  return out
end

---Render sequenceDiagram as a full UML Unicode lifeline diagram:
---  - Top & bottom participant boxes connected by vertical lifelines (│)
---  - Compact column gaps with centered word-wrapped message labels
---  - Solid (───▶ / ◀───) & dashed (┄┄┄▶ / ◀┄┄┄) arrows + self-calls
---  - Distinct double-border Notes (╔══╗ / ║ ✎ ... ║ / ╚══╝) in secondary color
---  - Dashed white area frames (╭┄ / ┆ / ╰┄) for loop / alt / else / opt / par
---@param raw_lines string[]
---@param max_width? integer
---@return string[] lines, table[] spans
local function render_sequence_diagram(raw_lines, max_width)
  local participants = {} -- list of { id, label }
  local p_idx = {} -- id -> 1-indexed
  local events = {} -- { kind = "msg"|"note"|"block_start"|"block_mid"|"block_end", ... }

  local function ensure_participant(id, label)
    if not p_idx[id] then
      table.insert(participants, { id = id, label = label or id })
      p_idx[id] = #participants
    elseif label and label ~= "" then
      participants[p_idx[id]].label = label
    end
  end

  for idx = 2, #raw_lines do
    local line = vim.trim(raw_lines[idx])
    if line == "" or line:match("^%%%%") or line:match("^autonumber$") or line:match("^activate%s+") or line:match("^deactivate%s+") then
      -- skip comments/directives
    elseif line:match("^participant%s+") or line:match("^actor%s+") then
      local rest = line:gsub("^%a+%s+", "")
      local id, alias = rest:match("^([%w_%-]+)%s+as%s+(.+)$")
      if id then
        ensure_participant(id, vim.trim(alias))
      else
        local bare = rest:match("^([%w_%-]+)")
        if bare then
          ensure_participant(bare, bare)
        end
      end
    elseif line:match("^[Nn]ote%s+") then
      local pos_kind, target, text = line:match("^[Nn]ote%s+(over)%s+([^:]+):%s*(.*)$")
      if not pos_kind then
        pos_kind, target, text = line:match("^[Nn]ote%s+(right of)%s+([^:]+):%s*(.*)$")
      end
      if not pos_kind then
        pos_kind, target, text = line:match("^[Nn]ote%s+(left of)%s+([^:]+):%s*(.*)$")
      end
      if pos_kind and target then
        local targets = {}
        for t in (target .. ","):gmatch("([^,]+),") do
          local tid = vim.trim(t)
          if tid ~= "" then
            ensure_participant(tid)
            table.insert(targets, tid)
          end
        end
        if #targets > 0 then
          table.insert(events, {
            kind = "note",
            pos = pos_kind,
            from = targets[1],
            to = targets[#targets],
            text = vim.trim(text or ""),
          })
        end
      end
    elseif line == "end" then
      table.insert(events, { kind = "block_end" })
    else
      local kw, rest = line:match("^(%a+)%s*(.*)$")
      if kw == "loop" or kw == "alt" or kw == "opt" or kw == "par" or kw == "critical" or kw == "break" then
        table.insert(events, { kind = "block_start", kw = kw, title = vim.trim(rest or "") })
      elseif kw == "else" or kw == "and" then
        table.insert(events, { kind = "block_mid", kw = kw, title = vim.trim(rest or "") })
      else
        -- Message arrows: -->>, ->>, -->, ->, --), -), --x, -x (with optional +/- activation)
        local src, arrow, dst, msg
        for _, sym in ipairs({ "-->>", "->>", "-->", "->", "--)", "-)", "--x", "-x" }) do
          local s, e = line:find(sym, 1, true)
          if s then
            local left = vim.trim(line:sub(1, s - 1))
            local right = line:sub(e + 1):gsub("^[%+%-]", "")
            local d, m = right:match("^%s*([%w_%-]+)%s*:%s*(.*)$")
            if left:match("^[%w_%-]+$") and d then
              src, arrow, dst, msg = left, sym, d, m
              break
            end
          end
        end
        if src and dst then
          ensure_participant(src)
          ensure_participant(dst)
          local dashed = arrow:sub(1, 2) == "--"
          table.insert(events, {
            kind = "msg",
            from = src,
            to = dst,
            dashed = dashed,
            msg = vim.trim(msg or ""),
          })
        end
      end
    end
  end

  if #participants == 0 then
    return draw_frame("sequenceDiagram", raw_lines), {}
  end

  -- 1. Compute box widths & heights (supporting <br> in participant names) + compact column gaps
  local n = #participants
  local box_w = {}
  local p_lines = {}
  local p_box_h = 1
  for i, p in ipairs(participants) do
    local lines_i = clean_label(p.label)
    if #lines_i == 0 then
      lines_i = { p.id }
    end
    p_lines[i] = lines_i
    p_box_h = math.max(p_box_h, #lines_i)
    local mw = 6
    for _, pl in ipairs(lines_i) do
      mw = math.max(mw, disp_w(pl))
    end
    box_w[i] = math.max(10, mw + 4)
  end

  local target_w = math.max(60, math.min(max_width or 116, 116))
  local max_gap = math.min(34, math.max(20, math.floor((target_w - 14) / math.max(1, n - 1))))

  local gap = {} -- gap[i] = center-to-center distance between participant i and i+1
  for i = 1, n - 1 do
    local min_gap = math.max(18, math.ceil(box_w[i] / 2) + math.ceil(box_w[i + 1] / 2) + 4)
    gap[i] = min_gap
  end

  for _, ev in ipairs(events) do
    if ev.kind == "msg" and ev.from ~= ev.to then
      local fi, ti = p_idx[ev.from], p_idx[ev.to]
      local a, b = math.min(fi, ti), math.max(fi, ti)
      local span = b - a
      local desired = math.min(disp_w(ev.msg) + 6, span * max_gap)
      local current = 0
      for k = a, b - 1 do
        current = current + gap[k]
      end
      if desired > current then
        local extra = math.ceil((desired - current) / span)
        for k = a, b - 1 do
          gap[k] = math.min(max_gap, gap[k] + extra)
        end
      end
    end
  end

  -- Center x-coordinate of each participant lifeline (leave room on left/right for dashed area walls `┆`)
  local has_blocks = false
  for _, ev in ipairs(events) do
    if ev.kind == "block_start" then
      has_blocks = true
      break
    end
  end
  local frame_pad = has_blocks and 3 or 0

  local col_x = {}
  col_x[1] = math.floor(box_w[1] / 2) + 2 + frame_pad
  for i = 2, n do
    col_x[i] = col_x[i - 1] + gap[i - 1]
  end

  local left_edge = math.max(1, col_x[1] - math.floor(box_w[1] / 2) - frame_pad)
  local right_edge = col_x[n] + math.ceil(box_w[n] / 2) + frame_pad

  -- 2D sparse grid helpers
  local grid = {}
  local max_x = right_edge + 2
  local cell_spans = {} -- { row, x1, x2, hl } (1-indexed inclusive cell columns)

  local function add_cell_span(row, x1, x2, hl)
    table.insert(cell_spans, { row = row, x1 = x1, x2 = x2, hl = hl })
  end

  local function set_cell(y, x, ch)
    if y < 1 or x < 1 then
      return
    end
    grid[y] = grid[y] or {}
    grid[y][x] = ch
    if x > max_x then
      max_x = x
    end
  end
  local function get_cell(y, x)
    return grid[y] and grid[y][x] or nil
  end
  local function put_text(y, x, str)
    local cx = x
    for _, ch in ipairs(vim.fn.split(str, "\\zs")) do
      local w = disp_w(ch)
      set_cell(y, cx, ch)
      for k = 1, w - 1 do
        set_cell(y, cx + k, "")
      end
      cx = cx + math.max(1, w)
    end
    return cx
  end

  local block_depth = 0
  local function draw_lifelines(y)
    for i = 1, n do
      if not get_cell(y, col_x[i]) then
        set_cell(y, col_x[i], "│")
      end
    end
    if block_depth > 0 then
      set_cell(y, left_edge, "┆")
      set_cell(y, right_edge, "┆")
      add_cell_span(y, left_edge, left_edge, "MarkFlowDiagramInnerArrow")
      add_cell_span(y, right_edge, right_edge, "MarkFlowDiagramInnerArrow")
    end
  end

  local function draw_pbox(top_y, connect_dir)
    for i = 1, n do
      local w = box_w[i]
      local left = col_x[i] - math.floor(w / 2)
      local right = left + w - 1
      local lines_i = p_lines[i]
      set_cell(top_y, left, "╭")
      for x = left + 1, right - 1 do
        set_cell(top_y, x, (connect_dir == "up" and x == col_x[i]) and "┴" or "─")
      end
      set_cell(top_y, right, "╮")

      for li = 1, p_box_h do
        local ry = top_y + li
        set_cell(ry, left, "│")
        put_text(ry, left + 2, center_str(lines_i[li] or "", w - 4))
        set_cell(ry, right, "│")
      end

      local bot_y = top_y + p_box_h + 1
      set_cell(bot_y, left, "╰")
      for x = left + 1, right - 1 do
        set_cell(bot_y, x, (connect_dir == "down" and x == col_x[i]) and "┬" or "─")
      end
      set_cell(bot_y, right, "╯")
    end
  end

  -- 2. Render top participant boxes
  draw_pbox(1, "down")
  local y = p_box_h + 3
  draw_lifelines(y)
  y = y + 1

  -- 3. Render sequence events
  for _, ev in ipairs(events) do
    if ev.kind == "msg" then
      local fi, ti = p_idx[ev.from], p_idx[ev.to]
      if fi == ti then
        -- Self-message loop with wrapped text
        local cx = col_x[fi]
        local loop_w = 4
        local wrapped = wrap_text(ev.msg, 28)
        if #wrapped == 0 then
          wrapped = { "" }
        end
        draw_lifelines(y)
        set_cell(y, cx, "├")
        for x = cx + 1, cx + loop_w - 1 do
          set_cell(y, x, ev.dashed and "┄" or "─")
        end
        set_cell(y, cx + loop_w, "╮")
        y = y + 1

        for _, wl in ipairs(wrapped) do
          draw_lifelines(y)
          set_cell(y, cx + loop_w, "│")
          if wl ~= "" then
            local end_x = put_text(y, cx + loop_w + 2, wl)
            add_cell_span(y, cx + loop_w + 2, end_x - 1, "MarkFlowDiagramText")
          end
          y = y + 1
        end

        draw_lifelines(y)
        set_cell(y, cx, "│")
        set_cell(y, cx + 1, "◀")
        for x = cx + 2, cx + loop_w - 1 do
          set_cell(y, x, ev.dashed and "┄" or "─")
        end
        set_cell(y, cx + loop_w, "╯")
        y = y + 1
        draw_lifelines(y)
        y = y + 1
      else
        local x1, x2 = col_x[fi], col_x[ti]
        local lo, hi = math.min(x1, x2), math.max(x1, x2)
        local avail_w = math.max(12, hi - lo - 4)
        local wrapped = wrap_text(ev.msg, avail_w)

        -- Wrapped message lines centered cleanly above the arrow
        for _, wl in ipairs(wrapped) do
          draw_lifelines(y)
          local mw = disp_w(wl)
          local start_x = math.max(lo + 2, math.floor((lo + hi - mw) / 2))
          local end_x = put_text(y, start_x, wl)
          add_cell_span(y, start_x, end_x - 1, "MarkFlowDiagramText")
          y = y + 1
        end

        -- Horizontal arrow row
        draw_lifelines(y)
        local dash = ev.dashed and "┄" or "─"
        if x1 < x2 then
          set_cell(y, x1, "├")
          for x = x1 + 1, x2 - 2 do
            set_cell(y, x, dash)
          end
          set_cell(y, x2 - 1, "▶")
          set_cell(y, x2, "┤")
        else
          set_cell(y, x2, "├")
          set_cell(y, x2 + 1, "◀")
          for x = x2 + 2, x1 - 1 do
            set_cell(y, x, dash)
          end
          set_cell(y, x1, "┤")
        end
        y = y + 1
        draw_lifelines(y)
        y = y + 1
      end
    elseif ev.kind == "note" then
      -- Distinct double-border sticky-note box (`╔═╗ / ║ ✎ ... ║ / ╚═╝`) in secondary color
      local a = math.min(p_idx[ev.from], p_idx[ev.to])
      local b = math.max(p_idx[ev.from], p_idx[ev.to])
      local wrapped = wrap_text(ev.text, 34)
      if #wrapped == 0 then
        wrapped = { "" }
      end
      wrapped[1] = "✎ " .. wrapped[1]
      local inner_w = 10
      for _, wl in ipairs(wrapped) do
        inner_w = math.max(inner_w, disp_w(wl))
      end
      local nw = inner_w + 4
      local nx
      if ev.pos == "right of" then
        nx = col_x[b] + 2
      elseif ev.pos == "left of" then
        nx = math.max(left_edge + 1, col_x[a] - nw - 1)
      else
        nx = math.max(left_edge + 1, math.floor((col_x[a] + col_x[b]) / 2 - nw / 2))
      end

      -- Top double border
      draw_lifelines(y)
      set_cell(y, nx, "╔")
      for x = nx + 1, nx + nw - 2 do
        set_cell(y, x, "═")
      end
      set_cell(y, nx + nw - 1, "╗")
      add_cell_span(y, nx, nx + nw - 1, "MarkFlowDiagramSecondary")
      y = y + 1

      -- Note body lines (clear interior cells so lifelines never bleed through the note)
      for _, wl in ipairs(wrapped) do
        draw_lifelines(y)
        set_cell(y, nx, "║")
        set_cell(y, nx + 1, " ")
        add_cell_span(y, nx, nx, "MarkFlowDiagramSecondary")
        put_text(y, nx + 2, pad_right(wl, inner_w))
        add_cell_span(y, nx + 2, nx + nw - 3, "MarkFlowDiagramText")
        set_cell(y, nx + nw - 2, " ")
        set_cell(y, nx + nw - 1, "║")
        add_cell_span(y, nx + nw - 1, nx + nw - 1, "MarkFlowDiagramSecondary")
        y = y + 1
      end

      -- Bottom double border
      draw_lifelines(y)
      set_cell(y, nx, "╚")
      for x = nx + 1, nx + nw - 2 do
        set_cell(y, x, "═")
      end
      set_cell(y, nx + nw - 1, "╝")
      add_cell_span(y, nx, nx + nw - 1, "MarkFlowDiagramSecondary")
      y = y + 1
      draw_lifelines(y)
      y = y + 1
    elseif ev.kind == "block_start" then
      local hdr = "╭┄ [" .. ev.kw .. "]" .. (ev.title ~= "" and (" " .. ev.title .. " ") or " ")
      local hx = put_text(y, left_edge, hdr)
      local re = math.max(hx, right_edge)
      if re > right_edge then
        right_edge = re
      end
      for x = hx, right_edge - 1 do
        set_cell(y, x, "┄")
      end
      set_cell(y, right_edge, "╮")
      add_cell_span(y, left_edge, right_edge, "MarkFlowDiagramInnerArrow")
      block_depth = block_depth + 1
      y = y + 1
      draw_lifelines(y)
      y = y + 1
    elseif ev.kind == "block_mid" then
      local hdr = "├┄ [" .. ev.kw .. "]" .. (ev.title ~= "" and (" " .. ev.title .. " ") or " ")
      local hx = put_text(y, left_edge, hdr)
      for x = hx, right_edge - 1 do
        set_cell(y, x, "┄")
      end
      set_cell(y, math.max(hx, right_edge), "┤")
      add_cell_span(y, left_edge, math.max(hx, right_edge), "MarkFlowDiagramInnerArrow")
      y = y + 1
      draw_lifelines(y)
      y = y + 1
    elseif ev.kind == "block_end" then
      set_cell(y, left_edge, "╰")
      for x = left_edge + 1, right_edge - 1 do
        set_cell(y, x, "┄")
      end
      set_cell(y, right_edge, "╯")
      add_cell_span(y, left_edge, right_edge, "MarkFlowDiagramInnerArrow")
      block_depth = math.max(0, block_depth - 1)
      y = y + 1
      draw_lifelines(y)
      y = y + 1
    end
  end

  -- 4. Bottom participant boxes
  draw_pbox(y, "up")
  local total_h = y + p_box_h + 1

  -- Flatten 2D grid to lines & build cell-to-byte offset map for exact highlight spans
  local out = {}
  local byte_start = {}
  local byte_end = {}
  for row = 1, total_h do
    local row_chars = {}
    byte_start[row] = {}
    byte_end[row] = {}
    local cur_b = 0
    for x = 1, max_x do
      local ch = get_cell(row, x)
      if ch == nil then
        byte_start[row][x] = cur_b
        table.insert(row_chars, " ")
        cur_b = cur_b + 1
        byte_end[row][x] = cur_b
      elseif ch ~= "" then
        byte_start[row][x] = cur_b
        table.insert(row_chars, ch)
        cur_b = cur_b + #ch
        byte_end[row][x] = cur_b
      else
        byte_start[row][x] = cur_b
        byte_end[row][x] = cur_b
      end
    end
    local line = table.concat(row_chars):gsub("%s+$", "")
    table.insert(out, line)
  end

  local spans = {}
  for _, cs in ipairs(cell_spans) do
    local row = cs.row
    local line = out[row]
    if line and byte_start[row] then
      local bs = byte_start[row][cs.x1]
      local be = byte_end[row][cs.x2]
      if bs and be and be > bs then
        table.insert(spans, {
          row = row,
          col_start = math.min(bs, #line),
          col_end = math.min(be, #line),
          hl = cs.hl,
        })
      end
    end
  end

  return out, spans
end

---Render any Mermaid diagram source into crisp Unicode box-drawing lines + optional highlight spans.
---@param source string
---@param max_width? integer
---@return { lines: string[], spans: table[] }
function M.render_rich(source, max_width)
  local raw_lines = {}
  for line in (source .. "\n"):gmatch("([^\n]*)\n") do
    table.insert(raw_lines, line)
  end

  local first = ""
  for _, l in ipairs(raw_lines) do
    local t = vim.trim(l)
    if t ~= "" and not t:match("^%%%%") then
      first = t:lower()
      break
    end
  end

  if first:match("^flowchart") or first:match("^graph") then
    local lines, spans = render_flowchart(raw_lines, max_width or 140)
    return { lines = lines, spans = spans or {} }
  elseif first:match("^statediagram") then
    return { lines = render_state_diagram(raw_lines), spans = {} }
  elseif first:match("^sequencediagram") then
    local lines, spans = render_sequence_diagram(raw_lines, max_width or 116)
    return { lines = lines, spans = spans or {} }
  end

  return { lines = draw_frame("Mermaid", raw_lines), spans = {} }
end

---Render any Mermaid diagram source into crisp Unicode box-drawing lines.
---@param source string
---@param max_width? integer
---@return string[]
function M.render(source, max_width)
  return M.render_rich(source, max_width).lines
end

return M
