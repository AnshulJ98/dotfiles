-- Tells kitty's top row which buffers are open, as the user variable nvim_buffers
-- (OSC 1337 SetUserVar; zmx and ssh pass it through). Display only: no keys,
-- and nvim's own chrome is unchanged. The format is documented in
-- kitty-workspaces' README: state:name items joined by |, state c (current),
-- v (shown in another split) or h (hidden), with + after it when modified.

if not vim.env.KITTY_WINDOW_ID and not vim.env.ZMX_SESSION then return end
local api = vim.api

local function send(value) api.nvim_ui_send('\027]1337;SetUserVar=nvim_buffers=' .. vim.base64.encode(value) .. '\007') end

local last
local function publish()
  local current, shown, items = api.nvim_get_current_buf(), {}, {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    shown[api.nvim_win_get_buf(win)] = true
  end
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted and vim.bo[buf].buftype == '' then
      local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':t')
      local state = buf == current and 'c' or shown[buf] and 'v' or 'h'
      items[#items + 1] = state .. (vim.bo[buf].modified and '+' or '') .. ':' .. (name == '' and '[No Name]' or name)
    end
  end
  local value = table.concat(items, '|')
  if value ~= last then
    last = value
    send(value)
  end
end

local group = api.nvim_create_augroup('kitty-buffers', { clear = true })
local update = vim.schedule_wrap(publish)
local events = { 'BufEnter', 'BufAdd', 'BufDelete', 'BufFilePost', 'WinEnter', 'TabEnter', 'TabClosed', 'VimResume' }
if vim.fn.exists '##BufModifiedSet' == 1 then
  events[#events + 1] = 'BufModifiedSet'
else
  api.nvim_create_autocmd('OptionSet', { group = group, pattern = 'modified', callback = update })
end
api.nvim_create_autocmd(events, { group = group, callback = update })
-- An empty value: the row draws nothing for a pane nvim has left.
api.nvim_create_autocmd({ 'VimLeavePre', 'VimSuspend' }, {
  group = group,
  callback = function()
    last = nil
    send ''
  end,
})
vim.schedule(publish)
