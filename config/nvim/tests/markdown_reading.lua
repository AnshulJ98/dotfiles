-- <leader>mr swaps the window between source and reading view; every heading level shares one band;
-- <leader>mp asks mpls for the browser preview and <leader>mg starts go-grip, from either view;
-- <leader>mh opens the file's page in the site sites.txt lists for it.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
vim.g.mapleader = ' '
dofile 'config/nvim/lua/config/markdown_reading.lua'
local path = vim.fn.tempname() .. ' trial.md'
vim.fn.writefile({ '# On disk' }, path)
vim.cmd.edit(vim.fn.fnameescape(path))
vim.api.nvim_buf_set_lines(0, 0, -1, false, { '# One', '', '## Two', '', 'text' })
vim.bo.filetype = 'markdown'
local source, win, wins = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win(), #vim.api.nvim_list_wins()

assert(vim.fn.maparg(' ms', 'n') == '', '<leader>ms is still mapped')

-- Fake the external commands, including Rex: no real panes even inside Rex.
vim.env.REX_BLOCK = 'block:test'
local exepath = vim.fn.exepath
local d2_preview = false
vim.fn.exepath = function(name)
  if name == 'mdd-d2' then return d2_preview and '/trial bin/mdd-d2' or '' end
  if name == 'mdd' then return '/trial bin/mdd' end
  return exepath(name)
end
local asked, started, opened = {}, {}, {}
vim.lsp.get_clients = function(filter)
  if not (filter and filter.name == 'mpls') then return {} end -- Neovim 0.12 lists every client on exit
  return { { exec_cmd = function(_, cmd) asked[#asked + 1] = cmd.command end } }
end
vim.fn.jobstart = function(cmd, opts)
  started[#started + 1] = cmd
  opts.on_stderr(1, { '🚀 Starting server: http://localhost:51290/one.md', '' })
  return #started
end
vim.fn.jobstop = function() end
local split
vim.system = function(cmd)
  if cmd[1] == 'rex' then
    split = cmd
  else
    opened[#opened + 1] = cmd[#cmd]
  end
end
vim.ui.open = function(url) opened[#opened + 1] = url end
local function preview_keys(view)
  split = nil
  vim.cmd.normal ' md'
  assert(
    vim.deep_equal(split, { 'rex', 'split', '-b', 'block:test', '--shell=none', '--', '/trial bin/mdd', vim.api.nvim_buf_get_name(source) }),
    '<leader>md did not open the saved file next to the ' .. view
  )
  vim.cmd.normal ' mp'
  assert(asked[#asked] == 'open-preview', '<leader>mp did not ask mpls for the preview from the ' .. view)
  local runs = #started
  vim.cmd.normal ' mg'
  assert(#started == runs + 1, '<leader>mg did not start go-grip from the ' .. view)
  assert(started[#started][#started[#started]] == vim.api.nvim_buf_get_name(source), '<leader>mg did not pass the source file from the ' .. view)
  assert(opened[#opened] == 'http://localhost:51290/one.md', '<leader>mg did not open the URL go-grip printed')
end
preview_keys 'source'
d2_preview = true
vim.cmd.normal ' md'
assert(split[7] == '/trial bin/mdd-d2', '<leader>md did not prefer mdd-d2')
d2_preview = false

vim.cmd.normal ' mr'
local rendered = vim.api.nvim_get_current_buf()
assert(vim.api.nvim_get_current_win() == win and #vim.api.nvim_list_wins() == wins, '<leader>mr opened a new window')
assert(rendered ~= source and vim.b[rendered].md_render, '<leader>mr did not swap in the reading view')
assert(not require('md-render.text_size').config().enabled, 'headings are scaled')
local function hl(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end
for level = 2, 6 do
  assert(vim.deep_equal(hl('MdRenderH' .. level), hl 'MdRenderH1'), 'heading level ' .. level .. ' has its own colour')
end
preview_keys 'reading view'

vim.cmd.normal ' mr'
assert(vim.api.nvim_get_current_buf() == source, '<leader>mr did not swap back to the source')

local seen = #opened
vim.cmd.normal ' mh'
assert(#opened == seen, '<leader>mh opened something for a file with no sites.txt above it')
local root = vim.fs.normalize(vim.fn.tempname()) .. ' sites'
vim.fn.mkdir(root .. '/docs/src/02-Deep Dive', 'p')
root = vim.uv.fs_realpath(root) -- the Mac's temp folder is behind a symlink, which the buffer name resolves
vim.fn.writefile({ '# children first', '  docs/src docs/site.html', '. index.html' }, root .. '/sites.txt')
vim.fn.writefile({ '<html></html>' }, root .. '/index.html')
local function page(rel)
  vim.fn.writefile({ '# Page' }, root .. '/' .. rel)
  vim.cmd.edit(vim.fn.fnameescape(root .. '/' .. rel))
  vim.bo.filetype = 'markdown'
  vim.cmd.normal ' mh'
  return opened[#opened]
end
local child = 'docs/src/02-Deep Dive/10_My Page.md'
page(child)
assert(#opened == seen, '<leader>mh opened a missing site or fell back to the parent')
vim.fn.writefile({ '<html></html>' }, root .. '/docs/site.html')
local nested = page(child)
assert(nested == vim.uri_from_fname(root .. '/docs/site.html') .. '#deep-dive-my-page', '<leader>mh opened ' .. nested .. ' for a page of the nested site')
vim.cmd.normal ' mr'
assert(vim.b.md_render, 'expected the nested page in the reading view')
vim.cmd.normal ' mh'
assert(#opened == seen + 2 and opened[#opened] == nested, '<leader>mh did not open the same page from the reading view')
vim.cmd.normal ' mr'
assert(page '01.md' == vim.uri_from_fname(root .. '/index.html') .. '#md', 'numeric filename differs from strip_order')
assert(page '01_!!!.md' == vim.uri_from_fname(root .. '/index.html') .. '#page', 'missing page_id fallback for an empty slug')
local top = page 'README.md'
assert(top == vim.uri_from_fname(root .. '/index.html') .. '#readme', '<leader>mh opened ' .. top .. ' for a page of the root site')
print 'PASS: <leader>mr toggles the reading view with one heading band; md, mp and mg work from both views; mh opens the site page'
