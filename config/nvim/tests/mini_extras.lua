-- mini.visits, mini.hipatterns, mini.splitjoin, mini.jump2d and
-- mini.indentscope: their keys, hex colours and keywords (TODO: and the like)
-- painted by hipatterns, and the scope indentscope finds.
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
vim.g.mapleader = ' '
dofile 'config/nvim/lua/config/mini.lua'
dofile 'config/nvim/lua/config/picker.lua'

for key, want in pairs { ['<leader>sv'] = 'isited files', ['<leader>j'] = '2d jumping', gS = 'arguments' } do
  local desc = vim.fn.maparg(key, 'n', false, true).desc or ''
  assert(desc:find(want, 1, true), key .. ' must be mapped (' .. want .. '), saw desc ' .. vim.inspect(desc))
end
assert(vim.fn.maparg('<CR>', 'n') == '', 'jump2d must not take <CR> in normal mode')

local buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'local accent = "#22d3b1" -- TODO: theme it' })
MiniHipatterns.enable(buf)
local marks = {}
local function painted()
  marks = {}
  for name, ns in pairs(vim.api.nvim_get_namespaces()) do
    if name:find '^MiniHipatterns' then vim.list_extend(marks, vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})) end
  end
  return #marks > 0
end
vim.wait(1000, painted, 20) -- hipatterns paints on a later loop turn
vim.wait(1000, function() return painted() and #marks == 2 end, 20)
assert(#marks == 2, 'the hex colour and TODO must be highlighted, saw ' .. #marks .. ' marks')
table.sort(marks, function(a, b) return a[3] < b[3] end)
assert(marks[1][3] == 16, 'the first mark must start at the hex colour, saw column ' .. marks[1][3])
assert(marks[2][3] == 28, 'the second mark must start at TODO, saw column ' .. marks[2][3])

vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'if a then', '  b()', '  c()', 'end' })
local body = MiniIndentscope.get_scope(2).body
assert(body.top == 2 and body.bottom == 3, 'the scope of line 2 must be lines 2-3, saw ' .. vim.inspect(body))
assert(vim.fn.maparg('ii', 'o') ~= '', 'ii must select the indent scope')
print 'PASS: visits, jump2d and splitjoin keys mapped; hipatterns paints hex colours and TODO:; indentscope finds the scope'
