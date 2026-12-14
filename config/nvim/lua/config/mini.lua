-- Loads before config.picker, which uses mini.pick and mini.extra from here.

vim.pack.add { 'https://github.com/nvim-mini/mini.nvim' }

-- Folders mini.icons has no icon for, from the TypeScript projects; each is a
-- Material Design folder glyph, as VS Code's material-icon-theme draws them.
-- mini.icons already covers src, test, tests, docs, bin, build, lib and
-- node_modules.
require('mini.icons').setup {
  directory = {
    __tests__ = { glyph = '󱞊', hl = 'MiniIconsBlue' },
    assets = { glyph = '󰉏', hl = 'MiniIconsYellow' },
    config = { glyph = '󱁿', hl = 'MiniIconsCyan' },
    coverage = { glyph = '󱥾', hl = 'MiniIconsGrey' },
    dist = { glyph = '󰛫', hl = 'MiniIconsGrey' },
    e2e = { glyph = '󱞊', hl = 'MiniIconsBlue' },
    migrations = { glyph = '󰴋', hl = 'MiniIconsCyan' },
    modules = { glyph = '󰉓', hl = 'MiniIconsPurple' },
    prisma = { glyph = '󱋣', hl = 'MiniIconsCyan' },
    public = { glyph = '󰉏', hl = 'MiniIconsYellow' },
    scripts = { glyph = '󱧺', hl = 'MiniIconsYellow' },
    utils = { glyph = '󱧼', hl = 'MiniIconsYellow' },
  },
}
-- Used for backwards compatibility with plugins that require `nvim-web-devicons`
MiniIcons.mock_nvim_web_devicons()

require('mini.ai').setup {
  -- nvim 0.12 added built-in v_an/v_in for treesitter node selection, which
  -- conflicts with mini.ai's around_next/inside_next defaults. Remapped here
  -- to avoid the collision. See kickstart.nvim #1971. Not to kickstart's
  -- aa/ii: `a` is mini.ai's built-in argument textobject, so `aa` swallowed
  -- `daa` (delete an argument with its comma) as "around next".
  mappings = {
    around_next = 'aN',
    inside_next = 'iN',
  },
  n_lines = 500,
}

require('mini.surround').setup()

-- :bdelete also closes the buffer's window; this keeps the window and the
-- split layout, showing the alternate buffer there instead. <leader>b is the
-- breakpoint toggle, so a <leader>b… key would make it wait for a second key.
require('mini.bufremove').setup()
vim.keymap.set('n', '<leader>c', function() MiniBufremove.delete() end, { desc = '[C]lose buffer, keep the window' })

-- Records the files you visit; <leader>sv (config.picker) lists this
-- directory's by how often and how recently.
require('mini.visits').setup()

-- Hex colours like #22d3b1 get their own colour as background. TODO:, FIXME:,
-- HACK: and NOTE: are painted wherever they appear, not only in comments.
local hipatterns = require 'mini.hipatterns'
local function keyword(word, group) return { pattern = '%f[%w]()' .. word .. '():', group = group } end
hipatterns.setup {
  highlighters = {
    hex_color = hipatterns.gen_highlighter.hex_color(),
    fixme = keyword('FIXME', 'MiniHipatternsFixme'),
    hack = keyword('HACK', 'MiniHipatternsHack'),
    todo = keyword('TODO', 'MiniHipatternsTodo'),
    note = keyword('NOTE', 'MiniHipatternsNote'),
  },
}

-- A line down the indent scope the cursor is in. `ii`/`ai` select that scope
-- and `[i`/`]i` jump to its ends (the defaults).
require('mini.indentscope').setup { symbol = '│' }
-- md-render's reading view indents its text; a guide there is noise.
vim.api.nvim_create_autocmd('FileType', {
  pattern = 'md-render',
  callback = function(event) vim.b[event.buf].miniindentscope_disable = true end,
})

-- gS toggles the arguments under the cursor between one line and
-- several (its default key).
require('mini.splitjoin').setup()

-- <leader>j labels the visible spots and jumps to the one you type;
-- its default <CR> would shadow Enter in normal mode.
require('mini.jump2d').setup { mappings = { start_jumping = '<leader>j' } }

local files = require 'mini.files'
files.setup()
vim.keymap.set('n', '\\', function()
  if files.close() ~= nil then return end
  local path = vim.api.nvim_buf_get_name(0)
  files.open(vim.uv.fs_stat(path) and path or nil, false)
end, { desc = 'Toggle mini.files', silent = true })

-- Scroll only: kitty's cursor_trail already animates the cursor. Scrolls of up
-- to 3 lines (one wheel notch at 'mousescroll' ver:3, `j`/`k` against
-- 'scrolloff') stay instant. Steps are capped at 10 ms, under the 30 ms macOS
-- key repeat, so a held key never scrolls from a half-finished view (`:h
-- MiniAnimate.config.scroll`); long jumps still take 150 ms in total.
local animate = require 'mini.animate'
animate.setup {
  cursor = { enable = false },
  scroll = {
    timing = function(_, n) return math.min(150 / n, 10) end,
    subscroll = animate.gen_subscroll.equal { predicate = function(total_scroll) return total_scroll > 3 end },
  },
  resize = { enable = false },
  open = { enable = false },
  close = { enable = false },
}
