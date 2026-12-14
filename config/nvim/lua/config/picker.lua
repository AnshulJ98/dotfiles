-- The fuzzy picker: fzf-lua, which runs the fzf binary in a terminal buffer,
-- behind the keys the previous pickers had. Inside a picker: <C-j>/<C-k> or
-- the arrows move, <Esc> closes, <C-/> toggles the preview, <S-Down>/<S-Up>
-- scroll it, <Tab> selects, <M-q> sends the selection to the quickfix list
-- (<M-a> selects all first), <C-s>/<C-v> open in a split.

vim.pack.add { 'https://github.com/ibhagwan/fzf-lua' }

local fzf = require 'fzf-lua'
local map = vim.keymap.set

fzf.setup {
  -- Dotfiles are searched, .git is not: fzf-lua's default rg_opts with the
  -- first two flags added (the file pickers already do both).
  grep = { rg_opts = '--hidden --glob=!.git/ --column --line-number --no-heading --color=always --smart-case --max-columns=4096 -e' },
}
-- vim.ui.select (code actions, and anything else that asks) opens fzf-lua.
fzf.register_ui_select()

-- config.ui maps <C-h/j/k/l> in terminal mode to move between windows, which
-- would leave the picker open behind. Send them to fzf instead.
vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('picker-fzf-keys', { clear = true }),
  pattern = 'fzf',
  callback = function(event)
    for _, key in ipairs { '<C-h>', '<C-j>', '<C-k>', '<C-l>' } do
      map('t', key, key, { buffer = event.buf })
    end
  end,
})

map('n', '<leader>sh', fzf.helptags, { desc = '[S]earch [H]elp' })
map('n', '<leader>sk', fzf.keymaps, { desc = '[S]earch [K]eymaps' })
map('n', '<leader>sf', fzf.files, { desc = '[S]earch [F]iles' })
map('n', '<leader>ss', fzf.builtin, { desc = '[S]earch [S]elect picker' })
map('n', '<leader>sw', fzf.grep_cword, { desc = '[S]earch current [W]ord' })
map('v', '<leader>sw', fzf.grep_visual, { desc = '[S]earch current [W]ord' })
map('n', '<leader>sg', fzf.live_grep, { desc = '[S]earch by [G]rep' })
map('n', '<leader>sd', fzf.diagnostics_workspace, { desc = '[S]earch [D]iagnostics' })
map('n', '<leader>sr', fzf.resume, { desc = '[S]earch [R]esume' })
map('n', '<leader>s.', fzf.oldfiles, { desc = '[S]earch Recent Files ("." for repeat)' })
map('n', '<leader>sc', fzf.commands, { desc = '[S]earch [C]ommands' })
map('n', '<leader><leader>', fzf.buffers, { desc = '[ ] Find existing buffers' })
map('n', '<leader>/', fzf.blines, { desc = '[/] Fuzzily search in current buffer' })
map('n', '<leader>s/', fzf.lines, { desc = '[S]earch [/] in Open Files' })
-- The config folder is a symlink; its real path keeps the listed paths short.
local config_dir = vim.uv.fs_realpath(vim.fn.stdpath 'config')
map('n', '<leader>sn', function() fzf.files { cwd = config_dir } end, { desc = '[S]earch [N]eovim files' })

-- A single result is jumped to without a picker (fzf-lua's jump1 default).
vim.api.nvim_create_autocmd('LspAttach', {
  group = vim.api.nvim_create_augroup('picker-lsp-attach', { clear = true }),
  callback = function(event)
    local function set(lhs, rhs, desc) map('n', lhs, rhs, { buffer = event.buf, desc = desc }) end
    set('grr', function() fzf.lsp_references { ignore_current_line = true } end, '[G]oto [R]eferences')
    set('gri', fzf.lsp_implementations, '[G]oto [I]mplementation')
    set('grd', fzf.lsp_definitions, '[G]oto [D]efinition')
    set('gO', fzf.lsp_document_symbols, 'Open Document Symbols')
    set('gW', fzf.lsp_live_workspace_symbols, 'Open Workspace Symbols')
    set('grt', fzf.lsp_typedefs, '[G]oto [T]ype Definition')
  end,
})
