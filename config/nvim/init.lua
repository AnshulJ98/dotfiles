vim.loader.enable()

-- Must be set before any mapping is created.
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

-- The order below is the order these ran as one file, and two pairs depend on
-- it: config.mini sets up mini.nvim before config.picker uses it, and
-- config.colorscheme clears every highlight group, so it precedes the
-- modules that only link to the theme's.
require 'config.options'
require 'config.keymaps'
require 'config.autocmds'
require 'config.pack'
require 'config.ui'
require 'config.colorscheme'
require 'config.todo_comments'
require 'config.markdown'
require 'config.markdown_reading'
require 'config.mini'
require 'config.statusline'
require 'config.split_name'
require 'config.kitty_buffers'
require 'config.picker'
require 'config.lsp'
require 'config.format'
require 'config.completion'
require 'config.treesitter'
require 'config.rainbow'
require 'config.outline'
require 'config.dap'
require 'config.indent_line'
require 'config.lint'
require 'config.autopairs'
require 'config.gitsigns'
require 'config.grug_far'
require 'config.scratch'
