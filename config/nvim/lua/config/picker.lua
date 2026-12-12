-- The fuzzy picker: mini.pick and mini.extra from the installed mini.nvim,
-- behind the keys the previous picker had, with the same flags for rg.
--
-- Every picker with something to show has a preview beside the list (above
-- it under 120 columns), including the ones mini ships without a useful one
-- (commands, the picker list, code actions). mini.pick's own preview replaces
-- the list on <Tab>; this adds a second window that follows the current item.
-- mini.pick has no event for moving in the list, so while a picker is open a
-- timer refreshes the preview when the list is redrawn.

local api = vim.api
local map = vim.keymap.set
local pick, extra = require 'mini.pick', require 'mini.extra'

-- The rg flags: dotfiles are searched, .git is not. mini.pick has
-- no option for rg's flags; rg's config file is rg's documented way. It is set
-- only while a picker runs (MiniPick.start returns when the picker closes), so
-- other rg runs (grug-far) are unaffected.
local rg_config = vim.fn.stdpath 'config' .. '/rg/picker.ripgreprc'
local function with_rg(f)
  return function(...)
    local previous = vim.env.RIPGREP_CONFIG_PATH
    vim.env.RIPGREP_CONFIG_PATH = rg_config
    local ok, result = pcall(f, ...)
    vim.env.RIPGREP_CONFIG_PATH = previous
    if not ok then error(result, 0) end
    return result
  end
end

-- As the previous picker's grep_string: a characterwise selection is searched whole,
-- anything else searches the word under the cursor.
local function word()
  local mode = vim.fn.mode()
  if mode ~= 'v' then
    if mode ~= 'n' then api.nvim_feedkeys(vim.keycode '<Esc>', 'nx', false) end
    return vim.fn.expand '<cword>'
  end
  local text = table.concat(vim.fn.getregion(vim.fn.getpos 'v', vim.fn.getpos '.', { type = mode }), '\n')
  -- 'x' leaves Visual mode now; a queued <Esc> would close the picker.
  api.nvim_feedkeys(vim.keycode '<Esc>', 'nx', false)
  return text
end

