-- The status line, in powerline blocks:
--   mode > working directory > branch, diff counts, diagnostics, LSP ... < file type < position
-- mini.statusline supplies the mode, branch and search count, and redraws on
-- LSP and diagnostic changes. Every colour is taken from the active theme, so
-- a theme needs no groups of its own for this. Needs config.mini (mini.nvim
-- on the runtime path, MiniIcons) and the theme (config.colorscheme).

local api = vim.api
local statusline = require 'mini.statusline'

local MODES = { 'Normal', 'Insert', 'Visual', 'Replace', 'Command', 'Other' }
-- Block ends, from the powerline range kitty maps to the Nerd Font.
local RIGHT, LEFT = '\u{e0b0}', '\u{e0b2}'
local SIGNS = {
  { 'ERROR', 'Error', '\u{f057} ' },
  { 'WARN', 'Warn', '\u{f071} ' },
  { 'INFO', 'Info', '\u{f05a} ' },
  { 'HINT', 'Hint', '\u{f0335} ' },
}
local DIFF = { { 'added', 'Add', '+' }, { 'changed', 'Change', '~' }, { 'removed', 'Delete', '-' } }

-- `alpha` of `fg` over `bg`, as config.colorscheme's tint, on the numbers
-- nvim_get_hl returns.
local function tint(fg, bg, alpha)
  local out = 0
  for shift = 16, 0, -8 do
    local a, b = bit.band(bit.rshift(fg, shift), 255), bit.band(bit.rshift(bg, shift), 255)
    out = out * 256 + math.floor(a * alpha + b * (1 - alpha) + 0.5)
  end
  return out
end

-- Per mode: the block beside the mode block (the mode's accent at 22% over
-- the bar) and the three block ends around it. Then the diff and diagnostic
-- colours on the bar's background, and a dim one: the text at 60%, because
-- Bearded's own dim grey (TabLine, Comment) is 2.7:1 on the bar.
local function highlights()
  local function hl(name) return api.nvim_get_hl(0, { name = name, link = false }) end
  local function set(name, fg, bg) api.nvim_set_hl(0, 'Stl' .. name, { fg = fg, bg = bg }) end
  local text = hl('StatusLine').fg or hl('Normal').fg or 0xffffff
  local bar = hl('StatusLine').bg or hl('Normal').bg or 0
  for _, mode in ipairs(MODES) do
    local accent = hl('MiniStatuslineMode' .. mode).bg or text
    local mid = tint(accent, bar, 0.22)
    set('Mid' .. mode, text, mid)
    set('ModeEnd' .. mode, accent, mid)
    set('MidEnd' .. mode, mid, bar)
    set('ModeEndBar' .. mode, accent, bar)
  end
  set('Dim', tint(text, bar, 0.6), bar)
  local sources = { Add = 'GitSignsAdd', Change = 'GitSignsChange', Delete = 'GitSignsDelete' }
  for _, sign in ipairs(SIGNS) do
    sources[sign[2]] = 'Diagnostic' .. sign[2]
  end
  for name, source in pairs(sources) do
    set(name, hl(source).fg or text, bar)
  end
end
highlights()
local group = api.nvim_create_augroup('statusline', { clear = true })
api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
-- Nothing else redraws the line when a recording starts or stops. Scheduled:
-- during RecordingLeave reg_recording() still names the register.
api.nvim_create_autocmd({ 'RecordingEnter', 'RecordingLeave' }, { group = group, callback = vim.schedule_wrap(function() vim.cmd.redrawstatus() end) })

-- The working directory from home, its folders cut to initials in a narrow
-- window.
local function cwd()
  local dir = vim.fn.getcwd()
  local path = vim.fn.fnamemodify(dir, ':~')
  if statusline.is_truncated(140) then path = vim.fn.pathshorten(path) end
  return MiniIcons.get('directory', dir) .. ' ' .. path:gsub('%%', '%%%%')
end

