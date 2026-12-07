-- A name on each file split. With one status line for the whole screen
-- ('laststatus' 3) nothing else says which file a split shows. Needs
-- config.mini (MiniIcons) and the theme (config.colorscheme).

local api = vim.api

-- The focused split's name in the Normal-mode accent and the others in the
-- text colour, both taken from the active theme.
local function highlights()
  local function color(group, key) return api.nvim_get_hl(0, { name = group, link = false })[key] end
  api.nvim_set_hl(0, 'SplitNameFocused', { fg = color('MiniStatuslineModeNormal', 'bg'), bold = true })
  api.nvim_set_hl(0, 'SplitName', { fg = color('Normal', 'fg') })
end
highlights()
local group = api.nvim_create_augroup('split-name', { clear = true })
api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })

--- Renders a split's 'winbar': its file as a path from the working
--- directory. While 'winbar' is evaluated the drawn window is current and
--- g:actual_curwin holds the focused one.
---@return string
function _G.SplitName()
  local name = api.nvim_buf_get_name(0)
  local focused = tostring(api.nvim_get_current_win()) == tostring(vim.g.actual_curwin)
  local hl = focused and '%#SplitNameFocused#' or '%#SplitName#'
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
