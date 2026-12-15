-- <leader>mr swaps the window between source and reading view; every heading level shares one band;
-- <leader>mp asks mpls for the browser preview and <leader>mg starts go-grip, from either view.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
vim.g.mapleader = ' '
dofile 'config/nvim/lua/config/markdown_reading.lua'
vim.cmd.edit(vim.fn.fnameescape(vim.fn.tempname() .. '.md'))
vim.api.nvim_buf_set_lines(0, 0, -1, false, { '# One', '', '## Two', '', 'text' })
vim.bo.filetype = 'markdown'
local source, win, wins = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win(), #vim.api.nvim_list_wins()

assert(vim.fn.maparg(' ms', 'n') == '', '<leader>ms is still mapped')

-- The browser keys, with the server, the job and the browser faked.
local asked, started, opened = {}, {}, {}
vim.lsp.get_clients = function(filter)
  assert(filter.name == 'mpls')
  return { { exec_cmd = function(_, cmd) asked[#asked + 1] = cmd.command end } }
end
vim.fn.jobstart = function(cmd, opts)
  started[#started + 1] = cmd
  opts.on_stderr(1, { '🚀 Starting server: http://localhost:51290/one.md', '' })
  return #started
end
vim.fn.jobstop = function() end
vim.system = function(cmd) opened[#opened + 1] = cmd[#cmd] end
vim.ui.open = function(url) opened[#opened + 1] = url end
local function browser_keys(view)
  vim.cmd.normal ' mp'
  assert(asked[#asked] == 'open-preview', '<leader>mp did not ask mpls for the preview from the ' .. view)
  local runs = #started
  vim.cmd.normal ' mg'
  assert(#started == runs + 1, '<leader>mg did not start go-grip from the ' .. view)
  assert(started[#started][#started[#started]] == vim.api.nvim_buf_get_name(source), '<leader>mg did not pass the source file from the ' .. view)
  assert(opened[#opened] == 'http://localhost:51290/one.md', '<leader>mg did not open the URL go-grip printed')
end
browser_keys 'source'

vim.cmd.normal ' mr'
local rendered = vim.api.nvim_get_current_buf()
assert(vim.api.nvim_get_current_win() == win and #vim.api.nvim_list_wins() == wins, '<leader>mr opened a new window')
assert(rendered ~= source and vim.b[rendered].md_render, '<leader>mr did not swap in the reading view')
assert(not require('md-render.text_size').config().enabled, 'headings are scaled')
local function hl(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end
for level = 2, 6 do
  assert(vim.deep_equal(hl('MdRenderH' .. level), hl 'MdRenderH1'), 'heading level ' .. level .. ' has its own colour')
end
browser_keys 'reading view'

vim.cmd.normal ' mr'
assert(vim.api.nvim_get_current_buf() == source, '<leader>mr did not swap back to the source')
print 'PASS: <leader>mr toggles the reading view with one heading band; <leader>mp and <leader>mg work from both views'
