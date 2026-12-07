-- The status line renders in every theme, with readable blocks. Installed plugins only.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
dofile 'config/nvim/lua/config/mini.lua'
dofile 'config/nvim/lua/config/statusline.lua'
vim.o.laststatus = 3
vim.o.columns = 200

local function luminance(color)
  local sum = 0
  for i, weight in ipairs { 0.2126, 0.7152, 0.0722 } do
    local value = math.floor(color / 256 ^ (3 - i)) % 256 / 255
    sum = sum + weight * (value <= 0.04045 and value / 12.92 or ((value + 0.055) / 1.055) ^ 2.4)
  end
  return sum
end
local function contrast(a, b)
  local x, y = luminance(a), luminance(b)
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05)
end
local function hl(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end
local function render() return vim.api.nvim_eval_statusline(vim.o.statusline, { highlights = true }) end

vim.cmd.edit 'config/nvim/init.lua'
vim.bo.filetype = 'lua' -- -u NONE detects none
vim.b.gitsigns_head = 'main'
vim.b.gitsigns_status_dict = { added = 3, changed = 1, removed = 2 }
vim.diagnostic.set(vim.api.nvim_create_namespace 'statusline-test', 0, {
  { lnum = 0, col = 0, message = 'e', severity = vim.diagnostic.severity.ERROR },
  { lnum = 1, col = 0, message = 'w', severity = vim.diagnostic.severity.WARN },
})

for _, name in ipairs { 'ayu-ink', 'ayu-neutral', 'void-neutral', 'void-ink', 'dark-2026', 'tango', 'coffee-sky', 'coffee-slate', 'coffee-light', 'bearded' } do
  if name == 'bearded' then dofile 'config/nvim/lua/config/colorscheme.lua' end
  vim.cmd.colorscheme(name)
  local bar = hl('StatusLine').bg or hl('Normal').bg or 0
  for _, mode in ipairs { 'Normal', 'Insert', 'Visual', 'Replace', 'Command', 'Other' } do
    local mid = hl('StlMid' .. mode)
    assert(contrast(mid.fg, mid.bg) >= 4.5, ('%s: the directory is %.2f on the %s block'):format(name, contrast(mid.fg, mid.bg), mode))
    -- The block must be told apart from the bar it sits on and from the mode block.
    assert(mid.bg ~= bar and mid.bg ~= hl('StlModeEnd' .. mode).fg, name .. ': the ' .. mode .. ' block has no colour of its own')
    assert(hl('StlMidEnd' .. mode).fg == mid.bg and hl('StlMidEnd' .. mode).bg == bar, name .. ': block end does not join the bar')
  end
  for _, part in ipairs { 'Add', 'Change', 'Delete', 'Error', 'Warn', 'Info', 'Hint', 'Dim' } do
    local value = hl('Stl' .. part)
    assert(value.bg == bar, name .. ': ' .. part .. ' is not on the bar')
    assert(contrast(value.fg, bar) >= 3, ('%s: %s is %.2f on the bar'):format(name, part, contrast(value.fg, bar)))
  end
  local line = render()
  for _, want in ipairs { 'Normal', 'main', '+3 ~1 %-2', '\u{f057} 1', '\u{f071} 1', 'lua' } do
    assert(line.str:find(want), name .. ': status line lacks ' .. want .. ': ' .. line.str)
  end
  assert(not line.str:find 'utf%-8', name .. ': the default encoding is shown')
end

-- A theme with none of the groups the colours come from still draws the line.
vim.cmd.colorscheme 'default'
assert(render().str:find 'Normal', 'the status line must render in a theme that defines no mini groups')

vim.cmd.colorscheme 'void-ink'
-- Width: the directory shortens under 140 columns, and the counts go under 75.
local full = vim.fn.fnamemodify(vim.fn.getcwd(), ':~')
assert(render().str:find(full, 1, true), 'a wide line must show the whole directory')
vim.o.columns = 120
assert(render().str:find(vim.fn.pathshorten(full), 1, true) and not render().str:find(full, 1, true), 'a narrow line must shorten the directory')
vim.o.columns = 70
assert(not render().str:find '+3', 'a 70-column line must drop the diff counts')
assert(render().width <= 70, 'a 70-column line must fit')
vim.o.columns = 200

-- A zoomed tab page says so; a file that is not utf-8/unix shows its encoding.
vim.t.zoomed = true
assert(render().str:find 'Normal │ ZOOM', 'a zoomed tab page must say ZOOM')
vim.t.zoomed = nil
vim.bo.fileformat = 'dos'
assert(render().str:find 'utf%-8%[dos%]', 'dos line endings must be shown')
vim.bo.fileformat = 'unix'

-- Special buffers are named; files are not (their split names them).
assert(not render().str:find 'init.lua', 'a file must not be named in the status line')
vim.cmd 'new'
vim.bo.buftype = 'nofile'
vim.api.nvim_buf_set_name(0, 'panel')
assert(render().str:find 'panel', 'a special buffer must be named')
print 'PASS: status line blocks are readable in every theme and shrink with the window'
