local M = {}

---@class MarkFlowConfig
M.defaults = {
  enabled = true,
  filetypes = { "markdown" },
  render_modes = true, -- render in all modes; anti_conceal reveals cursor line
  debounce_ms = 80,

  anti_conceal = {
    enabled = true,
    above = 0,
    below = 0,
    ignore = {
      code_background = true,
      sign = true,
      virtual_lines = false,
    },
  },

  win_options = {
    conceallevel = { default = 0, rendered = 2 },
    concealcursor = { default = "", rendered = "" },
    list = { default = true, rendered = false },
  },

  disable_indent_guides = true, -- disable snacks.indent / mini.indentscope / ibl in markdown buffers

  heading = {
    enabled = true,
    icons = { "▌ ", "▍ ", "▎ ", "▏ ", "▏ ", "▏ " },
    width = "full",
    border = { true, true, false, false, false, false },
    above = "▄",
    below = "▀",
  },

  pipe_table = {
    enabled = true,
    preset = "round",
    cell = "padded",
    border = {
      top_left = "╭",
      top_mid = "┬",
      top_right = "╮",
      mid_left = "├",
      mid_mid = "┼",
      mid_right = "┤",
      bot_left = "╰",
      bot_mid = "┴",
      bot_right = "╯",
      horizontal = "─",
      vertical = "│",
    },
  },

  code = {
    enabled = true,
    left_pad = 1,
    language_pad = 1,
    border = "thin",
    inline_pad = 1,
  },

  checkbox = {
    enabled = true,
    unchecked = { icon = "☐ ", highlight = "MarkFlowCheckboxUnchecked" },
    checked = { icon = "☑ ", highlight = "MarkFlowCheckboxChecked" },
  },

  bullet = {
    enabled = true,
    icons = { "●", "○", "◆", "◇" },
    highlight = "MarkFlowBullet",
  },

  callout = {
    enabled = true,
    items = {
      note = { raw = "[!NOTE]", rendered = "ℹ Note", highlight = "MarkFlowInfo" },
      tip = { raw = "[!TIP]", rendered = "✦ Tip", highlight = "MarkFlowSuccess" },
      important = { raw = "[!IMPORTANT]", rendered = "⚑ Important", highlight = "MarkFlowHint" },
      warning = { raw = "[!WARNING]", rendered = "⚠ Warning", highlight = "MarkFlowWarn" },
      caution = { raw = "[!CAUTION]", rendered = "✖ Caution", highlight = "MarkFlowError" },
    },
  },

  math = {
    enabled = true,
    inline_kitty = true, -- render $$...$$ inline with TeX-grade MathJax + Kitty t=d (0 PNG files on disk)
    color = "#E6EDF3",
    font_px = 26,
    scale = 2.2,
    max_rows = 8,
  },

  toc = {
    sidebar = {
      width = 34,
      min_width = 24,
      max_width = 40,
      position = "right", -- "right" | "left"
      transparent = true,
      guides = {
        mid_item = "├╴",
        last_item = "└╴",
        nested_top = "│ ",
        whitespace = "  ",
      },
      icon = "▎",
    },
    in_file = {
      marker = "-",
      start_comment = "<!-- markflow-toc-start -->",
      end_comment = "<!-- markflow-toc-end -->",
      max_level = 6,
    },
  },

  graphics = {
    enabled = true,
    inline = false, -- use floating window preview (:MarkFlowPreview / <leader>mp) by default
    protocol = "kitty", -- "kitty" (native Ghostty/Kitty Unicode Placeholders U=1)
    max_width_ratio = 0.96, -- fraction of window width
    max_height_ratio = 0.88, -- fraction of window height (fit entire diagram in view)
    max_cols = 160,
    max_rows = 80,
    fallback_cell_px = { width = 9, height = 18 },
    max_concurrent_jobs = 2,
    viewport_margin = 40,
    cache_dir = vim.fn.stdpath("cache") .. "/markflow",
    max_cache_files = 200,
  },

  providers = {
    mermaid = {
      enabled = true,
      cmd = nil, -- auto-detect: PATH "mmdc" -> stdpath("data")/markflow/node_modules/.bin/mmdc
      theme = "dark", -- "dark" | "default" | "forest" | "neutral"
      background = "transparent",
      scale = 2,
      width = 1400,
      font_size = "18px",
      padding = 8,
      debounce_ms = 500,
      hide_on_cursor = true, -- switch from diagram preview to raw code when cursor enters block
      conceal_source = true, -- show diagram by default; reveal raw mermaid code on cursor enter
      extra_args = {},
    },
    math = {
      enabled = false, -- extensible skeleton for future LaTeX/Typst math rendering
      cmd = nil,
      theme = "dark",
      scale = 2,
    },
  },

  highlights = {
    -- Vibrant GitHub Dark-harmonized palette (high contrast on transparent Ghostty background)
    headings = {
      { fg = "#FB7185", bg = "#3B121E" }, -- H1: Ruby Red
      { fg = "#3FB950", bg = "#122D21" }, -- H2: Green
      { fg = "#E3B341", bg = "#302612" }, -- H3: Gold
      { fg = "#BC8CFF", bg = "#251C3A" }, -- H4: Purple
      { fg = "#39C5CF", bg = "#132B30" }, -- H5: Cyan
      { fg = "#58A6FF", bg = "#162B47" }, -- H6: Blue
    },
    code_bg = "#1B2028",
    code_lang_fg = "#B1BAC4",
    code_inline_fg = "#79C0FF",
    code_inline_bg = "#21262D",
    table_border_fg = "#484F58",
    table_head_fg = "#E6EDF3",
    toc_active_fg = "#FB7185",
    toc_active_bg = "#3B121E",
    toc_guide_fg = "#484F58",
    diagram_line_fg = "#FB7185",
    diagram_secondary_fg = "#8B949E",
    diagram_inner_arrow_fg = "#E6EDF3",
    diagram_text_fg = "#E6EDF3",
  },
}

---@type MarkFlowConfig
M.options = vim.deepcopy(M.defaults)

---@param user_opts? table
---@return MarkFlowConfig
function M.setup(user_opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), user_opts or {})
  return M.options
end

---@return MarkFlowConfig
function M.get()
  return M.options
end

return M