-- Preview lines for a user command: what :command knows about it.
local function command_lines(name)
  local command = api.nvim_get_commands({})[name] or api.nvim_buf_get_commands(0, {})[name]
  if not command then return { ':' .. name, '', 'A built-in command: see :help :' .. name } end
  local lines = { ':' .. name, '' }
  for _, key in ipairs { 'definition', 'nargs', 'range', 'bang', 'bar', 'complete' } do
    local value = command[key]
    if value ~= nil and value ~= '' and value ~= false then lines[#lines + 1] = ('%-10s  %s'):format(key, tostring(value)) end
  end
  return lines
end

-- Shows a help tag's section in buf, as :help would open it.
local function help_preview(buf, tag)
  local found = vim.fn.globpath(vim.o.runtimepath, 'doc/tags', false, true)
  for _, tags in ipairs(found) do
    for line in io.lines(tags) do
      local name, file = line:match '^([^\t]+)\t([^\t]+)\t'
      if name == tag then
        local path = vim.fs.dirname(tags) .. '/' .. file
        local lines = vim.fn.readfile(path)
        api.nvim_buf_set_lines(buf, 0, -1, false, lines)
        vim.bo[buf].filetype = 'help'
        local marker = '*' .. tag .. '*'
        for lnum, text in ipairs(lines) do
          if text:find(marker, 1, true) then return lnum end
        end
        return 1
      end
    end
  end
  api.nvim_buf_set_lines(buf, 0, -1, false, { tag, '', 'No help found.' })
end

-- Preview lines for a code action: its kind, then each edit it makes.
local function code_action_lines(action)
  local lines = { action.title or '', '' }
  if action.kind then lines[#lines + 1] = 'kind  ' .. action.kind end
  local edit = action.edit or {}
  local changes = vim.deepcopy(edit.changes or {})
  for _, change in ipairs(edit.documentChanges or {}) do
    if change.textDocument then changes[change.textDocument.uri] = change.edits end
  end
  for uri, edits in pairs(changes) do
    lines[#lines + 1] = ''
    lines[#lines + 1] = vim.fn.fnamemodify(vim.uri_to_fname(uri), ':~:.')
    for _, text_edit in ipairs(edits) do
      local start = text_edit.range.start
      lines[#lines + 1] = ('  line %d:'):format(start.line + 1)
      for _, text in ipairs(vim.split(text_edit.newText, '\n')) do
        lines[#lines + 1] = '  + ' .. text
      end
    end
  end
  if vim.tbl_isempty(changes) then
    lines[#lines + 1] = action.command and ('runs ' .. (action.command.command or action.command)) or 'The server works out the edit when chosen.'
  end
  return lines
end

-- The list and the preview: side by side from 120 columns, preview on top below that,
-- with GAP blank cells between their borders. row and col place a float's border.
local side, GAP = {}, 1
local function rects()
  local lines, columns = vim.o.lines, vim.o.columns
  local height, width = math.floor(0.7 * lines), math.floor(0.9 * columns)
  local row, col = math.floor(0.5 * (lines - height)), math.floor(0.5 * (columns - width))
  if columns >= 120 then
    local list = math.floor(0.42 * width)
    local at = col + list + 2 + GAP
    return { height = height, width = list, row = row, col = col }, { height = height, width = width - list - 2 - GAP, row = row, col = at }
  end
  local list = math.floor(0.4 * height)
  return { height = list, width = width, row = row + height - list, col = col }, { height = height - list - 2 - GAP, width = width, row = row, col = col }
end

-- A blank float under the list and the preview, so the gap between them shows no
-- editor text. Default background, so kitty's blur still shows through.
local function backdrop_rect()
  local list, preview = rects()
  local row, col = math.min(list.row, preview.row), math.min(list.col, preview.col)
  return {
    relative = 'editor',
    row = row,
    col = col,
    width = math.max(list.col + list.width, preview.col + preview.width) + 2 - col,
    height = math.max(list.row + list.height, preview.row + preview.height) + 2 - row,
  }
end

-- Room inside each picker window: two blank columns before the text, and on the list a
-- blank row under the prompt (which mini draws in the top border). Both are plain
-- window options; mini counts list rows with nvim_win_get_height, which leaves out
-- the winbar.
local function pad(win, prompt_row)
  vim.wo[win].statuscolumn = '  '
  if prompt_row then
    vim.wo[win].winbar = ' '
    vim.wo[win].winhighlight = vim.wo[win].winhighlight .. ',WinBar:MiniPickNormal,WinBarNC:MiniPickNormal'
  end
end

local function show()
  local state = pick.get_picker_state()
  if not (state and side.win and api.nvim_win_is_valid(side.win)) then return end
  local main = state.buffers.main
  if not (main and api.nvim_buf_is_valid(main)) then return end
  -- get_picker_matches copies the match list. Call it only after a redraw,
  -- and keep the preview scroll position while the selected item is unchanged.
  local tick = api.nvim_buf_get_changedtick(main)
  if tick == side.tick then return end
  side.tick = tick
  local item = (pick.get_picker_matches() or {}).current
  if item == side.item then return end
  side.item = item
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  api.nvim_win_set_buf(side.win, buf)
  pad(side.win) -- a new buffer brings the window's options back to their defaults
  if item ~= nil then
    local ok, err = pcall(side.preview, buf, item)
    if ok then
      api.nvim_win_call(side.win, function() vim.cmd 'normal! zz' end)
    else
      api.nvim_buf_set_lines(buf, 0, -1, false, vim.split('Preview failed: ' .. tostring(err), '\n'))
    end
  end
  vim.cmd.redraw()
end

local function scroll_preview(keys)
  return function()
    if side.win and api.nvim_win_is_valid(side.win) then
      api.nvim_win_call(side.win, function() vim.cmd('normal! ' .. vim.keycode(keys)) end)
      vim.cmd.redraw()
    end
  end
end

local wheel_scroll = {
  [vim.keycode '<ScrollWheelDown>'] = scroll_preview '<C-d>',
  [vim.keycode '<ScrollWheelUp>'] = scroll_preview '<C-u>',
  [vim.keycode '<ScrollWheelLeft>'] = scroll_preview 'zH',
  [vim.keycode '<ScrollWheelRight>'] = scroll_preview 'zL',
}

-- mini.pick (checked at 1345d19 and c39cb5e) stops on any mouse event outside its list,
-- judged by v:mouse_winid after its getcharstr() call. Neovim 0.13 no longer runs vim.on_key
-- for keys getchar consumes, so the wheel is handled in getcharstr itself: while a picker is
-- open it keeps reading past a wheel event outside the list, scrolling the preview when the
-- pointer is over it. Wrapped at load, since mini.pick is already inside its first
-- getcharstr() call when MiniPickStart runs.
local getcharstr = vim.fn.getcharstr
vim.fn.getcharstr = function(...)
  while true do
    local char = getcharstr(...)
    local scroll = wheel_scroll[char]
    if not scroll or not pick.is_picker_active() then return char end
    local win = vim.v.mouse_winid
    if win == pick.get_picker_state().windows.main then return char end
    if win == side.win then scroll() end
  end
end

local group = api.nvim_create_augroup('picker-side-preview', { clear = true })
api.nvim_create_autocmd('User', {
  group = group,
  pattern = 'MiniPickStart',
  callback = function()
    if not pick.is_picker_active() then return end
    local _, rect = rects()
    side.preview, side.tick, side.item = pick.get_picker_opts().source.preview, nil, nil
    rect.relative, rect.style, rect.focusable, rect.zindex = 'editor', 'minimal', false, 251
    rect.mouse = true -- let getmousepos distinguish the preview from the editor
    -- Titled at the left like the list's prompt.
    rect.border, rect.title, rect.title_pos = 'rounded', ' Preview ', 'left'
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    side.win = api.nvim_open_win(buf, false, rect)
    -- Kitty's background blur shows through cells with the default background.
    vim.wo[side.win].winhighlight = 'NormalFloat:Normal,FloatBorder:MiniPickBorder,FloatTitle:MiniPickPrompt'
    pad(side.win)
    local main = pick.get_picker_state().windows.main
    pad(main, true)
    local back = backdrop_rect()
    back.style, back.focusable, back.zindex, back.border = 'minimal', false, 250, 'none'
    local back_buf = api.nvim_create_buf(false, true)
    vim.bo[back_buf].bufhidden = 'wipe'
    side.backdrop = api.nvim_open_win(back_buf, false, back)
    vim.wo[side.backdrop].winhighlight = 'NormalFloat:Normal'
    side.timer = assert(vim.uv.new_timer())
    side.timer:start(0, 60, vim.schedule_wrap(show))
  end,
})
api.nvim_create_autocmd('User', {
  group = group,
  pattern = 'MiniPickStop',
  callback = function()
    if side.timer then
      side.timer:stop()
      side.timer:close()
    end
    for _, win in pairs { side.win, side.backdrop } do
      if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    end
    side.timer, side.win, side.backdrop = nil, nil, nil
  end,
})

api.nvim_create_autocmd('VimResized', {
  group = group,
  callback = function()
    if not (side.win and api.nvim_win_is_valid(side.win)) then return end
    local _, rect = rects()
    rect.relative = 'editor'
    api.nvim_win_set_config(side.win, rect)
    if side.backdrop and api.nvim_win_is_valid(side.backdrop) then api.nvim_win_set_config(side.backdrop, backdrop_rect()) end
  end,
})

local function mark_and_move(step)
  return function()
    local matches = pick.get_picker_matches()
    if not matches.current_ind then return end
    local marked = vim.deepcopy(matches.marked_inds)
    local index = vim.fn.index(marked, matches.current_ind)
    if index < 0 then
      marked[#marked + 1] = matches.current_ind
    else
      table.remove(marked, index + 1)
    end
    local current = vim.fn.index(matches.all_inds, matches.current_ind)
    local next_ind = (current + step) % #matches.all_inds + 1
    pick.set_picker_match_inds(marked, 'marked')
    pick.set_picker_match_inds({ matches.all_inds[next_ind] }, 'current')
  end
end

-- The previous picker's fzf sorter matched each space-separated word fuzzily, in any
-- order. mini.pick reads 'ab c' as 'ab' then 'c', both verbatim, so a query
-- like "search files" found nothing. One word keeps mini's own matching.
local function match_words(stritems, inds, query, opts)
  local words = vim.split(table.concat(query), '%s+', { trimempty = true })
  -- "word " (space typed, next word not yet) must match as "word".
  if #words < 2 then return pick.default_match(stritems, inds, #words == 1 and vim.split(words[1], '') or query, opts) end
  for _, w in ipairs(words) do
    inds = pick.default_match(stritems, inds, vim.split(w, ''), { sync = true })
    -- nil: a newer key arrived mid-match, and its own match replaces this one.
    if inds == nil or #inds == 0 then return inds end
  end
  -- Rank by the words joined, so "search files" puts [S]earch [F]iles first;
  -- items with the words in another order follow.
  local ranked = pick.default_match(stritems, inds, vim.split(table.concat(words), ''), { sync = true })
  if ranked == nil then return nil end
  local seen = {}
  for _, i in ipairs(ranked) do
    seen[i] = true
  end
  for _, i in ipairs(inds) do
    if not seen[i] then ranked[#ranked + 1] = i end
  end
  return ranked
end

pick.setup {
  source = { match = match_words },
  -- The previous picker's keys where they differ from mini's: <C-x> splits, <Tab>
  -- marks, <M-q> sends the marked items and <C-q> all of them to the
  -- quickfix list, <C-u>/<C-d> scroll the preview.
  mappings = {
    choose_in_split = '<C-x>',
    choose_marked = '<M-q>',
    mark = '',
    toggle_info = '<C-/>',
    delete_left = '',
    toggle_preview = '',
    stop = '<Esc>',
    scroll_down = '<PageDown>',
    scroll_up = '<PageUp>',
    scroll_left = '<M-f>',
    scroll_right = '<M-k>',
    mark_next = { char = '<Tab>', func = mark_and_move(1) },
    mark_previous = { char = '<S-Tab>', func = mark_and_move(-1) },
    send_all = {
      char = '<C-q>',
      func = function()
        local all = pick.get_picker_matches().all
        if not all or #all == 0 then return end
        pick.default_choose_marked(all)
        return true
      end,
    },
    preview_down = { char = '<C-d>', func = scroll_preview '<C-d>' },
    preview_up = { char = '<C-u>', func = scroll_preview '<C-u>' },
    preview_left = { char = '<C-f>', func = scroll_preview 'zH' },
    preview_right = { char = '<C-k>', func = scroll_preview 'zL' },
  },
  window = {
    prompt_prefix = '  > ',
    config = function()
      local rect = rects()
      rect.anchor = 'NW'
      return rect
    end,
  },
}
extra.setup()

local function code_action_preview(item)
  local action = type(item) == 'table' and (item.action or item) or {}
  return action.title and code_action_lines(action) or { tostring(type(item) == 'table' and (item.title or item.name) or item) }
end
vim.ui.select = function(items, opts, on_choice)
  opts = opts or {}
  if not opts.preview_item and opts.kind == 'codeaction' then opts.preview_item = code_action_preview end
  opts.preview_item = opts.preview_item
    or function(item) return vim.split(opts.format_item and opts.format_item(item) or type(item) == 'string' and item or vim.inspect(item), '\n') end
  return pick.ui_select(items, opts, on_choice)
end

-- <leader>ss: every picker by name, previewing its help.
pick.registry.registry = function()
  local names = vim.tbl_keys(pick.registry)
  table.sort(names)
  local chosen = pick.start {
    source = {
      items = names,
      name = 'Pickers',
      choose = function() end,
      preview = function(buf, name)
        local tag = (pick.builtin[name] and 'MiniPick.builtin.' or 'MiniExtra.pickers.') .. name .. '()'
        local lnum = help_preview(buf, tag)
        if lnum then api.nvim_win_call(side.win, function() api.nvim_win_set_cursor(0, { lnum, 0 }) end) end
      end,
    },
  }
  if chosen then return with_rg(pick.registry[chosen])() end
end

local function show_with_icons(buf, items, query) pick.default_show(buf, items, query, { show_icons = true }) end

-- <leader>s/: rg over the open files as you type, as the previous picker's grep_open_files.
local function grep_open_files()
  local paths = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local name = api.nvim_buf_get_name(buf)
    if vim.bo[buf].buflisted and vim.bo[buf].buftype == '' and name ~= '' and vim.uv.fs_stat(name) then paths[#paths + 1] = vim.fn.fnamemodify(name, ':.') end
  end
  local process = { kill = function() end }
  local function match(_, _, query)
    process:kill()
    local querytick = pick.get_querytick()
    if #query == 0 or #paths == 0 then return pick.set_picker_items({}, { do_match = false, querytick = querytick }) end
    local command =
      { 'rg', '--column', '--line-number', '--no-heading', '--field-match-separator', '\\x00', '--color=never', '--smart-case', '--', table.concat(query) }
    vim.list_extend(command, paths)
    process = pick.set_picker_items_from_cli(command, { set_items_opts = { do_match = false, querytick = querytick } })
  end
  return pick.start {
    source = {
      name = 'Live Grep in Open Files',
      items = {},
      match = match,
      show = show_with_icons,
    },
  }
end

local b, e = pick.builtin, extra.pickers
map('n', '<leader>sh', b.help, { desc = '[S]earch [H]elp' })
map('n', '<leader>sk', e.keymaps, { desc = '[S]earch [K]eymaps' })
map('n', '<leader>sf', with_rg(b.files), { desc = '[S]earch [F]iles' })
map('n', '<leader>ss', pick.registry.registry, { desc = '[S]earch [S]elect picker' })
map({ 'n', 'v' }, '<leader>sw', with_rg(function() b.grep { pattern = word(), method = 'plain' } end), { desc = '[S]earch current [W]ord' })
map('n', '<leader>sg', with_rg(b.grep_live), { desc = '[S]earch by [G]rep' })
map('n', '<leader>sd', e.diagnostic, { desc = '[S]earch [D]iagnostics' })
map('n', '<leader>sr', with_rg(b.resume), { desc = '[S]earch [R]esume' })
map('n', '<leader>s.', e.oldfiles, { desc = '[S]earch Recent Files ("." for repeat)' })
map('n', '<leader>sv', function() e.visit_paths() end, { desc = '[S]earch [V]isited files, frequent and recent first' })
-- mini.extra previews a command as its raw table.
local function command_preview(buf, item) api.nvim_buf_set_lines(buf, 0, -1, false, command_lines(item)) end
map('n', '<leader>sc', function() e.commands(nil, { source = { preview = command_preview } }) end, { desc = '[S]earch [C]ommands' })
map('n', '<leader><leader>', b.buffers, { desc = '[ ] Find existing buffers' })
map('n', '<leader>/', function() e.buf_lines { scope = 'current' } end, { desc = '[/] Fuzzily search in current buffer' })
map('n', '<leader>s/', with_rg(grep_open_files), { desc = '[S]earch [/] in Open Files' })
-- The config folder is a symlink; its real path keeps the listed paths short.
local config_dir = vim.uv.fs_realpath(vim.fn.stdpath 'config')
map(
  'n',
  '<leader>sn',
  with_rg(
    function()
      b.cli({ command = { 'rg', '--files', '--follow', '--color=never' } }, {
        source = { cwd = config_dir, name = 'Neovim Files', show = show_with_icons },
      })
    end
  ),
  { desc = '[S]earch [N]eovim files' }
)

-- The previous picker dropped references on the current line, and jumped if one result is left.
local function goto_or_pick(method, title)
  return function()
    local path, line = api.nvim_buf_get_name(0), api.nvim_win_get_cursor(0)[1]
    local opts = {
      on_list = function(list)
        local items = list.items
        if method == 'references' then items = vim.tbl_filter(function(item) return item.filename ~= path or item.lnum ~= line end, items) end
        if #items == 0 then return vim.notify('No ' .. title:lower() .. ' found') end
        if #items == 1 then
          vim.cmd "normal! m'"
          return pick.default_choose(vim.tbl_extend('force', items[1], { path = items[1].filename }))
        end
        for _, item in ipairs(items) do
          item.path = item.filename
          item.text = ('%s│%d│%d│ %s'):format(vim.fn.fnamemodify(item.path, ':.'), item.lnum, item.col, item.text or '')
        end
        return pick.start { source = { name = title, items = items, show = show_with_icons } }
      end,
    }
    if method == 'references' then return vim.lsp.buf.references({ includeDeclaration = true }, opts) end
    vim.lsp.buf[method](opts)
  end
end

api.nvim_create_autocmd('LspAttach', {
  group = api.nvim_create_augroup('picker-lsp-attach', { clear = true }),
  callback = function(event)
    local function set(lhs, rhs, desc) map('n', lhs, rhs, { buffer = event.buf, desc = desc }) end
    set('grr', goto_or_pick('references', 'References'), '[G]oto [R]eferences')
    set('gri', goto_or_pick('implementation', 'Implementations'), '[G]oto [I]mplementation')
    set('grd', goto_or_pick('definition', 'Definitions'), '[G]oto [D]efinition')
    set('gO', function() e.lsp { scope = 'document_symbol' } end, 'Open Document Symbols')
    set('gW', function() e.lsp { scope = 'workspace_symbol_live' } end, 'Open Workspace Symbols')
    set('grt', goto_or_pick('type_definition', 'Type Definitions'), '[G]oto [T]ype Definition')
  end,
})
