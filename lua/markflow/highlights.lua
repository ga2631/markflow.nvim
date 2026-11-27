local config = require("markflow.config")

local M = {}

function M.apply()
  local hl = config.get().highlights

  -- Headings H1-H6
  for i, h in ipairs(hl.headings) do
    vim.api.nvim_set_hl(0, "MarkFlowH" .. i, { fg = h.fg, bold = true })
    vim.api.nvim_set_hl(0, "MarkFlowH" .. i .. "Bg", { fg = h.fg, bg = h.bg, bold = true })
    vim.api.nvim_set_hl(0, "MarkFlowH" .. i .. "Border", { fg = h.bg })
    vim.api.nvim_set_hl(0, "@markup.heading." .. i .. ".markdown", { fg = h.fg, bold = true })
  end

  -- Unified GitHub Dark code blocks & non-italic inline code pills
  local code_bg = hl.code_bg
  vim.api.nvim_set_hl(0, "MarkFlowCode", { bg = code_bg })
  vim.api.nvim_set_hl(0, "MarkFlowCodeBorder", { fg = "#30363D", bg = code_bg })
  vim.api.nvim_set_hl(0, "MarkFlowCodeLanguage", { fg = hl.code_lang_fg, bg = code_bg, bold = false })
  vim.api.nvim_set_hl(0, "MarkFlowCodeInline", { fg = hl.code_inline_fg, bg = hl.code_inline_bg, italic = false })
  vim.api.nvim_set_hl(0, "@markup.raw.markdown_inline", {
    fg = hl.code_inline_fg,
    bg = hl.code_inline_bg,
    italic = false,
  })

  -- Pipe tables & horizontal rules
  vim.api.nvim_set_hl(0, "MarkFlowTableBorder", { fg = hl.table_border_fg })
  vim.api.nvim_set_hl(0, "MarkFlowTableHead", { fg = hl.table_head_fg, bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowRule", { fg = "#30363D" })

  -- Lists & Checkboxes
  vim.api.nvim_set_hl(0, "MarkFlowBullet", { fg = "#58A6FF", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowCheckboxUnchecked", { fg = "#8B949E" })
  vim.api.nvim_set_hl(0, "MarkFlowCheckboxChecked", { fg = "#3FB950", bold = true })

  -- Callouts
  vim.api.nvim_set_hl(0, "MarkFlowInfo", { fg = "#58A6FF", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowSuccess", { fg = "#3FB950", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowHint", { fg = "#BC8CFF", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowWarn", { fg = "#E3B341", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowError", { fg = "#FB7185", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowQuote", { fg = "#8B949E" })

  -- Math / LaTeX rendering ($...$ and $$...$$)
  vim.api.nvim_set_hl(0, "MarkFlowMathInline", { fg = "#D2A8FF" })
  vim.api.nvim_set_hl(0, "MarkFlowMathBlock", { fg = "#E6EDF3", bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowMathBorder", { fg = "#FB7185", bold = true })

  -- Graphics status, errors & Unicode diagram viewer
  vim.api.nvim_set_hl(0, "MarkFlowGraphicStatus", { fg = "#8B949E", italic = true })
  vim.api.nvim_set_hl(0, "MarkFlowGraphicError", { fg = "#FB7185", italic = true })
  vim.api.nvim_set_hl(0, "MarkFlowDiagramLine", { fg = hl.diagram_line_fg or "#FB7185" })
  vim.api.nvim_set_hl(0, "MarkFlowDiagramSecondary", { fg = hl.diagram_secondary_fg or "#8B949E" })
  vim.api.nvim_set_hl(0, "MarkFlowDiagramInnerArrow", { fg = hl.diagram_inner_arrow_fg or "#E6EDF3" })
  vim.api.nvim_set_hl(0, "MarkFlowDiagramText", { fg = hl.diagram_text_fg or "#E6EDF3", bold = true })

  -- Transparent ToC sidebar (matches Ghostty glass blur)
  vim.api.nvim_set_hl(0, "MarkFlowTocNormal", { bg = "NONE" })
  vim.api.nvim_set_hl(0, "MarkFlowTocLine", { fg = hl.toc_active_fg, bg = hl.toc_active_bg, bold = true })
  vim.api.nvim_set_hl(0, "MarkFlowTocGuide", { fg = hl.toc_guide_fg })
end

function M.setup()
  M.apply()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("markflow_highlights", { clear = true }),
    callback = M.apply,
  })
end

return M
