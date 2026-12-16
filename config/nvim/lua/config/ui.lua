vim.pack.add { 'https://github.com/NMAC427/guess-indent.nvim' }
require('guess-indent').setup {}

-- A dim guide at every indent level, across blank lines too. Its own scope is
-- off: mini.indentscope draws the cursor's scope over these (config/mini.lua)
-- and never draws the other levels (declined upstream, mini.nvim#99).
-- Whitespace is also the colour gen_zed_themes.py gives Zed's indent guides.
vim.pack.add { 'https://github.com/lukas-reineke/indent-blankline.nvim' }
require('ibl').setup {
  indent = { char = '│', tab_char = '│', highlight = 'Whitespace' },
  scope = { enabled = false },
  exclude = { filetypes = { 'md-render' } },
}

vim.pack.add { 'https://github.com/folke/which-key.nvim' }
require('which-key').setup {
  delay = 0,
  icons = { mappings = true },
  -- `expand` stays at its default 0, so the leader groups keep collapsing
  -- behind `+[D]ebug` and friends. Expanding them was tried and reverted:
  -- which-key anchors the popup at the bottom with `no_overlap = true`, so
  -- with the cursor low on screen all 62 leader mappings get squeezed into
  -- whatever rows are left under it and the popup turns into a scroller.
  -- `<leader>?` below is the place to read the whole chart.
  win = {
    -- `height.max` alone would not have helped. The popup is bottom-anchored
    -- and `check_overlap` (which-key/view.lua:486-502) rewrites the height
    -- to `lines - (cursor_row + 1)` whenever the popup would cover the
    -- cursor, after the max has already been applied. With the cursor eight
    -- rows off the bottom that is six rows, whatever the cap says.
    no_overlap = false,
    -- A fraction of the window rather than the classic preset's flat 25, so
    -- a taller terminal actually gets a taller chart. The remaining quarter
    -- keeps the lines around the cursor visible.
    height = { min = 4, max = 0.75 },
  },
  layout = {
    width = { min = 20, max = 50 },
    spacing = 3,
  },
  spec = {
    { '<leader>s', group = '[S]earch', mode = { 'n', 'v' } },
    { '<leader>t', group = '[T]oggle' },
    { '<leader>d', group = '[D]ebug', mode = { 'n', 'v' } },
    { '<leader>h', group = 'Git [H]unk', mode = { 'n', 'v' } },
    { '<leader>g', group = '[G]it diff', mode = { 'n', 'x' } },
    { '<leader>w', group = '[W]indow' },
    { '<leader>x', group = 'Scratch' },
    { '<leader>ws', group = '[S]wap' },
    { 'gr', group = 'LSP Actions', mode = { 'n' } },
  },
}

-- [[ smart-splits ]]
-- Directional window management: resize moves the divider in the pressed
-- direction from whichever side the cursor is on, instead of wider/narrower.
-- Alt+hjkl is owned by AeroSpace, so resize sits under <leader>w; <leader>wr opens which-key's Hydra mode so
-- hjkl can be tapped repeatedly until <Esc>.
-- v3 ships no multiplexer backends and detects none, so navigation stays
-- inside nvim; Rex panes keep their own keys.
vim.pack.add { { src = 'https://github.com/smart-splits-nvim/smart-splits.nvim', version = vim.version.range '3' } }
local splits = require 'smart-splits'
splits.setup {
  resize = { amount = 3 },
  move = { at_edge = 'stop' },
}
for key, dir in pairs { h = 'left', j = 'down', k = 'up', l = 'right' } do
  -- Insert and terminal mode too. Insert loses backspace on <C-h>, a new
  -- line on <C-j> and digraphs on <C-k> (blink's signature toggle there is
  -- off, config.completion); a program in a terminal loses all four, except
  -- the picker, which takes them back (config.picker).
  local lhs, move = '<C-' .. key .. '>', splits['move_cursor_' .. dir]
  vim.keymap.set({ 'n', 't' }, lhs, move, { desc = 'Focus window ' .. dir })
  -- Typing in a float (a picker's prompt) keeps the key: moving focus out of
  -- a picker's prompt would close it on <C-h>. An expr mapping may not
  -- change windows (textlock), so the move is scheduled.
  vim.keymap.set('i', lhs, function()
    if vim.api.nvim_win_get_config(0).relative ~= '' then return lhs end
    vim.schedule(move)
    return ''
  end, { expr = true, desc = 'Focus window ' .. dir })
  vim.keymap.set('n', '<leader>w' .. key, splits['resize_' .. dir], { desc = 'Resize ' .. dir })
  vim.keymap.set('n', '<leader>ws' .. key, splits['swap_buf_' .. dir], { desc = 'Swap buffer ' .. dir })
end
vim.keymap.set('n', '<leader>w=', '<C-w>=', { desc = 'Equalize windows' })
-- Split and close under <leader>w as well; the <C-w> forms still work.
vim.keymap.set('n', '<leader>wv', '<C-w>v', { desc = 'Split right' })
vim.keymap.set('n', '<leader>w-', '<C-w>s', { desc = 'Split below' })
vim.keymap.set('n', '<leader>wq', '<C-w>q', { desc = 'Close window' })
vim.keymap.set('n', '<leader>wo', '<C-w>o', { desc = 'Close [O]ther windows' })
-- Zoom opens the buffer alone in a new tab page and closes that page on the
-- second press, so the splits underneath keep their sizes. A tab page keeps
-- the split's name and the status line, which mini.misc's full-screen float
-- covered. The status line (config.statusline) and the tab's label say ZOOM.
vim.keymap.set('n', '<leader>wz', function()
  local origin = vim.t.zoomed
  if origin then
    vim.t.zoomed = nil
    if #vim.api.nvim_list_tabpages() > 1 then vim.cmd.tabclose() end
    -- :tabclose goes to the tab page on the right, not the one zoomed from.
    if vim.api.nvim_tabpage_is_valid(origin) then vim.api.nvim_set_current_tabpage(origin) end
    return
  end
  origin = vim.api.nvim_get_current_tabpage()
  vim.cmd 'tab split'
  vim.t.zoomed = origin
end, { desc = '[Z]oom window (toggle)' })
vim.keymap.set('n', '<leader>wr', function() require('which-key').show { keys = '<leader>w', loop = true } end, { desc = '[R]esize mode' })
vim.keymap.set('n', '<leader>?', '<Cmd>WhichKey<CR>', { desc = '[?] All keymaps' })

-- One label per tab page: the focused file's name. The default tabline
-- shortened whole paths.
local function tab_label(tab)
  local modified = false
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    modified = modified or vim.bo[vim.api.nvim_win_get_buf(win)].modified
  end
  local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(vim.api.nvim_tabpage_get_win(tab)))
  local label = name == '' and '[No Name]' or vim.fn.fnamemodify(name, ':t')
  -- <leader>wz opens the same file in a second tab page; say which one it is.
  return label:gsub('%%', '%%%%') .. (modified and ' +' or '') .. (vim.t[tab].zoomed and ' (zoom)' or '')
end

--- Renders 'tabline': clickable tabs labelled by file name.
---@return string
function _G.Tabline()
  local current = vim.api.nvim_get_current_tabpage()
  local parts = {}
  for index, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local hl = tab == current and '%#TabLineSel#' or '%#TabLine#'
    parts[#parts + 1] = ('%s%%%dT %s '):format(hl, index, tab_label(tab))
  end
  return table.concat(parts) .. '%#TabLineFill#%T'
end
vim.o.tabline = '%!v:lua.Tabline()'

-- Fold arrows between the line numbers and the text, as in VS Code. The
-- built-in 'foldcolumn' prints the nesting level (`2`, `3`) on every line of a
-- fold nested deeper than the column is wide; this marks a fold's first line
-- only. VS Code's default (showFoldingControls "mouseover") is copied too: a
-- closed fold's arrow always shows, open folds' arrows only while the mouse
-- is over that window's gutter. The Material chevrons are the small, centred
-- ones; the codicon pair fills the whole cell.
local ARROW_OPEN, ARROW_CLOSED = '\u{f0140}', '\u{f0142}'

---@type integer? window whose gutter is under the mouse
local hovered_gutter

local fold_levels = {
  ['v:lua.vim.lsp.foldexpr()'] = vim.lsp.foldexpr,
  ['v:lua.vim.treesitter.foldexpr()'] = vim.treesitter.foldexpr,
}

---@param lnum integer
---@return boolean
local function starts_fold(lnum)
  local fold_level = vim.wo.foldmethod == 'expr' and fold_levels[vim.wo.foldexpr]
  if fold_level then return tostring(fold_level(lnum)):sub(1, 1) == '>' end
  return vim.fn.foldlevel(lnum) > vim.fn.foldlevel(lnum - 1)
end

--- Renders 'statuscolumn': signs, the line number, then a clickable fold arrow.
--- Windows without line numbers (panels, terminals) keep the default columns.
---@return string
function _G.StatusColumn()
  if not (vim.wo.number or vim.wo.relativenumber) then return '%C%s' end
  local lnum, arrow = vim.v.lnum, ' '
  if vim.v.virtnum == 0 then
    if vim.fn.foldclosed(lnum) == lnum then
      arrow = '%#FoldColumn#' .. ARROW_CLOSED
    elseif hovered_gutter == vim.g.statusline_winid and starts_fold(lnum) then
      arrow = '%#FoldColumn#' .. ARROW_OPEN
    end
  end
  return '%s%=%l %@v:lua.StatusColumnFoldClick@' .. arrow .. '%T%* '
end

--- Click handler for the fold arrow: opens a closed fold, closes an open one
--- that starts on the clicked line, and ignores every other line.
function _G.StatusColumnFoldClick()
  local mouse = vim.fn.getmousepos()
  vim.api.nvim_win_call(mouse.winid, function()
    if vim.fn.foldclosed(mouse.line) ~= -1 then
      vim.cmd(mouse.line .. 'foldopen')
    elseif starts_fold(mouse.line) then
      vim.cmd(mouse.line .. 'foldclose')
    end
  end)
end
vim.o.statuscolumn = '%!v:lua.StatusColumn()'

-- Mouse movement reaches nvim only with 'mousemoveevent'; on_key sees it
-- without a mapping, so no mode's <MouseMove> is taken over.
vim.o.mousemoveevent = true
local MOUSE_MOVE = vim.keycode '<MouseMove>'
vim.on_key(function(key)
  if key ~= MOUSE_MOVE then return end
  local mouse = vim.fn.getmousepos()
  local info = mouse.winid ~= 0 and vim.fn.getwininfo(mouse.winid)[1]
  local hovered = info and mouse.wincol > 0 and mouse.wincol <= info.textoff and mouse.winid or nil
  if hovered == hovered_gutter then return end
  local previous = hovered_gutter
  hovered_gutter = hovered
  vim.schedule(function()
    for _, win in pairs { previous, hovered } do
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim__redraw { win = win, statuscolumn = true } end
    end
  end)
end, vim.api.nvim_create_namespace 'fold-arrow-hover')
