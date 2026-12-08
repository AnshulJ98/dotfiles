-- todo-comments, which only paints comment keywords with the theme's colours.

-- todo-comments declares plenary as its dependency (its reset() requires it).
vim.pack.add { 'https://github.com/nvim-lua/plenary.nvim', 'https://github.com/folke/todo-comments.nvim' }
require('todo-comments').setup { signs = false }
