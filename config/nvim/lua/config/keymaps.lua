-- Clear highlights on search when pressing <Esc> in normal mode
vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>')

vim.diagnostic.config {
  update_in_insert = false,
  severity_sort = true,
  float = { border = 'rounded', source = 'if_many' },
  underline = { severity = { min = vim.diagnostic.severity.WARN } },
  -- Hints and infos stay off the sign column, which breakpoints share.
  signs = { severity = { min = vim.diagnostic.severity.WARN } },

  -- Message text only on the cursor's line; squiggles and signs mark the rest.
  -- <leader>tv cycles this with all lines and off.
  virtual_text = { current_line = true },
  virtual_lines = false,

  -- Auto open the float, so you can easily read the errors when jumping with `[d` and `]d`
  jump = {
    on_jump = function(_, bufnr)
      vim.diagnostic.open_float {
        bufnr = bufnr,
        scope = 'cursor',
        focus = false,
      }
    end,
  },
}

-- 0.12 built-ins, loaded on first use.
vim.keymap.set('n', '<leader>u', function()
  vim.cmd.packadd 'nvim.undotree'
  vim.cmd.Undotree()
end, { desc = '[U]ndo tree' })
vim.api.nvim_create_user_command('DiffTool', function(o)
  vim.cmd.packadd 'nvim.difftool'
  vim.cmd.DiffTool(o.args)
end, { nargs = '*', complete = 'file' })
vim.keymap.set('n', '<leader>q', vim.diagnostic.setloclist, { desc = 'Open diagnostic [Q]uickfix list' })
vim.keymap.set('n', '<leader>td', function() vim.diagnostic.enable(not vim.diagnostic.is_enabled()) end, { desc = '[T]oggle [D]iagnostics' })
local virtual_text_modes = {
  { name = 'cursor line', value = { current_line = true } },
  { name = 'all lines', value = true },
  { name = 'off', value = false },
}
local virtual_text_mode = 1
vim.keymap.set('n', '<leader>tv', function()
  virtual_text_mode = virtual_text_mode % #virtual_text_modes + 1
  local mode = virtual_text_modes[virtual_text_mode]
  vim.diagnostic.config { virtual_text = mode.value }
  vim.notify('Diagnostic text: ' .. mode.name)
end, { desc = '[T]oggle diagnostic [V]irtual text: cursor line, all, off' })

vim.keymap.set('n', '[q', '<cmd>cprev<CR>', { desc = 'Previous quickfix' })
vim.keymap.set('n', ']q', '<cmd>cnext<CR>', { desc = 'Next quickfix' })
vim.keymap.set('n', '[Q', '<cmd>cfirst<CR>', { desc = 'First quickfix' })
vim.keymap.set('n', ']Q', '<cmd>clast<CR>', { desc = 'Last quickfix' })

vim.keymap.set('t', '<Esc><Esc>', '<C-\\><C-n>', { desc = 'Exit terminal mode' })

-- Shift+PageUp/PageDown scroll half a page, the same as pi's transcript.
vim.keymap.set({ 'n', 'x' }, '<S-PageUp>', '<C-u>', { desc = 'Half page up' })
vim.keymap.set({ 'n', 'x' }, '<S-PageDown>', '<C-d>', { desc = 'Half page down' })
-- From a terminal they leave terminal mode and scroll its output back; `i`
-- returns to typing. A program in the terminal that reads these keys (less,
-- man, pi's transcript) no longer gets them.
vim.keymap.set('t', '<PageUp>', '<C-\\><C-n><C-b>', { desc = 'Scroll terminal back a page' })
vim.keymap.set('t', '<S-PageUp>', '<C-\\><C-n><C-u>', { desc = 'Scroll terminal back half a page' })

-- Shift a selection and keep it selected, so the next > or < shifts it again.
vim.keymap.set('x', '>', '>gv', { desc = 'Indent selection' })
vim.keymap.set('x', '<', '<gv', { desc = 'Dedent selection' })

-- Terminals live in config/terminal.lua: a plain shell and nvim-dap's
-- integrated terminal, both in a split below the code, both toggled from any
-- mode so neither costs a mode change first.
--
-- Measured on kitty 0.48.2 with nvim 0.12.5: Ctrl+/, Alt+/ and Alt+Enter all
-- arrive in normal, insert and terminal mode. <C-_> is the same shell toggle
-- for terminals without the kitty keyboard protocol, which send that for
-- Ctrl+/; inside kitty the chord is ctrl+shift+minus, kitty's
-- decrease-font-size, so there it never reaches nvim.
local term = require 'config.terminal'
local anywhere = { 'n', 'i', 't' }
vim.keymap.set(anywhere, '<C-/>', term.toggle_shell, { desc = 'Toggle terminal' })
vim.keymap.set(anywhere, '<C-_>', term.toggle_shell, { desc = 'Toggle terminal' })
vim.keymap.set(anywhere, '<M-/>', term.toggle_debug, { desc = 'Toggle debug terminal' })
vim.keymap.set(anywhere, '<M-CR>', term.toggle_maximize, { desc = 'Maximize terminal' })
