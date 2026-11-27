---Pure-Lua LaTeX -> Unicode Math Renderer (zero external CLI, zero PNG).
---Supports both single-line inline math ($...$) and 2D stacked display math ($$...$$):
---  - 2D stacked fractions (\frac{num}{den}) and big operators (\sum, \prod, \int with limits)
---  - Greek letters, relations, operators, arrows, accents (\hat, \bar, \tilde, \vec)
---  - Unicode subscripts/superscripts with clean fallback for multi-char text subscripts
local M = {}

local function disp_w(s)
  return vim.fn.strdisplaywidth(s or "")
end

local function pad_right(s, w)
  return s .. string.rep(" ", math.max(0, w - disp_w(s)))
end

local function center_str(s, w)
  local sw = disp_w(s)
  if sw >= w then
    return s
  end
  local l = math.floor((w - sw) / 2)
  return string.rep(" ", l) .. s .. string.rep(" ", w - sw - l)
end

local SUBSCRIPTS = {
  ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["3"] = "₃", ["4"] = "₄",
  ["5"] = "₅", ["6"] = "₆", ["7"] = "₇", ["8"] = "₈", ["9"] = "₉",
  ["+"] = "₊", ["-"] = "₋", ["="] = "₌", ["("] = "₍", [")"] = "₎",
  a = "ₐ", e = "ₑ", h = "ₕ", i = "ᵢ", j = "ⱼ", k = "ₖ", l = "ₗ",
  m = "ₘ", n = "ₙ", o = "ₒ", p = "ₚ", r = "ᵣ", s = "ₛ", t = "ₜ",
  u = "ᵤ", v = "ᵥ", x = "ₓ",
}

local SUPERSCRIPTS = {
  ["0"] = "⁰", ["1"] = "¹", ["2"] = "²", ["3"] = "³", ["4"] = "⁴",
  ["5"] = "⁵", ["6"] = "⁶", ["7"] = "⁷", ["8"] = "⁸", ["9"] = "⁹",
  ["+"] = "⁺", ["-"] = "⁻", ["="] = "⁼", ["("] = "⁽", [")"] = "⁾",
  n = "ⁿ", i = "ⁱ",
}

local SYMBOLS = {
  -- Greek lowercase
  alpha = "α", beta = "β", gamma = "γ", delta = "δ", epsilon = "ε", varepsilon = "ε",
  zeta = "ζ", eta = "η", theta = "θ", vartheta = "ϑ", iota = "ι", kappa = "κ",
  lambda = "λ", mu = "μ", nu = "ν", xi = "ξ", pi = "π", rho = "ρ",
  sigma = "σ", tau = "τ", upsilon = "υ", phi = "φ", varphi = "φ", chi = "χ",
  psi = "ψ", omega = "ω",
  -- Greek uppercase
  Gamma = "Γ", Delta = "Δ", Theta = "Θ", Lambda = "Λ", Xi = "Ξ", Pi = "Π",
  Sigma = "Σ", Upsilon = "Υ", Phi = "Φ", Psi = "Ψ", Omega = "Ω",
  -- Operators & relations
  cdot = "·", times = "×", div = "÷", pm = "±", mp = "∓", ast = "∗", star = "⋆",
  le = "≤", leq = "≤", ge = "≥", geq = "≥", ne = "≠", neq = "≠",
  approx = "≈", equiv = "≡", sim = "∼", simeq = "≃", cong = "≅", propto = "∝",
  ["in"] = "∈", notin = "∉", ni = "∋", subset = "⊂", subseteq = "⊆",
  supset = "⊃", supseteq = "⊇", cup = "∪", cap = "∩", setminus = "∖",
  to = "→", rightarrow = "→", leftarrow = "←", leftrightarrow = "↔",
  Rightarrow = "⇒", Leftarrow = "⇐", Leftrightarrow = "⇔", iff = "⇔", mapsto = "↦",
  infty = "∞", partial = "∂", nabla = "∇", forall = "∀", exists = "∃",
  emptyset = "∅", varnothing = "∅", neg = "¬", lnot = "¬", land = "∧", lor = "∨",
  dots = "…", ldots = "…", cdots = "⋯", vdots = "⋮", ddots = "⋱",
  sum = "∑", prod = "∏", int = "∫", oint = "∮",
  -- Named functions
  min = "min", max = "max", sup = "sup", inf = "inf", lim = "lim",
  log = "log", ln = "ln", exp = "exp", sin = "sin", cos = "cos", tan = "tan",
  arg = "arg", det = "det", dim = "dim", Pr = "Pr", gcd = "gcd",
  -- Spacing
  quad = "  ", qquad = "    ", [","] = " ", [";"] = " ", [":"] = " ", ["!"] = "",
  -- Escaped literals
  ["_"] = "_", ["%"] = "%", ["$"] = "$", ["&"] = "&", ["#"] = "#",
  ["{"] = "{", ["}"] = "}", ["|"] = "‖",
}

