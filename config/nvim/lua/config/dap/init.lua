-- The debugger: nvim-dap with the dap-view panel, for Node.js/TypeScript,
-- Python and Go. A program started in another pane is attached to with <F5>
-- and an Attach config; the launch configs run it in dap-view's terminal.

vim.pack.add {
  'https://github.com/mfussenegger/nvim-dap',
  'https://github.com/leoluz/nvim-dap-go',
  'https://github.com/mfussenegger/nvim-dap-python',
  'https://github.com/theHamsta/nvim-dap-virtual-text',
  'https://github.com/igorlfs/nvim-dap-view',
}
require 'config.dap.setup'