-- `+3 ~1 -2` in the gutter signs' colours; nothing for a clean file.
local function diff()
  local counts, parts = vim.b.gitsigns_status_dict or {}, {}
  for _, item in ipairs(DIFF) do
    local n = counts[item[1]] or 0
    if n > 0 then parts[#parts + 1] = ('%%#Stl%s#%s%d'):format(item[2], item[3], n) end
  end
  return table.concat(parts, ' ')
end

local function diagnostics()
  if not vim.diagnostic.is_enabled { bufnr = 0 } then return '' end
  local counts, parts = vim.diagnostic.count(0), {}
  for _, sign in ipairs(SIGNS) do
    local n = counts[vim.diagnostic.severity[sign[1]]] or 0
    if n > 0 then parts[#parts + 1] = ('%%#Stl%s#%s%d'):format(sign[2], sign[3], n) end
  end
  return table.concat(parts, ' ')
end

-- Attached LSP client names, then the debugger's state (`Stopped at line
-- 16`, `Running`) while a session exists. dap.status() keeps returning the
-- last progress message after the session ends, hence the session guard.
local function lsp()
  local names = {}
  for _, client in ipairs(vim.lsp.get_clients { bufnr = 0 }) do
    names[#names + 1] = client.name
  end
  local text = #names > 0 and ('\u{f013} ' .. table.concat(names, ' ')) or ''
  local dap = package.loaded.dap
  if dap and dap.session() then text = text .. '  ' .. dap.status():gsub('%%', '%%%%') end
  return text
end

-- The file type, and the encoding and line endings only when they are not
-- utf-8 and unix.
local function fileinfo()
  local filetype = vim.bo.filetype
  if filetype == '' then return '' end
  local out = MiniIcons.get('filetype', filetype) .. ' ' .. filetype
  if statusline.is_truncated(120) or vim.bo.buftype ~= '' then return out end
  local encoding, format = vim.bo.fileencoding, vim.bo.fileformat
  if (encoding ~= '' and encoding ~= 'utf-8') or format ~= 'unix' then out = ('%s %s[%s]'):format(out, encoding, format) end
  return out
end

local function active()
  local mode, mode_hl = statusline.section_mode { trunc_width = 120 }
  local recording = vim.fn.reg_recording()
  if recording ~= '' then
    mode, mode_hl = 'REC @' .. recording, 'MiniStatuslineModeReplace'
  end
  -- <leader>wz (config.ui) zooms into a tab page and marks it.
  if vim.t.zoomed then mode = mode .. ' │ ZOOM' end
  local name = mode_hl:sub(#'MiniStatuslineMode' + 1)
  local narrow = statusline.is_truncated(75)

  local parts = {
    ('%%#%s# %s %%#StlModeEnd%s#%s'):format(mode_hl, mode, name, RIGHT),
    ('%%#StlMid%s# %s %%#StlMidEnd%s#%s'):format(name, cwd(), name, RIGHT),
  }
  local function on_bar(hl, text)
    if text ~= '' then parts[#parts + 1] = ('%%#%s# %s'):format(hl, text) end
  end
  on_bar('StatusLine', statusline.section_git { trunc_width = 40 })
  if not narrow then
    on_bar('StatusLine', diff())
    on_bar('StatusLine', diagnostics())
    on_bar('StlDim', lsp())
  end
  -- A file's name is on its split (config.split_name), so only special
  -- buffers (terminal, panels), which have no split name, are named here.
  parts[#parts + 1] = '%#StatusLine#%<' .. (vim.bo.buftype ~= '' and ' %t%( %M%)' or '%( %R%)') .. '%= '

  local file = fileinfo()
  if file ~= '' then
    parts[#parts + 1] = ('%%#StlMidEnd%s#%s%%#StlMid%s# %s %%#StlModeEnd%s#%s'):format(name, LEFT, name, file, name, LEFT)
  else
    parts[#parts + 1] = ('%%#StlModeEndBar%s#%s'):format(name, LEFT)
  end
  local search = statusline.section_searchcount { trunc_width = 75 }
  parts[#parts + 1] = ('%%#%s# %s%%2l:%%-2v %%P '):format(mode_hl, search ~= '' and (search .. '  ') or '')
  return table.concat(parts)
end

statusline.setup { use_icons = true, content = { active = active } }
