-- mini.icons mocks nvim-web-devicons, which telescope resolves on first use,
-- so this module loads before telescope.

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
-- Used for backwards compatibility with plugins that require `nvim-web-devicons` (e.g. telescope.nvim)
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

local statusline = require 'mini.statusline'

-- The working directory from home, its folders cut to initials in a narrow
-- window.
local function section_cwd(args)
  local cwd = vim.fn.getcwd()
  local path = vim.fn.fnamemodify(cwd, ':~')
  if statusline.is_truncated(args.trunc_width) then path = vim.fn.pathshorten(path) end
  return MiniIcons.get('directory', cwd) .. ' ' .. path:gsub('%%', '%%%%')
end

-- mini.statusline's default content with the working directory added
-- between the mode and the git branch.
local function active()
  local mode, mode_hl = statusline.section_mode { trunc_width = 120 }
  local cwd = section_cwd { trunc_width = 140 }
  local git = statusline.section_git { trunc_width = 40 }
  local diff = statusline.section_diff { trunc_width = 75 }
  local diagnostics = statusline.section_diagnostics { trunc_width = 75 }
  local lsp = statusline.section_lsp { trunc_width = 75 }
  local filename = statusline.section_filename { trunc_width = 140 }
  local fileinfo = statusline.section_fileinfo { trunc_width = 120 }
  local location = statusline.section_location { trunc_width = 75 }
  local search = statusline.section_searchcount { trunc_width = 75 }
  return statusline.combine_groups {
    { hl = mode_hl, strings = { mode } },
    { hl = 'MiniStatuslineDevinfo', strings = { cwd, git, diff, diagnostics, lsp } },
    '%<',
    { hl = 'MiniStatuslineFilename', strings = { filename } },
    '%=',
    { hl = 'MiniStatuslineFileinfo', strings = { fileinfo } },
    { hl = mode_hl, strings = { search, location } },
  }
end
statusline.setup { use_icons = true, content = { active = active } }

---@diagnostic disable-next-line: duplicate-set-field
statusline.section_location = function() return '%2l:%-2v %P' end

-- A file's name is on its split (config.split_name), so only
-- special buffers (terminal, panels), which get neither, are named here.
---@diagnostic disable-next-line: duplicate-set-field
statusline.section_filename = function() return vim.bo.buftype ~= '' and '%t%( %M%)' or '%( %R%)' end

-- Attached LSP client names, then the debugger's state (`Stopped at line
-- 16`, `Running`) while a session exists. dap.status() keeps returning the
-- last progress message after the session ends, hence the session guard.
---@diagnostic disable-next-line: duplicate-set-field
statusline.section_lsp = function()
  local parts = {}
  for _, c in ipairs(vim.lsp.get_clients { bufnr = 0 }) do
    parts[#parts + 1] = c.name
  end
  local text = #parts > 0 and (' ' .. table.concat(parts, ' ')) or ''
  local dap = package.loaded.dap
  if dap and dap.session() then text = text .. '  ' .. dap.status():gsub('%%', '%%%%') end
  return text
end
