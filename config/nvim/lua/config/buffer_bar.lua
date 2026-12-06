-- Which buffers are open and which split shows which: buffer tabs centred on
-- the top row with the working directory at its left, and a name on each
-- split. Needs config.mini (mini.nvim on the runtime path, MiniIcons).

local api = vim.api

-- mini.tabline marks a modified buffer by highlight group only.
require('mini.tabline').setup {
  format = function(buf, label)
    local tab = MiniTabline.default_format(buf, label)
    return vim.bo[buf].modified and tab .. '● ' or tab
  end,
}

-- Themes draw the current tab and a tab shown in another split alike (both
-- link to TabLineSel). Three levels instead, taken from the active theme:
-- current in the Normal-mode accent, shown in another split, hidden. Split
-- names reuse the first two.
local function highlights()
  local function color(group, key) return api.nvim_get_hl(0, { name = group, link = false })[key] end
  local levels = {
    Current = { fg = color('MiniStatuslineModeNormal', 'bg'), bold = true },
    Visible = { fg = color('Normal', 'fg') },
    Hidden = { fg = color('TabLine', 'fg') },
  }
  for state, hl in pairs(levels) do
    api.nvim_set_hl(0, 'MiniTabline' .. state, hl)
    api.nvim_set_hl(0, 'MiniTablineModified' .. state, hl)
  end
end
highlights()
local group = api.nvim_create_augroup('buffer-bar', { clear = true })
api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })

--- Renders 'tabline': the working directory, then mini.tabline's tabs.
---@return string
function _G.Tabline()
  local tabs = MiniTabline.make_tabline_string()
  local room = vim.o.columns - api.nvim_eval_statusline(tabs, { use_tabline = true }).width
  local cwd = vim.fn.getcwd()
  local from_home = vim.fn.fnamemodify(cwd, ':~')
  local icon = MiniIcons.get('directory', cwd)
  -- The longest form of the directory that fits beside the tabs; none when
  -- the tabs fill the row.
  for _, path in ipairs { from_home, vim.fn.pathshorten(from_home), vim.fn.fnamemodify(cwd, ':t') } do
    local dir = (' %s %s '):format(icon, path)
    local width = api.nvim_strwidth(dir)
    if width <= room then
      -- The directory's width again on the right puts the tabs at the centre
      -- of the screen; without room for it they sit mid-way in what is left.
      local balance = 2 * width <= room and (' '):rep(width) or ''
      return '%#TabLine#' .. dir:gsub('%%', '%%%%') .. '%#MiniTablineFill#%=' .. tabs .. '%=' .. balance
    end
  end
  return tabs
end
vim.o.tabline = '%!v:lua.Tabline()'
api.nvim_create_autocmd('DirChanged', { group = group, callback = function() vim.cmd.redrawtabline() end })

--- Renders a split's 'winbar': its file as a path from the working
--- directory, in its tab's colour. While 'winbar' is evaluated the drawn
--- window is current and g:actual_curwin holds the focused one.
---@return string
function _G.SplitName()
  local name = api.nvim_buf_get_name(0)
  local focused = tostring(api.nvim_get_current_win()) == tostring(vim.g.actual_curwin)
  local hl = focused and '%#MiniTablineCurrent#' or '%#MiniTablineVisible#'
  if name == '' then return hl .. ' [No Name]%( %m%)' end
  local label = vim.fn.fnamemodify(name, ':~:.'):gsub('%%', '%%%%')
  return ('%s %s %s%%( %%m%%)'):format(hl, MiniIcons.get('file', name), label)
end

local split_name = '%{%v:lua.SplitName()%}'
local function name_splits()
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local is_file = vim.bo[api.nvim_win_get_buf(win)].buftype == '' and api.nvim_win_get_config(win).relative == ''
    local current = vim.wo[win].winbar
    -- A split opened from a named one inherits the name: the terminal below
    -- the code would carry it. Other owners of 'winbar' (dap-view) are left
    -- alone.
    if is_file and current == '' then vim.wo[win][0].winbar = split_name end
    if not is_file and current == split_name then vim.wo[win][0].winbar = '' end
  end
end
-- Scheduled: a window opened without entering it has its buffer by then.
api.nvim_create_autocmd({ 'BufWinEnter', 'WinEnter', 'WinNew', 'TermOpen' }, { group = group, callback = vim.schedule_wrap(name_splits) })