local ACCENTS = {
  hat = "\204\130", -- combining circumflex U+0302
  bar = "\204\132", -- combining macron U+0304
  overline = "\204\132",
  tilde = "\204\131", -- combining tilde U+0303
  vec = "\226\131\151", -- combining right arrow above U+20D7
  dot = "\204\135", -- combining dot above U+0307
}

local BIG_OPS = {
  sum = "∑",
  prod = "∏",
  int = "∫",
}

local function to_script(text, map, prefix)
  if text == "" then
    return ""
  end
  local out = {}
  local chars = vim.fn.split(text, "\\zs")
  for _, ch in ipairs(chars) do
    local mapped = map[ch]
    if not mapped then
      return prefix .. text
    end
    table.insert(out, mapped)
  end
  return table.concat(out)
end

---Read a `{...}` braced argument or single token starting at `pos`.
---@param s string
---@param pos integer
---@return string arg, integer next_pos
local function read_arg(s, pos)
  while pos <= #s and s:sub(pos, pos):match("%s") do
    pos = pos + 1
  end
  if pos > #s then
    return "", pos
  end
  local ch = s:sub(pos, pos)
  if ch == "{" then
    local depth = 1
    local i = pos + 1
    while i <= #s and depth > 0 do
      local c = s:sub(i, i)
      if c == "\\" then
        i = i + 2
      else
        if c == "{" then
          depth = depth + 1
        elseif c == "}" then
          depth = depth - 1
        end
        i = i + 1
      end
    end
    return s:sub(pos + 1, i - 2), i
  elseif ch == "\\" then
    local cmd = s:match("^\\([%a]+)", pos)
    if cmd then
      return "\\" .. cmd, pos + 1 + #cmd
    end
    return s:sub(pos, pos + 1), pos + 2
  else
    return ch, pos + 1
  end
end

---2D math box: { lines = string[], width = integer, baseline = integer (1-indexed) }
local function box_from_str(str)
  return { lines = { str }, width = disp_w(str), baseline = 1 }
end

