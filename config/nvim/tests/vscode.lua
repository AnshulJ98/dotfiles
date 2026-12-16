-- config/nvim/vscode.lua, the init vscode-neovim runs: leader keys call VS Code
-- commands, mini text objects load, no UI plugin does. Installed plugins only.
vim.g.vscode = true

local calls = {}
package.preload.vscode = function()
  return { action = function(command, opts) calls[#calls + 1] = { command = command, opts = opts } end }
end

local keys = dofile 'config/nvim/vscode.lua'

assert(vim.g.mapleader == ' ', 'mapleader must be a space')

local function press(lhs)
  local map = vim.fn.maparg(lhs, 'n', false, true)
  assert(map.callback, 'no normal-mode mapping for ' .. lhs)
  calls = {}
  map.callback()
  return calls[1].command
end

assert(press '<leader>sf' == 'workbench.action.quickOpen', '<leader>sf must open quick open')
assert(press '<leader>c' == 'workbench.action.closeActiveEditor', '<leader>c closes the editor')
assert(press 'gra' == 'editor.action.quickFix', 'gra opens code actions')
for key, resize in pairs { h = 'decreaseViewWidth', j = 'increaseViewHeight', k = 'decreaseViewHeight', l = 'increaseViewWidth' } do
  assert(press('<leader>w' .. key) == 'workbench.action.' .. resize, 'resize with <leader>w' .. key)
end

local seen = {}
for _, key in ipairs(keys) do
  local lhs, command, desc = key[1], key[2], key[3]
  assert(not seen[lhs], 'duplicate key ' .. lhs)
  seen[lhs] = true
  assert(desc and desc ~= '', lhs .. ' needs a description')
  assert(press(lhs) == command, lhs .. ' must call ' .. command)
end

-- Feed the keys through nvim, not just the Lua callbacks. With no more
-- input, feedkeys('x') resolves the pending prefix to its timeout mapping.
local function type_keys(input)
  calls = {}
  vim.api.nvim_feedkeys(vim.keycode(input), 'mx', false)
  assert(#calls == 1, input .. ' should invoke exactly one command')
  return calls[1]
end

assert(type_keys(' f').command == 'editor.action.formatDocument')
assert(type_keys(' sf').command == 'workbench.action.quickOpen')
local function menu(input)
  local call = type_keys(input)
  assert(call.command == 'whichkey.show', input .. ' should show Which Key')
  assert(#call.opts.args == 1, 'whichkey.show needs a single bindings array')
  return call.opts.args[1]
end

local function check_menu(items, prefix)
  for _, item in ipairs(items) do
    local lhs = prefix .. (item.key == ' ' and '<leader>' or item.key)
    if item.type == 'bindings' then
      assert(vim.deep_equal(menu(' ' .. item.key), item.bindings), 'wrong submenu: ' .. lhs)
      check_menu(item.bindings, lhs)
    else
      assert(seen[lhs] and press(lhs) == item.command, 'menu mismatch: ' .. lhs)
      seen[lhs] = nil
    end
  end
end
check_menu(menu ' ', '<leader>')
for lhs in pairs(seen) do
  assert(not lhs:match '^<leader>', 'missing in menu: ' .. lhs)
end
for _, keys_to_cancel in ipairs { ' <Esc>', ' s<Esc>' } do
  calls = {}
  vim.api.nvim_feedkeys(vim.keycode(keys_to_cancel), 'mx', false)
  assert(#calls == 0, 'escape must not open a menu')
end

-- A missing mini.nvim must fail here, not leave the text objects out silently.
for _, module in ipairs { 'mini.ai', 'mini.surround', 'mini.splitjoin' } do
  assert(package.loaded[module], module .. ' did not load (is mini.nvim installed here?)')
end

for _, plugin in ipairs { 'fzf-lua', 'which-key', 'mini.files', 'gitsigns', 'dap' } do
  assert(not package.loaded[plugin], plugin .. ' must not load under vscode-neovim')
end
print('PASS: vscode.lua maps ' .. #keys .. ' keys to VS Code commands and loads only the mini text objects')
