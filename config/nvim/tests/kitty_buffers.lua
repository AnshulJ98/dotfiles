-- nvim_buffers: what kitty's top row shows for nvim (format in kitty-workspaces' README).
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/config/nvim')
local sent = {}
vim.api.nvim_ui_send = function(data) sent[#sent + 1] = data end
local function last()
  local value = (sent[#sent] or ''):match '^\027%]1337;SetUserVar=nvim_buffers=(.*)\007$'
  return value and vim.base64.decode(value)
end
local function settle()
  vim.wait(50, function() return false end)
end

vim.env.KITTY_WINDOW_ID, vim.env.ZMX_SESSION = nil, nil
dofile 'config/nvim/lua/config/kitty_buffers.lua'
vim.cmd.edit 'config/nvim/init.lua'
settle()
assert(#sent == 0, 'outside kitty and zmx nothing is sent, saw ' .. #sent)

vim.env.KITTY_WINDOW_ID = '1'
dofile 'config/nvim/lua/config/kitty_buffers.lua'
settle()
local cases = {
  { 'one buffer', function() end, 'c:init.lua' },
  { 'a second, hidden', function() vim.cmd.edit 'config/nvim/check.sh' end, 'h:init.lua|c:check.sh' },
  { 'shown in a split', function() vim.cmd 'vsplit config/nvim/init.lua' end, 'c:init.lua|v:check.sh' },
  {
    'modified',
    function()
      vim.cmd 'normal! ix'
      -- Before 0.13, BufModifiedSet needs a UI redraw. OptionSet fires headless too.
      if vim.fn.exists '##BufModifiedSet' == 1 then vim.api.nvim_exec_autocmds('BufModifiedSet', { buffer = 0 }) end
    end,
    'c+:init.lua|v:check.sh',
  },
  { 'renamed with :file', function() vim.cmd.file 'renamed.lua' end, 'c+:renamed.lua|v:check.sh' },
  {
    'unlisted and terminals left out',
    function()
      vim.cmd.new()
      vim.bo.buflisted = false
      vim.cmd.terminal()
      vim.cmd.wincmd 'p'
    end,
    nil,
  },
}
for _, case in ipairs(cases) do
  local name, step, want = case[1], case[2], case[3]
  step()
  settle()
  local got = last()
  if want == nil then
    assert(got and not got:find 'term:' and not got:find '%[No Name%]', name .. ': saw ' .. tostring(got))
  else
    assert(got == want, name .. ': want ' .. want .. ', saw ' .. tostring(got))
  end
  print('PASS: ' .. name)
end
local count = #sent
vim.cmd.wincmd 'p'
vim.cmd.wincmd 'p'
settle()
assert(#sent == count, 'an unchanged list is not sent again')
vim.api.nvim_exec_autocmds('VimLeavePre', {})
assert(last() == '', 'leaving nvim clears the list, saw ' .. tostring(last()))
print 'PASS: unchanged lists are not resent; leaving clears'