local function concat_boxes(boxes)
  if #boxes == 0 then
    return box_from_str("")
  end
  local max_above = 0
  local max_below = 0
  for _, b in ipairs(boxes) do
    max_above = math.max(max_above, b.baseline - 1)
    max_below = math.max(max_below, #b.lines - b.baseline)
  end
  local total_h = max_above + 1 + max_below
  local out_lines = {}
  for r = 1, total_h do
    local row_parts = {}
    for _, b in ipairs(boxes) do
      local top_pad = max_above - (b.baseline - 1)
      local bi = r - top_pad
      local text = (bi >= 1 and bi <= #b.lines) and b.lines[bi] or ""
      table.insert(row_parts, pad_right(text, b.width))
    end
    table.insert(out_lines, table.concat(row_parts))
  end
  local total_w = 0
  for _, b in ipairs(boxes) do
    total_w = total_w + b.width
  end
  return { lines = out_lines, width = total_w, baseline = max_above + 1 }
end

local function render_ast(s, is_block)
  local boxes = {}
  local pos = 1
  local len = #s

  local function push_str(str)
    if str ~= "" then
      table.insert(boxes, box_from_str(str))
    end
  end

  while pos <= len do
    local ch = s:sub(pos, pos)
    if ch == "\\" then
      local cmd = s:match("^\\([%a]+)", pos)
      if cmd then
        pos = pos + 1 + #cmd
        if cmd == "left" or cmd == "right" then
          -- Consume following delimiter token
          while pos <= len and s:sub(pos, pos):match("%s") do
            pos = pos + 1
          end
          if pos <= len then
            local d = s:sub(pos, pos)
            if d == "\\" then
              local d2 = s:sub(pos + 1, pos + 1)
              push_str(SYMBOLS[d2] or d2)
              pos = pos + 2
            elseif d == "." then
              pos = pos + 1
            else
              push_str(d)
              pos = pos + 1
            end
          end
        elseif cmd == "text" or cmd == "mathrm" or cmd == "mathbf" or cmd == "mathit" or cmd == "operatorname" then
          local inner
          inner, pos = read_arg(s, pos)
          local cleaned = inner:gsub("\\([_%%$&#{}])", "%1")
          push_str(cleaned)
        elseif cmd == "frac" or cmd == "dfrac" or cmd == "tfrac" then
          local num_raw, den_raw
          num_raw, pos = read_arg(s, pos)
          den_raw, pos = read_arg(s, pos)
          if is_block then
            local num_b = render_ast(num_raw, false)
            local den_b = render_ast(den_raw, false)
            local w = math.max(num_b.width, den_b.width, 3) + 2
            local num_s = center_str(num_b.lines[1] or "", w)
            local bar_s = string.rep("─", w)
            local den_s = center_str(den_b.lines[1] or "", w)
            table.insert(boxes, { lines = { num_s, bar_s, den_s }, width = w, baseline = 2 })
          else
            local num_s = render_ast(num_raw, false).lines[1] or ""
            local den_s = render_ast(den_raw, false).lines[1] or ""
            if num_s:find("%s") then
              num_s = "(" .. num_s .. ")"
            end
            if den_s:find("%s") then
              den_s = "(" .. den_s .. ")"
            end
            push_str(num_s .. " / " .. den_s)
          end
        elseif cmd == "sqrt" then
          local inner
          inner, pos = read_arg(s, pos)
          local rendered = render_ast(inner, false).lines[1] or ""
          if disp_w(rendered) <= 1 then
            push_str("√" .. rendered)
          else
            push_str("√(" .. rendered .. ")")
          end
        elseif ACCENTS[cmd] then
          local inner
          inner, pos = read_arg(s, pos)
          local rendered = render_ast(inner, false).lines[1] or ""
          if rendered ~= "" then
            local chars = vim.fn.split(rendered, "\\zs")
            chars[1] = chars[1] .. ACCENTS[cmd]
            push_str(table.concat(chars))
          end
        elseif BIG_OPS[cmd] and is_block then
          local sym = BIG_OPS[cmd]
          local sub_s, sup_s = nil, nil
          -- Parse optional _sub and ^sup in either order
          for _ = 1, 2 do
            while pos <= len and s:sub(pos, pos):match("%s") do
              pos = pos + 1
            end
            local nxt = s:sub(pos, pos)
            if nxt == "_" and not sub_s then
              local raw
              raw, pos = read_arg(s, pos + 1)
              sub_s = render_ast(raw, false).lines[1] or ""
            elseif nxt == "^" and not sup_s then
              local raw
              raw, pos = read_arg(s, pos + 1)
              sup_s = render_ast(raw, false).lines[1] or ""
            else
              break
            end
          end
          if sub_s or sup_s then
            local w = math.max(3, disp_w(sub_s or ""), disp_w(sup_s or "")) + 2
            table.insert(boxes, {
              lines = {
                center_str(sup_s or "", w),
                center_str(sym, w),
                center_str(sub_s or "", w),
              },
              width = w,
              baseline = 2,
            })
          else
            push_str(sym)
          end
        elseif SYMBOLS[cmd] then
          push_str(SYMBOLS[cmd])
        else
          push_str(cmd)
        end
      else
        -- Single-character escaped symbol like \_, \%, \{, \,
        local esc = s:sub(pos + 1, pos + 1)
        push_str(SYMBOLS[esc] or esc)
        pos = pos + 2
      end
    elseif ch == "_" or ch == "^" then
      local arg
      arg, pos = read_arg(s, pos + 1)
      local rendered = render_ast(arg, false).lines[1] or ""
      if ch == "_" then
        push_str(to_script(rendered, SUBSCRIPTS, "_"))
      else
        push_str(to_script(rendered, SUPERSCRIPTS, "^"))
      end
    elseif ch == "{" or ch == "}" then
      pos = pos + 1
    elseif ch:match("%s") then
      -- Collapse consecutive whitespace to a single space
      while pos <= len and s:sub(pos, pos):match("%s") do
        pos = pos + 1
      end
      push_str(" ")
    else
      push_str(ch)
      pos = pos + 1
    end
  end

  local result = concat_boxes(boxes)
  for i, l in ipairs(result.lines) do
    result.lines[i] = l:gsub("%s+$", "")
  end
  return result
end

---Render a LaTeX math expression into a clean single-line Unicode string.
---@param latex string
---@return string
function M.render_inline(latex)
  local box = render_ast(vim.trim(latex or ""), false)
  local s = vim.trim(box.lines[1] or "")
  -- Normalize spaces around punctuation
  s = s:gsub("%s+,", ","):gsub("%(%s+", "("):gsub("%s+%)", ")")
  return s
end

---Render a LaTeX display math expression (`$$...$$`) into 2D Unicode lines.
---@param latex string
---@return string[]
function M.render_block(latex)
  local box = render_ast(vim.trim(latex or ""), true)
  local out = {}
  for _, l in ipairs(box.lines) do
    table.insert(out, l)
  end
  return out
end

return M
