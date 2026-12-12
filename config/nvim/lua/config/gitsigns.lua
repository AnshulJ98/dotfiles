vim.pack.add { 'https://github.com/lewis6991/gitsigns.nvim' }

-- Zed / VS Code gutter: a thin bar on added and changed lines, a triangle
-- where lines were deleted. Colour alone says which kind of change.
local bar, del = { text = '▎' }, { text = '▸' }

require('gitsigns').setup {
  signs = {
    add = bar,
    change = bar,
    delete = del,
    topdelete = del,
    changedelete = bar,
    -- Only ever drawn with `attach_to_untracked = true`, which is off by
    -- default and stays off: it would put a full-length gutter bar and a
    -- blame attachment on every untracked file.
    untracked = bar,
  },
  -- Staged hunks otherwise fall back to gitsigns' own `┃ ▁ ▔`. Same glyphs;
  -- GitSignsStaged* falls back to the unstaged colour at 50%, so staged reads
  -- as dimmer.
  signs_staged = { add = bar, change = bar, delete = del, topdelete = del, changedelete = bar },
  current_line_blame = true,
  current_line_blame_opts = { delay = 200 },
  on_attach = function(bufnr)
    local gitsigns = require 'gitsigns'

    local function map(mode, l, r, opts)
      opts = opts or {}
      opts.buffer = bufnr
      vim.keymap.set(mode, l, r, opts)
    end

    map('n', ']c', function()
      if vim.wo.diff then
        vim.cmd.normal { ']c', bang = true }
      else
        gitsigns.nav_hunk 'next'
      end
    end, { desc = 'Jump to next git [c]hange' })

    map('n', '[c', function()
      if vim.wo.diff then
        vim.cmd.normal { '[c', bang = true }
      else
        gitsigns.nav_hunk 'prev'
      end
    end, { desc = 'Jump to previous git [c]hange' })

    map('v', '<leader>hs', function() gitsigns.stage_hunk { vim.fn.line '.', vim.fn.line 'v' } end, { desc = 'git [s]tage hunk' })
    map('v', '<leader>hr', function() gitsigns.reset_hunk { vim.fn.line '.', vim.fn.line 'v' } end, { desc = 'git [r]eset hunk' })
    map('n', '<leader>hs', gitsigns.stage_hunk, { desc = 'git [s]tage hunk' })
    map('n', '<leader>hr', gitsigns.reset_hunk, { desc = 'git [r]eset hunk' })
    map('n', '<leader>hS', gitsigns.stage_buffer, { desc = 'git [S]tage buffer' })
    map('n', '<leader>hR', gitsigns.reset_buffer, { desc = 'git [R]eset buffer' })
    map('n', '<leader>hp', gitsigns.preview_hunk, { desc = 'git [p]review hunk' })
    map('n', '<leader>hi', gitsigns.preview_hunk_inline, { desc = 'git preview hunk [i]nline' })
    map('n', '<leader>hb', function() gitsigns.blame_line { full = true } end, { desc = 'git [b]lame line' })
    map('n', '<leader>hd', gitsigns.diffthis, { desc = 'git [d]iff against index' })
    map('n', '<leader>hD', function() gitsigns.diffthis '@' end, { desc = 'git [D]iff against last commit' })
    map('n', '<leader>hQ', function() gitsigns.setqflist 'all' end, { desc = 'git hunk [Q]uickfix list (all files in repo)' })
    map('n', '<leader>hq', gitsigns.setqflist, { desc = 'git hunk [q]uickfix list (all changes in this file)' })
    map('n', '<leader>tb', gitsigns.toggle_current_line_blame, { desc = '[T]oggle git show [b]lame line' })
    map('n', '<leader>tw', gitsigns.toggle_word_diff, { desc = '[T]oggle git intra-line [w]ord diff' })

    map({ 'o', 'x' }, 'ih', gitsigns.select_hunk)
  end,
}

-- Whole-buffer diff inside the file being edited (Zed's expand-all-hunks):
-- removed lines as virtual lines, changed words highlighted. mini.diff runs
-- only for this overlay; gitsigns owns the gutter and the hunk keys. Its
-- signs sit at priority 1, below gitsigns' 6, so the one sign slot
-- (`signcolumn = 'yes'`) always shows gitsigns'. Needs config.mini.
local diff = require 'mini.diff'
diff.setup {
  view = { style = 'sign', signs = { add = '▎', change = '▎', delete = '▸' }, priority = 1 },
  mappings = { apply = '', reset = '', textobject = '', goto_first = '', goto_prev = '', goto_next = '', goto_last = '' },
}
vim.keymap.set('n', '<leader>tg', function() diff.toggle_overlay(0) end, { desc = '[T]oggle [g]it diff overlay' })
