-- The init vscode-neovim runs (vim.g.vscode is true): real nvim for editing,
-- VS Code for everything with a UI. No UI plugin loads here (fzf-lua,
-- which-key, mini.files, gitsigns, dap); the leader keys of the full config
-- call VS Code commands instead. gd, gO and K are vscode-neovim's own.
-- tests/vscode.lua checks the table below.

vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

vim.o.clipboard = 'unnamedplus'
vim.o.ignorecase = true
vim.o.smartcase = true
vim.o.timeoutlen = 300

-- { lhs, VS Code command ID, description }. Normal mode.
local keys = {
  -- Search
  { '<leader>sf', 'workbench.action.quickOpen', 'Search files' },
  { '<leader>sg', 'workbench.action.findInFiles', 'Search by grep' },
  -- Find in Files starts from the word under the cursor.
  { '<leader>sw', 'workbench.action.findInFiles', 'Search current word' },
  { '<leader>ss', 'workbench.action.showCommands', 'Choose a picker or command' },
  { '<leader>sd', 'workbench.actions.view.problems', 'Search diagnostics' },
  { '<leader>sr', 'workbench.view.search', 'Search resume (last search)' },
  { '<leader>sR', 'workbench.action.replaceInFiles', 'Search and replace in files' },
  { '<leader>s.', 'workbench.action.openRecent', 'Search recent files' },
  { '<leader>sc', 'workbench.action.showCommands', 'Search commands' },
  { '<leader>sk', 'workbench.action.openGlobalKeybindings', 'Search keymaps' },
  { '<leader>/', 'actions.find', 'Find in current buffer' },
  { '<leader><leader>', 'workbench.action.showAllEditors', 'Open editors' },

  -- Windows (editor groups)
  { '<leader>wh', 'workbench.action.decreaseViewWidth', 'Narrow window' },
  { '<leader>wj', 'workbench.action.increaseViewHeight', 'Taller window' },
  { '<leader>wk', 'workbench.action.decreaseViewHeight', 'Shorter window' },
  { '<leader>wl', 'workbench.action.increaseViewWidth', 'Widen window' },
  { '<leader>wv', 'workbench.action.splitEditorRight', 'Split right' },
  { '<leader>w-', 'workbench.action.splitEditorDown', 'Split below' },
  { '<leader>wq', 'workbench.action.closeGroup', 'Close window' },
  { '<leader>wo', 'workbench.action.joinAllGroups', 'Only window (join all groups)' },
  { '<leader>wz', 'workbench.action.toggleMaximizeEditorGroup', 'Zoom window (toggle)' },
  { '<leader>w=', 'workbench.action.evenEditorWidths', 'Equalize windows' },

  -- Git hunks
  { '<leader>hs', 'git.stageSelectedRanges', 'Git stage hunk' },
  { '<leader>hr', 'git.revertSelectedRanges', 'Git reset hunk' },
  { '<leader>hS', 'git.stage', 'Git stage buffer' },
  { '<leader>hR', 'git.clean', 'Git reset buffer' },
  { '<leader>hp', 'editor.action.dirtydiff.next', 'Git preview (peek) next hunk' },
  { '<leader>hd', 'git.openChange', 'Git diff against index' },
  { ']c', 'workbench.action.editor.nextChange', 'Next git change' },
  { '[c', 'workbench.action.editor.previousChange', 'Previous git change' },

  -- Debug
  { '<leader>b', 'editor.debug.action.toggleBreakpoint', 'Debug: toggle breakpoint' },
  { '<leader>B', 'editor.debug.action.conditionalBreakpoint', 'Debug: conditional breakpoint' },
  { '<leader>dL', 'editor.debug.action.addLogPoint', 'Debug: logpoint' },
  { '<leader>dt', 'workbench.action.debug.stop', 'Debug: terminate' },
  { '<leader>dr', 'workbench.action.debug.restart', 'Debug: restart' },
  { '<leader>dc', 'editor.debug.action.runToCursor', 'Debug: run to cursor' },
  { '<leader>dl', 'workbench.action.debug.start', 'Debug: run last' },
  { '<leader>dp', 'workbench.action.debug.pause', 'Debug: pause' },
  { '<leader>d[', 'workbench.action.debug.callStackUp', 'Debug: frame up (caller)' },
  { '<leader>d]', 'workbench.action.debug.callStackDown', 'Debug: frame down (callee)' },
  { '<leader>dh', 'editor.debug.action.showDebugHover', 'Debug: hover variable' },
  { '<leader>de', 'editor.debug.action.selectionToRepl', 'Debug: evaluate expression' },
  { '<leader>da', 'editor.debug.action.selectionToWatch', 'Debug: add watch' },
  { '<leader>dw', 'workbench.debug.action.focusWatchView', 'Debug: watches pane' },
  { '<leader>dP', 'workbench.debug.action.toggleRepl', 'Debug: REPL pane' },
  { '<leader>df', 'workbench.debug.action.focusVariablesView', 'Debug: scopes (variables)' },
  { '<leader>dk', 'workbench.debug.action.focusCallStackView', 'Debug: call stack' },

  -- Toggles
  { '<leader>tb', 'git.blame.toggleEditorDecoration', 'Toggle git blame line' },
  { '<leader>to', 'outline.focus', 'Outline' },

  -- Code and panels
  { 'gra', 'editor.action.quickFix', 'Code action' },
  { 'grn', 'editor.action.rename', 'Rename symbol' },
  { 'grr', 'editor.action.referenceSearch.trigger', 'References' },
  { 'gri', 'editor.action.goToImplementation', 'Implementation' },
  { 'grd', 'editor.action.revealDefinition', 'Definition' },
  { 'grD', 'editor.action.revealDeclaration', 'Declaration' },
  { 'grt', 'editor.action.goToTypeDefinition', 'Type definition' },
  { 'gW', 'workbench.action.showAllSymbols', 'Workspace symbols' },
  { '<leader>c', 'workbench.action.closeActiveEditor', 'Close editor' },
  { '<leader>f', 'editor.action.formatDocument', 'Format buffer' },
  { '<leader>q', 'workbench.actions.view.problems', 'Problems panel' },
  { '\\', 'workbench.view.explorer', 'Explorer' },
  { '<leader>u', 'timeline.focus', 'File timeline (not the undo tree)' },
  { '<leader>xx', 'workbench.action.files.newUntitledFile', 'Throwaway scratch buffer' },
}

