-- <leader>wz zooms into a tab page and comes back to the tab page it left. Installed plugins only.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
vim.g.mapleader = ' '
dofile 'config/nvim/lua/config/ui.lua'

local function zoom() vim.fn.maparg('<leader>wz', 'n', false, true).callback() end
local function tabs() return #vim.api.nvim_list_tabpages() end

vim.cmd.edit 'config/nvim/init.lua'
vim.cmd.vsplit()
local first = vim.api.nvim_get_current_tabpage()
vim.cmd.tabnew() -- a second tab page to the right: closing the zoom would land here
vim.api.nvim_set_current_tabpage(first)

zoom()
assert(tabs() == 3 and #vim.api.nvim_tabpage_list_wins(0) == 1, 'zoom must open the buffer alone in a new tab page')
assert(vim.t.zoomed, 'the zoomed tab page must be marked')
assert(Tabline():find 'init.lua %(zoom%)', 'the tab bar must label the zoomed tab page: ' .. Tabline())
zoom()
assert(tabs() == 2, 'the second press must close the zoomed tab page')
assert(vim.api.nvim_get_current_tabpage() == first, 'closing the zoom must return to the tab page it left')
assert(#vim.api.nvim_tabpage_list_wins(0) == 2 and not vim.t.zoomed, 'the splits underneath must be as they were')

-- The tab page it left is closed while zoomed: the zoom is then an ordinary tab page.
zoom()
vim.cmd.tabonly()
zoom()
assert(tabs() == 1 and not vim.t.zoomed, 'a zoom left as the only tab page must lose its mark, not close')
zoom()
assert(tabs() == 2 and vim.t.zoomed, 'and the next press must zoom again')
print 'PASS: zoom opens a marked tab page and returns to the one it left'
