-- <leader>c closes a buffer and keeps its window and the split layout. Installed plugins only.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
vim.g.mapleader = ' '
dofile 'config/nvim/lua/config/mini.lua'

local function close() vim.fn.maparg('<leader>c', 'n', false, true).callback() end
local function name(buf) return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf or 0), ':t') end

vim.cmd.edit 'config/nvim/init.lua'
vim.cmd.edit 'config/nvim/check.sh'
vim.cmd.vsplit()
local closing = vim.api.nvim_get_current_buf()
local win = vim.api.nvim_get_current_win()

close()
assert(#vim.api.nvim_list_wins() == 2, 'both windows of the split must stay')
assert(vim.api.nvim_get_current_win() == win, 'focus must stay in the same window')
assert(not vim.api.nvim_buf_is_valid(closing) or not vim.bo[closing].buflisted, 'the buffer must be closed')
for _, w in ipairs(vim.api.nvim_list_wins()) do
  assert(name(vim.api.nvim_win_get_buf(w)) == 'init.lua', 'both windows must fall back to the alternate buffer, saw ' .. name(vim.api.nvim_win_get_buf(w)))
end
print 'PASS: <leader>c closes the buffer and keeps the split'