local vscode = require 'vscode'

-- Fast chords stay in nvim. If the user pauses on Space or a group,
-- the prefix mapping runs on timeout and hands the remaining keys to VS Code.
local function map_menu(prefix, name, items)
  -- VSpaceCode.whichkey 0.11.4 takes the bindings array as one command argument.
  vim.keymap.set('n', prefix, function() vscode.action('whichkey.show', { args = { items } }) end, { desc = name })
  vim.keymap.set('n', prefix .. '<Esc>', '<Nop>')
end

local groups = { s = 'Search', w = 'Windows', h = 'Git hunks', d = 'Debug', t = 'Toggles', x = 'Scratch' }
local root, menus = {}, {}
for _, key in ipairs(keys) do
  local lhs, command, desc = key[1], key[2], key[3]
  vim.keymap.set('n', lhs, function() vscode.action(command) end, { desc = desc })
  local suffix = lhs:match '^<leader>(.+)$'
  if suffix then
    if suffix == '<leader>' then suffix = ' ' end
    local items = root
    if #suffix > 1 then
      local group = suffix:sub(1, 1)
      if not menus[group] then
        local name = assert(groups[group], 'Missing leader group: ' .. group)
        menus[group] = {}
        table.insert(root, { key = group, name = name, type = 'bindings', bindings = menus[group] })
        map_menu('<leader>' .. group, name, menus[group])
      end
      items = menus[group]
      suffix = suffix:sub(2)
    end
    table.insert(items, { key = suffix, name = desc, type = 'command', command = command })
  end
end
map_menu('<leader>', 'Leader keys', root)

-- The text-object plugins of the full config, with the same options as
-- config/mini.lua. vim.pack.add would install over the network; packadd only
-- uses what the full config already installed.
if pcall(vim.cmd.packadd, 'mini.nvim') then
  require('mini.ai').setup {
    mappings = { around_next = 'aN', inside_next = 'iN' },
    n_lines = 500,
  }
  require('mini.surround').setup()
  require('mini.splitjoin').setup()
else
  vim.notify('vscode.lua: mini.nvim is not installed (open the full nvim config once); no mini.ai, surround or splitjoin', vim.log.levels.ERROR)
end

return keys
