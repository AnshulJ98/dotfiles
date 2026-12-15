-- In Rex the reading view draws images: md-render does not know Rex, so the config tells it.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
vim.g.mapleader = ' '
for _, name in ipairs { 'KITTY_WINDOW_ID', 'GHOSTTY_RESOURCES_DIR', 'WEZTERM_EXECUTABLE' } do
  vim.env[name] = nil
end
vim.env.TERM_PROGRAM = 'rex'
dofile 'config/nvim/lua/config/markdown_reading.lua'
vim.cmd.edit(vim.fn.fnameescape(vim.fn.tempname() .. '.md'))
vim.bo.filetype = 'markdown'
assert(require('md-render.image').supports_kitty(), 'md-render keeps images off in Rex')
print 'PASS: the reading view turns images on in Rex'
