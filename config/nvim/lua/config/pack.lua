-- Build steps vim.pack runs after a plugin is installed or updated.

vim.api.nvim_create_autocmd('PackChanged', {
  desc = 'Run build steps after install or update',
  group = vim.api.nvim_create_augroup('pack-build', { clear = true }),
  callback = function(ev)
    local name = ev.data.spec.name
    local kind = ev.data.kind
    if kind ~= 'install' and kind ~= 'update' then return end

    if name == 'nvim-treesitter' then
      if not ev.data.active then vim.cmd.packadd 'nvim-treesitter' end
      vim.cmd 'TSUpdate'
      return
    end
  end,
})
