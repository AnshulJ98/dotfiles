vim.pack.add { 'https://github.com/stevearc/conform.nvim' }
require('conform').setup {
  notify_on_error = false,
  format_on_save = function(bufnr)
    local disabled_filetypes = { c = true, cpp = true, markdown = true }
    if disabled_filetypes[vim.bo[bufnr].filetype] then return nil end
    return { timeout_ms = 1000, lsp_format = 'fallback' }
  end,
  default_format_opts = {
    lsp_format = 'fallback',
  },
  formatters_by_ft = {
    javascript = { 'prettierd' },
    javascriptreact = { 'prettierd' },
    typescript = { 'prettierd' },
    typescriptreact = { 'prettierd' },
    json = { 'prettierd' },
    jsonc = { 'prettierd' },
    html = { 'prettierd' },
    css = { 'prettierd' },
    scss = { 'prettierd' },
    yaml = { 'prettierd' },
    markdown = { 'prettierd' },
    python = { 'ruff_organize_imports', 'ruff_format' },
    lua = { 'stylua' },
    sh = { 'shfmt' },
    bash = { 'shfmt' },
    hurl = { 'hurlfmt' },
    toml = { 'taplo' },
  },
  formatters = {
    -- All of the arguments: conform's own add -i <shiftwidth> from the buffer, which differs
    -- per file and would differ again in bin/nvfmt, where no indent is detected.
    shfmt = { args = { '-i', '2', '-filename', '$FILENAME' } },
  },
}

-- A formatter can turn tabs into spaces (prettierd on a tab-indented file), so
-- guess-indent's guess from load time is redone after formatting; the indent
-- guides space themselves by 'shiftwidth'. ConformFormatPost is too early: it
-- fires before conform applies the edits.
local function reguess(buf) require('guess-indent').set_from_buffer(buf, true, true) end
vim.api.nvim_create_autocmd('BufWritePost', { callback = function(event) reguess(event.buf) end })

vim.keymap.set({ 'n', 'v' }, '<leader>f', function()
  local buf = vim.api.nvim_get_current_buf()
  require('conform').format({ async = true }, function(err)
    if not err then reguess(buf) end
  end)
end, { desc = '[F]ormat buffer' })
