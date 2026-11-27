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
  s = s:gsub("<br%s*/?>", "\n")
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
---@param token string
---@return string|nil id, string[]|nil label_lines
local function parse_node_token(token)
  local s = vim.trim(token)
  if s == "" then
    return nil, nil
  end
  -- ID["..."] or ID[...]
  local id, inner = s:match("^([%w_%-]+)%s*%[(.*)%]$")
  if id then
    return id, clean_label(inner)
  end
  -- ID(["..."]) or ID((...)) or ID(...)
  id, inner = s:match("^([%w_%-]+)%s*%(%[(.*)%]%)$")
  if id then
    return id, clean_label(inner)
  end
  id, inner = s:match("^([%w_%-]+)%s*%((.*)%)$")
  if id then
    return id, clean_label(inner)
  end
  -- ID{...}
  id, inner = s:match("^([%w_%-]+)%s*%{(.*)%}$")
  if id then
    return id, clean_label(inner)
  end
  -- Bare ID
  id = s:match("^([%w_%-]+)$")
  if id then
    return id, nil
  end
  return nil, nil
end

---Render flowchart / graph diagrams.
---@param raw_lines string[]
---@param max_width integer
---@return string[]
local function render_flowchart(raw_lines, max_width)
  local nodes = {} -- id -> { id, lines, subgraph }
  local node_order = {}
  local subgraphs = {} -- list of { id, title, nodes = {} }
  local sub_map = {}
  local edges = {} -- { from, to, style, label }
  local cur_sub = nil

  local function ensure_node(id, label_lines, sub)
    if not nodes[id] then
      nodes[id] = {
        id = id,
        lines = label_lines or { id },
        subgraph = sub,
      }
      table.insert(node_order, id)
      if sub then
        table.insert(sub.nodes, id)
      end
    else
      if label_lines and #label_lines > 0 then
        nodes[id].lines = label_lines
      end
      if sub and not nodes[id].subgraph then
        nodes[id].subgraph = sub
        table.insert(sub.nodes, id)
      end
    end
  end

  local function split_amp(segment)
    local ids = {}
    for part in (segment .. "&"):gmatch("([^&]+)&") do
      local id, lbl = parse_node_token(part)
      if id then
        ensure_node(id, lbl, cur_sub)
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
      -- Check if line contains arrows (--> / -.-> / ==> / ---)
      local has_arrow = line:find("%-%->") or line:find("%-%.%->") or line:find("==>") or line:find("%-%-%s")
      if has_arrow then
        -- Tokenize chained arrows: A --> B --> C, A -.-> B, A -->|lbl| B
        local parts = {}
        local arrows = {}
        local pos = 1
        while pos <= #line do
          local s1, e1 = line:find("%-%.%->", pos)
          local s2, e2 = line:find("%-%->", pos)
          local s3, e3 = line:find("==>", pos)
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
            table.insert(parts, vim.trim(line:sub(pos)))
            break
          end
          table.insert(parts, vim.trim(line:sub(pos, best_s - 1)))
          local after = line:sub(best_e + 1)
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
        local id, lbl = parse_node_token(line)
        if id then
          ensure_node(id, lbl, cur_sub)
        end
      end
    end
  end

  -- Helper to render a list of nodes vertically with connectors
  local function render_node_column(ids)
    local col_w = 20
    local boxes = {}
    for _, id in ipairs(ids) do
      local b, bw = draw_box(nodes[id].lines, 18)
      boxes[id] = b
      col_w = math.max(col_w, bw)
    end
    -- Re-draw with uniform width for crisp vertical alignment
    local out = {}
    for i, id in ipairs(ids) do
      local b = draw_box(nodes[id].lines, col_w - 4)
      for _, bl in ipairs(b) do
        table.insert(out, bl)
      end
      if i < #ids then
        local next_id = ids[i + 1]
        local edge_info = nil
        for _, e in ipairs(edges) do
          if e.from == id and e.to == next_id then
            edge_info = e
            break
          end
        end
        local stem = (edge_info and edge_info.style == "dashed") and "┆" or "│"
        if edge_info and edge_info.label and edge_info.label ~= "" then
          table.insert(out, center_str(stem .. " " .. edge_info.label, col_w))
        else
          table.insert(out, center_str(stem, col_w))
        end
        table.insert(out, center_str("▼", col_w))
      end
    end
    return out, col_w
  end

  -- Case 1: Diagram has subgraphs
  if #subgraphs > 0 then
    -- Check if there are cross-subgraph edges
    local cross_edges = 0
    for _, e in ipairs(edges) do
      local sf = nodes[e.from] and nodes[e.from].subgraph
      local st = nodes[e.to] and nodes[e.to].subgraph
      if sf and st and sf ~= st then
        cross_edges = cross_edges + 1
      end
    end

    local rendered_subs = {}
    local total_side_w = 0
    for _, sg in ipairs(subgraphs) do
      local col_lines = render_node_column(sg.nodes)
      local frame_lines, fw = draw_frame(sg.title, col_lines)
      table.insert(rendered_subs, { lines = frame_lines, width = fw, sg = sg })
      total_side_w = total_side_w + fw + 3
    end

    -- If 2 independent subgraphs (e.g. BEFORE vs AFTER) fit side-by-side, place horizontally!
    if #rendered_subs == 2 and cross_edges == 0 and total_side_w <= (max_width or 140) then
      return side_by_side(rendered_subs[1].lines, rendered_subs[2].lines, 3)
    end

    -- Otherwise stack subgraphs top-to-bottom with connecting arrows
    local max_fw = 0
    for _, rs in ipairs(rendered_subs) do
      max_fw = math.max(max_fw, rs.width)
    end

    local out = {}
    for i, rs in ipairs(rendered_subs) do
      for _, l in ipairs(rs.lines) do
        table.insert(out, l)
      end
      if i < #rendered_subs then
        if cross_edges > 0 then
          table.insert(out, center_str("│", math.min(max_fw, rs.width)))
          table.insert(out, center_str("▼", math.min(max_fw, rs.width)))
        else
          table.insert(out, "")
        end
      end
    end
    return out
  end

  -- Case 2: Flat flowchart (no subgraphs)
  local out = render_node_column(node_order)
  return out
