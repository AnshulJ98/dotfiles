-- Every key the Telescope config mapped (git show 1595427:config/nvim/lua/config/telescope.lua)
-- still opens a picker, previews the current item, and chooses it. Keys are typed
-- into an embedded nvim, so mini.pick reads them as it would from a person. The LSP
-- keys run against an in-process fake server (the LSP boundary); no real server starts.
-- Installed plugins only.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
local child = vim.fn.jobstart({ 'nvim', '--embed', '--headless', '-u', 'NONE', '-i', 'NONE', '-n' }, { rpc = true, cwd = root })
local function lua(code, ...) return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... }) end

-- Float mouse hit testing needs a UI. Keep redraw notifications off the test RPC channel.
local ui = vim.fn.sockconnect('pipe', lua 'return vim.v.servername', { on_data = function() end })
vim.fn.chansend(ui, vim.mpack.encode { 0, 1, 'nvim_ui_attach', { 200, 50, { ext_linegrid = true } } })
assert(vim.wait(1000, function() return lua 'return #vim.api.nvim_list_uis() == 1' end, 20), 'child UI must attach')

lua(
  [==[
  local root = ...
  vim.opt.runtimepath:prepend(root)
  vim.cmd.packadd 'mini.nvim'
  vim.g.mapleader = ' '
  vim.o.mouse = 'a'
  require 'config.picker'

  -- What a picker shows: its name, and the preview's lines with the cursor line.
  function _G.probe()
    local out = {
      active = MiniPick.is_picker_active(), file = vim.api.nvim_buf_get_name(0),
      cursor = vim.api.nvim_win_get_cursor(0)[1], buftype = vim.bo.buftype,
      current_line = vim.api.nvim_get_current_line(), windows = 0,
      cmdtype = vim.fn.getcmdtype(), cmdline = vim.fn.getcmdline(),
      qf = #vim.fn.getqflist(), choice = vim.g.test_choice,
    }
    if out.active then
      out.name = MiniPick.get_picker_opts().source.name
      out.mouse = vim.fn.getmousepos()
      out.query = table.concat(MiniPick.get_picker_query())
      local matches = MiniPick.get_picker_matches()
      out.count, out.index = #(matches.all or {}), matches.current_ind
      out.inds, out.marked = matches.all_inds, matches.marked_inds
      if type(matches.current) == 'string' then out.chosen = matches.current end
    end
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local config = vim.api.nvim_win_get_config(win)
      if config.relative == '' then out.windows = out.windows + 1 end
      local title = config.title
      if config.zindex == 250 then out.backdrop = win end
      if type(title) == 'table' and title[1][1] == ' Preview ' then
        out.preview = win
        local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
        out.text = table.concat(lines, '\n')
        out.line = lines[vim.api.nvim_win_get_cursor(win)[1]] or ''
        out.topline = vim.api.nvim_win_call(win, function() return vim.fn.winsaveview().topline end)
      end
    end
    return out
  end

  -- A fake LSP server: one definition (jumps), three references, two of
  -- everything else, and symbols for gO and gW.
  local path = root .. '/lua/config/picker.lua'
  local uri = vim.uri_from_fname(path)
  local function loc(line)
    return { uri = uri, range = { start = { line = line, character = 0 }, ['end'] = { line = line, character = 5 } } }
  end
  local function symbol(name, line) return { name = name, kind = 12, range = loc(line).range, selectionRange = loc(line).range } end
  local results = {
    initialize = { capabilities = { definitionProvider = true, referencesProvider = true, implementationProvider = true,
      typeDefinitionProvider = true, documentSymbolProvider = true, workspaceSymbolProvider = true } },
    ['textDocument/definition'] = { loc(30) },
    ['textDocument/references'] = { loc(10), loc(20), loc(40) },
    ['textDocument/implementation'] = { loc(50), loc(60) },
    ['textDocument/typeDefinition'] = { loc(70), loc(80) },
    ['textDocument/documentSymbol'] = { symbol('show', 113), symbol('rects', 101) },
    ['workspace/symbol'] = { { name = 'show', kind = 12, location = loc(113) }, { name = 'shown', kind = 12, location = loc(101) } },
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
  vim.v.oldfiles = { path }
  vim.cmd.edit(vim.fn.fnameescape(path))
  vim.cmd.badd 'init.lua'
  vim.diagnostic.set(vim.api.nvim_create_namespace 'picker-test', 0, { { lnum = 9, col = 0, message = 'a test diagnostic' } })
]==],
  root
)

local function probe() return lua 'return _G.probe()' end
local original_keys, original_mouse = unpack(lua 'return { vim.on_key(), vim.o.mouse }')
local function wait_for(check, what)
  local last
  local ok = vim.wait(5000, function()
    last = probe()
    return check(last)
  end, 20)
  assert(ok, what .. '; last seen: ' .. vim.inspect(last))
  return last
end
local function has(text) return text ~= nil and text:find '%S' ~= nil end

-- nvim_input takes <> notation; termcodes from vim.keycode would split <M-q> and
-- <S-Tab> into bytes that leave the child waiting for the rest of a key.
local function input(keys) vim.rpcrequest(child, 'nvim_input', (keys:gsub('<leader>', ' '))) end
local function closed(label)
  wait_for(function(p) return not p.active and p.text == nil end, label .. ': choice must close picker and preview')
end
local function landing(expected, label)
  wait_for(
    function(p) return p.file:sub(-#expected.file) == expected.file and p.cursor == expected.line end,
    label .. ': must land in ' .. expected.file .. ':' .. expected.line
  )
end
local function at(line) return { file = '/lua/config/picker.lua', line = line } end
local function source_line(text)
  for line, value in ipairs(vim.fn.readfile(root .. '/lua/config/picker.lua')) do
    if value:find(text, 1, true) then return line end
  end
  error('Missing fixture line: ' .. text)
end
local function files_after_enter(label)
  wait_for(function(p) return p.active and p.name == 'Files (rg)' end, label .. ': Enter must open Files')
  input 'lua/config/picker.lua'
  wait_for(function(p) return p.query == 'lua/config/picker.lua' and p.count == 1 and has(p.text) end, label .. ': Files must preview choice')
  input '<CR>'
  closed(label)
  landing(at(1), label)
end

-- key: typed in normal mode (setup, if any, runs first in the child).
-- query: typed once the picker is open. line: the preview's cursor line must contain it.
-- lands/check: the effect of Enter, after the preview is checked.
local rows = {
  {
    key = '<leader>sh',
    query = 'MiniPick.start',
    check = function()
      wait_for(
        function(p) return p.buftype == 'help' and p.file:sub(-13) == 'mini-pick.txt' and p.current_line:find('*MiniPick.start()*', 1, true) end,
        'help: Enter must open the chosen help tag'
      )
    end,
  },
  -- Enter replays the chosen mapping: Search Files opens another picker.
  { key = '<leader>sk', query = 'Search Files', check = files_after_enter },
  { key = '<leader>sf', query = 'lua/config/picker.lua', lands = at(1) },
  -- Enter starts the chosen picker, rather than jumping to its help preview.
  { key = '<leader>ss', query = 'files', check = files_after_enter },
  -- Grep rows land on the match they chose: this test file matches too.
  { key = '<leader>sw', setup = "vim.fn.search 'MiniPickStart'", line = 'MiniPickStart', lands = 'match' },
  -- Visual: the whole selection, spaces included, as Telescope's grep_string.
  { key = 'v12l<leader>sw', setup = "vim.fn.search '  group = group,'; vim.cmd 'normal! w'", line = 'group = group', lands = 'match' },
  { key = '<leader>sg', query = 'picker-side-preview', line = 'picker-side-preview', lands = 'match' },
  { key = '<leader>sr', line = 'picker-side-preview', lands = 'match' }, -- resumes the grep above
  { key = '<leader>sd', line = '', lands = at(10) },
  { key = '<leader>s.', query = 'picker.lua', lands = at(1) },
  -- Enter puts :Pick on the command line; it needs arguments, so does not execute.
  {
    key = '<leader>sc',
    query = 'Pick',
    check = function()
      wait_for(function(p) return p.cmdtype == ':' and p.cmdline == 'Pick ' end, 'commands: Enter must populate :Pick ')
      input '<Esc>'
    end,
  },
  { key = '<leader><leader>', query = 'init.lua', lands = { file = '/init.lua', line = 1 } },
  { key = '<leader>/', query = 'rg_config', line = 'rg_config', lands = at(source_line 'rg_config') },
  { key = '<leader>s/', query = 'with_rg', line = 'with_rg', lands = 'match' },
  { key = '<leader>sn', query = 'lua/config/picker.lua', lands = at(1) },
  -- Enter invokes on_choice with the selected item and its original index.
  {
    key = 'vim.ui.select',
    setup = "vim.g.test_choice = nil; vim.schedule(function() vim.ui.select({ 'alpha', 'beta' }, {}, function(item, index) vim.g.test_choice = { item, index } end) end)",
    check = function()
      wait_for(function(p) return vim.deep_equal(p.choice, { 'alpha', 1 }) end, 'vim.ui.select: Enter must call on_choice(alpha, 1)')
    end,
  },
}

-- The LSP keys: attach the fake server to the open file.
local lsp = {
  { key = 'grr', setup = 'vim.api.nvim_win_set_cursor(0, { 21, 0 })', lands = at(11) }, -- line 21 is dropped, as Telescope did
  { key = 'gri', lands = at(51) },
  { key = 'grt', lands = at(71) },
  { key = 'gO', lands = at(102) },
  { key = 'gW', query = 'show', lands = at(114) },
}

local wheel_setup = [[
  vim.keymap.set('n', '<F5>', function()
    MiniPick.start {
      mappings = { scroll_down = '<ScrollWheelDown>' },
      source = {
        items = vim.tbl_map(tostring, vim.fn.range(1, 100)),
        preview = function(buf) vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.tbl_map(tostring, vim.fn.range(1, 200))) end,
      },
    }
  end)
]]
local function input_mouse(button, action, row, col) vim.rpcrequest(child, 'nvim_input_mouse', button, action, '', 0, row, col) end
local function wheel_row(target)
  local label = 'wheel over ' .. target
  return {
    key = '<F5>',
    setup = wheel_setup,
    label = label,
    action = function(p)
      assert(p.count == 100 and p.preview and p.backdrop, label .. ': must open with a scrollable list, preview and backdrop')
      local row, col = 0, 0 -- above and to the left of all the floats
      if target == 'preview' then
        local pos = lua('return vim.api.nvim_win_get_position(...)', p.preview)
        row, col = pos[1] + 2, pos[2] + 2
      end
      local after = p
      for i, direction in ipairs { 'down', 'up' } do
        local screenrow = row + i
        input_mouse('wheel', direction, screenrow, col)
        local before = after
        after = wait_for(function(next)
          if not next.active then return true end
          local mouse = next.mouse
          return mouse.screenrow == screenrow + 1 and mouse.screencol == col + 1 and (target ~= 'preview' or next.topline ~= before.topline)
        end, label .. ': wheel ' .. direction .. ' must be processed')
        assert(
          after.active and after.preview == p.preview and after.backdrop == p.backdrop,
          label .. ': wheel ' .. direction .. ' must leave all picker windows open'
        )
        assert(after.index == p.index, label .. ': off-list wheel must not move the list')
        if target == 'preview' then
          assert(after.mouse.winid == p.preview, label .. ': mouse must hit the preview')
          assert(
            direction == 'down' and after.topline > before.topline or direction == 'up' and after.topline < before.topline,
            label .. ': preview must scroll ' .. direction
          )
        end
      end
      if target == 'editor' then
        local pos = lua 'return vim.api.nvim_win_get_position(MiniPick.get_picker_state().windows.main)'
        input_mouse('wheel', 'down', pos[1] + 3, pos[2] + 2)
        wait_for(function(next) return next.active and next.index > p.index end, 'wheel over list must reach the picker mapping')
        input_mouse('left', 'press', row + 1, col)
      else
        input '<Esc>'
      end
      closed(label)
      assert(not probe().backdrop, label .. ': backdrop must close')
      assert(lua 'return vim.on_key()' == original_keys, label .. ': no on_key callback may leak')
      assert(lua 'return vim.o.mouse' == original_mouse, label .. ': mouse option must match its original value')
    end,
  }
end

-- The quickfix rows use the file picker so the counts refer to real file matches.
local in_picker = {
  {
    key = '<leader>sf',
    label = '<C-q>',
    action = function(p)
      assert(p.count > 2, 'quickfix fixture needs more than two matches')
      input '<C-q>'
      closed '<C-q>'
      wait_for(function(after) return after.qf == p.count end, '<C-q>: quickfix size must equal match count ' .. p.count)
    end,
  },
  {
    key = '<leader>sf',
    label = '<Tab>/<M-q>',
    action = function(p)
      input '<Tab>'
      wait_for(function(after) return vim.deep_equal(after.marked, { p.inds[1] }) and after.index == p.inds[2] end, 'first Tab must mark and move')
      input '<Tab>'
      wait_for(function(after) return #after.marked == 2 and after.index == p.inds[3] end, 'second Tab must mark and move')
      input '<M-q>'
      closed '<M-q>'
      wait_for(function(after) return after.qf == 2 end, '<M-q>: quickfix must contain two marked items')
    end,
  },
  {
    key = '<leader>sf',
    label = '<S-Tab>',
    action = function(p)
      input '<Tab><Tab><S-Tab>'
      wait_for(function(after) return #after.marked == 3 and after.index == p.inds[2] end, 'S-Tab must toggle the current mark and move back')
      input '<S-Tab>'
      wait_for(
        function(after) return vim.deep_equal(after.marked, { p.inds[1], p.inds[3] }) and after.index == p.inds[1] end,
        'S-Tab on a marked item must unmark it and move back'
      )
      input '<M-q>'
      closed '<S-Tab>'
      wait_for(function(after) return after.qf == 2 end, 'S-Tab: only two marked items must reach quickfix')
    end,
  },
  {
    key = '<leader>sf',
    query = 'lua/config/picker.lua',
    label = '<C-x>',
    action = function(_, windows)
      input '<C-x>'
      closed '<C-x>'
      landing(at(1), '<C-x>')
      wait_for(function(p) return p.windows == windows + 1 end, '<C-x>: choice must add one split')
    end,
  },
  {
    key = '<leader>sf',
    query = 'lua/config/picker.lua',
    label = '<C-d>/<C-u>',
    action = function(p)
      input '<C-d>'
      wait_for(function(after) return after.topline > p.topline end, '<C-d>: preview topline must scroll down')
      input '<C-u>'
      wait_for(function(after) return after.topline == p.topline end, '<C-u>: preview topline must scroll back')
      input '<CR>'
      closed '<C-d>/<C-u>'
      landing(at(1), '<C-d>/<C-u>')
    end,
  },
  wheel_row 'preview',
  wheel_row 'editor',
}

local function reset()
  input '<Esc>'
  wait_for(function(p) return not p.active end, 'reset must stop the picker')
  lua(
    [[
    vim.cmd 'silent! only'
    vim.cmd.buffer(vim.fn.bufnr(... .. '/lua/config/picker.lua'))
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.fn.setqflist({}, 'r')
  ]],
    root
  )
end

local function matched_location(p)
  local file, line = p.chosen:match '^(.-)%z(%d+)%z'
  assert(file and line, 'grep must select a file and line: ' .. vim.inspect(p.chosen))
  return { file = '/' .. file, line = tonumber(line) }
end

local function run(row)
  local label = row.label or row.key
  reset()
  local windows = probe().windows
  if row.setup then lua(row.setup) end
  if row.key ~= 'vim.ui.select' then input(row.key) end
  wait_for(function(p) return p.active end, label .. ' must open a picker')
  if row.query then input(row.query) end
  local before = wait_for(
    function(p) return (row.query == nil or p.query == row.query) and has(p.text) and (row.line == nil or p.line:find(row.line, 1, true)) end,
    label .. ' must preview the current item' .. (row.line and (' on a line with ' .. row.line) or '')
  )
  if row.action then return row.action(before, windows) end
  local expected = row.lands == 'match' and matched_location(before) or row.lands
  input '<CR>'
  if row.check then row.check(label) end
  closed(label)
  if expected then landing(expected, label) end
end

local failures, passed = {}, 0
local function test(label, check)
  print('Checking ' .. label)
  local ok, err = pcall(check)
  if ok then
    passed = passed + 1
  else
    failures[#failures + 1] = label
    print('FAILING: ' .. label .. ' ' .. tostring(err))
  end
end
for _, row in ipairs(rows) do
  test(row.key, function() run(row) end)
end
reset()
lua "_G.client = vim.lsp.start({ name = 'fake', cmd = _G.fake_server, root_dir = vim.fn.getcwd() }, { bufnr = 0 })"
assert(
  vim.wait(3000, function() return lua "return vim.lsp.get_client_by_id(_G.client).initialized and vim.fn.maparg('grr', 'n') ~= ''" end, 20),
  'LspAttach must map grr'
)
for _, row in ipairs(lsp) do
  test(row.key, function() run(row) end)
end
test('grd', function()
  -- grd: one definition jumps straight there, as Telescope did.
  reset()
  input 'grd'
  landing(at(31), 'grd with one result')
  assert(not probe().active, 'grd with one result must not open a picker')
end)
for _, row in ipairs(in_picker) do
  test(row.label, function() run(row) end)
end
test('room inside and between the picker windows', function()
  reset()
  input '<Space>sf'
  wait_for(function(p) return p.active and has(p.text) end, 'files must open with a preview')
  local got = lua [==[
    local main = MiniPick.get_picker_state().windows.main
    local list, preview, backdrop = vim.api.nvim_win_get_config(main), nil, nil
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local config = vim.api.nvim_win_get_config(win)
      if type(config.title) == 'table' and config.title[1][1] == ' Preview ' then preview = { win = win, config = config } end
      if config.zindex == 250 then backdrop = config end
    end
    return {
      prefix = MiniPick.get_picker_opts().window.prompt_prefix,
      list_column = vim.wo[main].statuscolumn, winbar = vim.wo[main].winbar,
      preview_column = vim.wo[preview.win].statuscolumn,
      gap = preview.config.col - (list.col + list.width + 2),
      backdrop = backdrop and { backdrop.col, backdrop.width } or false,
      span = { list.col, preview.config.col + preview.config.width + 2 - list.col },
    }
  ]==]
  input '<Esc>'
  local want = { prefix = '  > ', list_column = '  ', winbar = ' ', preview_column = '  ', gap = 1 }
  for key, value in pairs(want) do
    assert(got[key] == value, ('pad %s: want %s, got %s'):format(key, vim.inspect(value), vim.inspect(got[key])))
  end
  assert(vim.deep_equal(got.backdrop, got.span), 'a backdrop must cover the list, the gap and the preview: ' .. vim.inspect(got))
end)

vim.fn.chanclose(ui)
vim.fn.jobstop(child)
assert(#failures == 0, 'Failing rows: ' .. table.concat(failures, ', '))
print(('PASS: %d rows preview and choose, including in-picker keys and grd'):format(passed))
