-- The picker by its keys and what they do, not by fzf-lua's internals: every
-- search key is mapped, a picker opens and closes, a chosen file or grep match
-- opens, vim.ui.select answers, and the LSP keys jump or list. Keys are typed
-- into an embedded nvim; the LSP keys run against an in-process fake server.
-- Installed plugins and the fzf and rg binaries only.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
local child = vim.fn.jobstart({ 'nvim', '--embed', '--headless', '-u', 'NONE', '-i', 'NONE', '-n' }, { rpc = true, cwd = root })
local function lua(code, ...) return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... }) end

-- fzf draws into a terminal buffer, which needs a UI for its size.
local ui = vim.fn.sockconnect('pipe', lua 'return vim.v.servername', { on_data = function() end })
vim.fn.chansend(ui, vim.mpack.encode { 0, 1, 'nvim_ui_attach', { 200, 50, { ext_linegrid = true } } })
assert(vim.wait(1000, function() return lua 'return #vim.api.nvim_list_uis() == 1' end, 20), 'child UI must attach')

lua(
  [==[
  local root = ...
  vim.opt.runtimepath:prepend(root)
  vim.g.mapleader = ' '
  require 'config.picker'

  -- What a person would see: whether a picker is open and its text, else where the cursor is.
  function _G.probe()
    local out = { open = vim.bo.filetype == 'fzf', file = vim.api.nvim_buf_get_name(0), choice = vim.g.test_choice }
    if out.open then
      out.text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
    else
      out.cursor = vim.api.nvim_win_get_cursor(0)[1]
      out.line = vim.api.nvim_get_current_line()
    end
    return out
  end

  -- A fake LSP server: one definition, and three references of which one is the cursor line.
  local path = root .. '/lua/config/picker.lua'
  local uri = vim.uri_from_fname(path)
  local function loc(line)
    return { uri = uri, range = { start = { line = line, character = 0 }, ['end'] = { line = line, character = 5 } } }
  end
  local results = {
    initialize = { capabilities = { definitionProvider = true, referencesProvider = true } },
    ['textDocument/definition'] = { loc(30) },
    ['textDocument/references'] = { loc(10), loc(20), loc(40) },
  }
  _G.fake_server = function()
    local closing = false
    return {
      request = function(method, _, callback)
        vim.schedule(function() callback(nil, results[method] or vim.NIL) end)
        return true, 1
      end,
      notify = function() return true end,
      is_closing = function() return closing end,
      terminate = function() closing = true end,
    }
  end
  vim.cmd.edit 'init.lua'
]==],
  root
)

local function wait_for(check, what)
  local last
  local ok = vim.wait(10000, function()
    last = lua 'return _G.probe()'
    return check(last)
  end, 20)
  assert(ok, what .. '; last seen: ' .. vim.inspect(last))
  return last
end
-- nvim_input takes <> notation.
local function input(keys) vim.rpcrequest(child, 'nvim_input', (keys:gsub('<leader>', ' '))) end
-- shows: text the list must contain before a key is sent to it. It must not be part of the
-- query, which the prompt shows at once.
local function open(key, query, shows)
  input(key)
  wait_for(function(p) return p.open end, key .. ' must open a picker')
  if not query then return end
  input(query)
  wait_for(function(p) return p.open and p.text:find(shows, 1, true) end, key .. ': "' .. query .. '" must list ' .. shows)
end
local function lands(key, file, line_has)
  wait_for(
    function(p) return not p.open and p.file:sub(-#file) == file and (not line_has or p.line:find(line_has, 1, true)) end,
    key .. ' must land in ' .. file .. (line_has and (' on a line with ' .. line_has) or '')
  )
end

for _, key in ipairs {
  '<leader>sh',
  '<leader>sk',
  '<leader>sf',
  '<leader>ss',
  '<leader>sw',
  '<leader>sg',
  '<leader>sd',
  '<leader>sr',
  '<leader>s.',
  '<leader>sc',
  '<leader><leader>',
  '<leader>/',
  '<leader>s/',
  '<leader>sn',
} do
  local desc = lua('return vim.fn.maparg(..., "n", false, true).desc or ""', (key:gsub('<leader>', ' ')))
  assert(desc ~= '', key .. ' must be mapped')
end

open '<leader>sh'
input '<Esc>'
wait_for(function(p) return not p.open end, '<Esc> must close the picker')

open('<leader>sf', 'config/picker', 'picker.lua')
input '<CR>'
lands('<leader>sf', '/lua/config/picker.lua')

-- Split so this file does not match its own query.
local needle = 'register_ui_' .. 'select'
open('<leader>sg', needle, 'picker.lua')
input '<CR>'
lands('<leader>sg', '/lua/config/picker.lua', needle)

lua [[vim.ui.select({ 'alpha', 'beta' }, {}, function(item) vim.g.test_choice = item end)]]
wait_for(function(p) return p.open end, 'vim.ui.select must open a picker')
input 'beta'
wait_for(function(p) return p.open and p.text:find('1/2', 1, true) end, 'the select picker must filter to one of two')
input '<CR>'
wait_for(function(p) return p.choice == 'beta' end, 'vim.ui.select must answer with the chosen item')

-- The LSP keys: attach the fake server to picker.lua.
lua [[
  vim.lsp.start { name = 'fake', cmd = _G.fake_server, root_dir = vim.fn.getcwd() }
  vim.api.nvim_win_set_cursor(0, { 5, 0 })
]]
wait_for(function() return lua 'return vim.fn.maparg("grd", "n") ~= ""' end, 'grd must be mapped once a server attaches')
input 'grd'
wait_for(function(p) return not p.open and p.cursor == 31 end, 'grd must jump to the single definition')
-- Line 21 holds one of the three references; it is dropped, and the other two are listed.
lua 'vim.api.nvim_win_set_cursor(0, { 21, 0 })'
input 'grr'
wait_for(
  function(p) return p.open and p.text:find(':11:', 1, true) and p.text:find(':41:', 1, true) and not p.text:find(':21:', 1, true) end,
  'grr must list the references off the cursor line'
)
input '<Esc>'

vim.fn.jobstop(child)
print 'PASS: search keys mapped; pickers open, close and choose; grep lands on the match; ui.select answers; grd jumps and grr lists'
