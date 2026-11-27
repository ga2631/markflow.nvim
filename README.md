# markflow.nvim

All-in-one, zero-dependency Markdown renderer for Neovim (`>= 0.10`) with **GitHub Dark** styling, rounded Unicode pipe tables, interactive transparent Table of Contents, and **native Kitty Graphics Protocol** inline Mermaid diagrams (`mmdc` + SHA-256 cache + pure-Lua PNG IHDR reader — no `snacks.image`, no `image.nvim`, no `imagemagick`).

## Features

- **GitHub Dark Heading Banners (`H1`–`H6`)**: Full-width colored banners, graduated left accent bars (`▌ ▍ ▎ ▏`), and virtual top/bottom borders (`▄`/`▀`) on H1/H2.
- **Rounded Pipe Tables**: Unicode box-drawing borders (`╭─┬─╮`, `├─┼─┤`, `╰─┴─╯`) with padded, aligned cells.
- **Code Blocks & Inline Pills**: Unified `#1B2028` code background, thin border, language header, and non-italic inline code pills (`#79C0FF`).
- **Callouts, Checkboxes & Bullets**: GitHub alerts (`[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, `[!CAUTION]`), `☐ `/`☑ ` checkboxes, and nested bullets (`●`, `○`, `◆`, `◇`).
- **Smart `anti_conceal`**: Reveals raw Markdown on the cursor row in both Normal and Insert modes while keeping code block backgrounds intact.
- **Table of Contents**: Transparent ToC sidebar (`:MarkFlowToc`, designed for Ghostty glass blur) + in-file ToC generator/updater (`:MarkFlowTocInsert`).
- **Native Inline Mermaid Diagrams on Ghostty/Kitty**:
  - Uses Kitty Graphics Protocol **Unicode Placeholders (`U=1`)** inside `virt_lines` extmarks — smooth scrolling, zero floating-window overlap, automatic cleanup.
  - Pure Lua 24-byte PNG `IHDR` dimension parser (no ImageMagick).
  - Content-hash (`SHA-256`) PNG cache with in-flight async `mmdc` job deduplication.
- **Extensible Provider Architecture**: Shared graphics pipeline ready for Math/LaTeX (`lua/markflow/providers/math.lua`) or custom diagram providers via `require("markflow").register_provider(...)`.

## Installation (LazyVim)

```lua
return {
  {
    "ga2631/markflow.nvim", -- or dir = "~/Projects/markflow.nvim" for local development
    ft = { "markdown" },
    build = ":MarkFlowInstall",
    cmd = {
      "MarkFlowToggle",
      "MarkFlowEnable",
      "MarkFlowDisable",
      "MarkFlowRefresh",
      "MarkFlowToc",
      "MarkFlowTocInsert",
      "MarkFlowCacheClear",
      "MarkFlowCacheInfo",
      "MarkFlowInstall",
    },
    keys = {
      { "<leader>um", "<cmd>MarkFlowToggle<cr>", ft = "markdown", desc = "Toggle Markdown Render" },
      { "<leader>ut", "<cmd>MarkFlowToc<cr>", ft = "markdown", desc = "Toggle Markdown ToC" },
      { "<leader>mt", "<cmd>MarkFlowTocInsert<cr>", ft = "markdown", desc = "Insert/Update Markdown ToC" },
    },
    opts = {},
  },
}
```

## Commands

| Command | Description |
| :--- | :--- |
| `:MarkFlowToggle` | Toggle Markdown & diagram rendering |
| `:MarkFlowRefresh` | Clear placements and re-render current buffer |
| `:MarkFlowToc` | Toggle interactive transparent ToC sidebar |
| `:MarkFlowTocInsert` | Insert or update in-file Markdown ToC |
| `:MarkFlowInstall` | Install `@mermaid-js/mermaid-cli` (`mmdc`) locally |
| `:MarkFlowCacheInfo` | Display cached diagram count and disk size |
| `:MarkFlowCacheClear` | Clear all cached diagram PNGs |
| `:checkhealth markflow` | Verify Neovim, Ghostty/Kitty graphics, `mmdc`, and cache |

## Running Tests

```bash
nvim --headless -u tests/minimal_init.lua -l tests/run.lua
```