end

---Render stateDiagram / stateDiagram-v2.
---@param raw_lines string[]
---@return string[]
local function render_state_diagram(raw_lines)
  local states = {}
  local state_order = {}
  local transitions = {} -- from -> { { to, label } }

  local function ensure_state(name)
    if not states[name] then
      states[name] = true
      table.insert(state_order, name)
      transitions[name] = {}
    end
  end

  for idx = 2, #raw_lines do
    local line = vim.trim(raw_lines[idx])
    if line ~= "" and not line:match("^%%%%") then
      local src, dst, lbl = line:match("^(.-)%s*%-%->%s*([^:]+):?(.*)$")
      if src and dst then
        src = vim.trim(src)
        dst = vim.trim(dst)
        lbl = vim.trim(lbl or "")
        ensure_state(src)
        ensure_state(dst)
        table.insert(transitions[src], { to = dst, label = lbl })
      end
    end
  end

  local out = {}
  for _, st in ipairs(state_order) do
    local trans = transitions[st] or {}
    if #trans > 0 then
      local label = (st == "[*]") and "● START" or st
      local box = draw_box({ label }, math.max(12, disp_w(label)))
      for _, bl in ipairs(box) do
        table.insert(out, bl)
      end
      for ti, tr in ipairs(trans) do
        local branch = (ti == #trans) and "  ╰──▶ " or "  ├──▶ "
        local target = (tr.to == "[*]") and "◉ END" or ("[" .. tr.to .. "]")
        local self_tag = (tr.to == st) and " ↻" or ""
        local desc = (tr.label ~= "") and ("  : " .. tr.label) or ""
        table.insert(out, branch .. target .. self_tag .. desc)
      end
      table.insert(out, "")
    end
  end

  if #out == 0 then
    return draw_frame("stateDiagram", raw_lines)
  end
  return out
end

---Render sequenceDiagram.
---@param raw_lines string[]
---@return string[]
local function render_sequence_diagram(raw_lines)
  local out = {}
  for idx = 2, #raw_lines do
    local line = vim.trim(raw_lines[idx])
    if line ~= "" and not line:match("^%%%%") then
      local src, arrow, dst, msg = line:match("^([%w_]+)%s*(%-+>>?%-?)%s*([%w_]+)%s*:%s*(.*)$")
      if src and dst then
        local sym = arrow:find("%-%-") and " ┄┄▶ " or " ──▶ "
        table.insert(out, string.format("  [%s]%s[%s]  : %s", src, sym, dst, vim.trim(msg)))
      elseif not line:match("^participant%s+") and not line:match("^actor%s+") then
        table.insert(out, "  " .. line)
      end
    end
  end
  return draw_frame("sequenceDiagram", #out > 0 and out or raw_lines)
end

---Render any Mermaid diagram source into crisp Unicode box-drawing lines.
---@param source string
---@param max_width? integer
---@return string[]
function M.render(source, max_width)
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
    return render_flowchart(raw_lines, max_width or 140)
  elseif first:match("^statediagram") then
    return render_state_diagram(raw_lines)
  elseif first:match("^sequencediagram") then
    return render_sequence_diagram(raw_lines)
  end

  return draw_frame("Mermaid", raw_lines)
end

return M
