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

-- md-render cannot decode SVG, so a local one is handed over as a PNG when rsvg-convert is installed.
if vim.fn.executable 'rsvg-convert' == 1 then
  local image = require 'md-render.image'
  local svg = vim.fn.tempname() .. '.svg'
  vim.fn.writefile({ '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20"/></svg>' }, svg)
  local resolved = image.resolve(svg)
  assert(resolved and resolved:match '%.png$', 'a local SVG is not converted: ' .. tostring(resolved))
  assert(image.image_dimensions(resolved), 'the converted SVG is not a readable PNG')
  assert(image.resolve(svg) == resolved, 'the converted SVG is not reused')
  print 'PASS: the reading view converts a local SVG to PNG'
else
  print 'SKIP: rsvg-convert is not installed, SVG stays a link'
end
