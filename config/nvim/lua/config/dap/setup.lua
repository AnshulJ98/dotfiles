-- Debugging for Node.js/TypeScript (config/dap/js.lua), Go (config/dap/go.lua)
-- and Python (config/dap/python.lua): the session controls. Required by
-- config/dap/init.lua, which owns the plugin list.

-- Values are capped so large payloads do not wrap the code line; inline
-- virtual text spanning many screen rows stalls redraw on cursor movement.
-- Full values remain reachable via hover (<leader>dh) and the scopes pane.
require('nvim-dap-virtual-text').setup {
  enabled = false,
  display_callback = function(variable, _, _, _, options)
    local value = variable.value:gsub('%s+', ' ')
    -- strcharpart, not sub: js-debug's summaries are full of multibyte glyphs
    -- (…, ƒ) and a byte slice through one renders as <e2>.
    if vim.fn.strchars(value) > 50 then value = vim.fn.strcharpart(value, 0, 50) .. '…' end
    if options.virt_text_pos == 'inline' then return ' = ' .. value end
    return variable.name .. ' = ' .. value
  end,
}

-- nvim-dap-virtual-text refreshes on every `variables` response, and both
-- consumers (nvim-dap, dap-view scopes) request variables per scope per stop.
-- Each refresh clears all extmarks and re-runs the treesitter locals query
-- over the whole buffer. Coalescing the burst into one refresh 20 ms after the
-- last response cut the per-step main-loop stall from 19 ms to 8 ms on a
-- 1100-line file (3 scopes) and from 37 ms to 17 ms on a 3300-line file, with
-- no visible delay (measured while nvim-dap-ui was still a third consumer).
-- The slot is assigned once in setup; DapVirtualTextToggle does not reassign
-- it.
do
  local variables = require('dap').listeners.after.variables
  local refresh = variables['nvim-dap-virtual-text']
  local pending
  variables['nvim-dap-virtual-text'] = function(session)
    if pending then
      pending:stop()
      pending:close()
    end
    pending = vim.defer_fn(function()
      pending = nil
      refresh(session)
    end, 20)
  end
end

require 'config.dap.view'

local dap = require 'dap'

-- js-debug nests the real program under wrapper sessions (`nest start`
-- spawns `node dist/main`), and a stop focuses the innermost one.
-- dap.terminate() and dap.restart() act on the focused session only, which
-- leaves the wrapper alive holding the HTTP port; the next launch then
-- fails with EADDRINUSE. Terminate the whole hierarchy from the root, and
-- restart from the root's configuration once every session is gone.
local function root_session()
  local session = dap.session()
  if not session then return end
  while session.parent do
    session = session.parent
  end
  return session
end
local function terminate_debuggee()
  local root = root_session()
  if not root then return dap.terminate() end
  dap.set_session(root)
  dap.terminate { hierarchy = true }
end
local function restart_debuggee()
  local root = root_session()
  if not root then return end
  local config = root.config
  dap.set_session(root)
  local fired = false
  dap.terminate {
    hierarchy = true,
    on_done = vim.schedule_wrap(function()
      if fired then return end -- on_done fires once per session in the hierarchy
      fired = true
      vim.wait(5000, function() return vim.tbl_count(dap.sessions()) == 0 end, 100)
      dap.run(config)
    end),
  }
end

-- Sessions are closed only by terminate/disconnect; quitting with one active
-- orphans the detached adapter process. The terminal job (the debuggee) is
-- reaped by nvim's own exit.
vim.api.nvim_create_autocmd('VimLeavePre', {
  group = vim.api.nvim_create_augroup('dap_cleanup', { clear = true }),
  callback = function()
    for _, session in pairs(dap.sessions()) do
      pcall(function() session:close() end)
    end
  end,
})

-- Shift-F5 and Ctrl-Shift-F5 are VS Code's stop and restart.
vim.keymap.set('n', '<F5>', function() dap.continue() end, { desc = 'Debug: Start/Continue' })
vim.keymap.set('n', '<F1>', function() dap.step_into() end, { desc = 'Debug: Step Into' })
vim.keymap.set('n', '<F2>', function() dap.step_over() end, { desc = 'Debug: Step Over' })
vim.keymap.set('n', '<F3>', function() dap.step_out() end, { desc = 'Debug: Step Out' })
vim.keymap.set('n', '<S-F5>', terminate_debuggee, { desc = 'Debug: Terminate' })
vim.keymap.set('n', '<C-S-F5>', restart_debuggee, { desc = 'Debug: Restart' })
vim.keymap.set('n', '<F8>', '<cmd>DapViewToggle<CR>', { desc = 'Debug: Toggle DAP View' })
vim.keymap.set('n', '<leader>dt', terminate_debuggee, { desc = 'Debug: [T]erminate' })
vim.keymap.set('n', '<leader>dr', restart_debuggee, { desc = 'Debug: [R]estart' })
vim.keymap.set('n', '<leader>dc', function() dap.run_to_cursor() end, { desc = 'Debug: Run to [C]ursor' })
vim.keymap.set('n', '<leader>dl', function() dap.run_last() end, { desc = 'Debug: Run [L]ast' })
vim.keymap.set('n', '<leader>dp', function() dap.pause() end, { desc = 'Debug: [P]ause' })
vim.keymap.set('n', '<leader>d[', function() dap.up() end, { desc = 'Debug: Frame up (caller)' })
vim.keymap.set('n', '<leader>d]', function() dap.down() end, { desc = 'Debug: Frame down (callee)' })
vim.keymap.set('n', '<leader>b', function() dap.toggle_breakpoint() end, { desc = 'Debug: Toggle Breakpoint' })
-- F9 is VS Code's breakpoint key; the editor uses no function keys of its own.
vim.keymap.set('n', '<F9>', function() dap.toggle_breakpoint() end, { desc = 'Debug: Toggle Breakpoint' })
vim.keymap.set('n', '<leader>B', function() dap.set_breakpoint(vim.fn.input 'Breakpoint condition: ') end, { desc = 'Debug: Set Breakpoint' })
-- A logpoint prints its message (with {expr} interpolation) instead of stopping.
vim.keymap.set('n', '<leader>dL', function() dap.set_breakpoint(nil, nil, vim.fn.input 'Log message: ') end, { desc = 'Debug: Set [L]ogpoint' })
vim.keymap.set('n', '<leader>dv', '<cmd>DapVirtualTextToggle<CR>', { desc = 'Debug: Toggle [V]irtual text' })

-- Where the stopped frame is shown. nvim-dap's default, `uselast`, targets the
-- previously focused window whenever the current one holds a terminal or the
-- panel: a dap-view pane there has winfixbuf and the jump is skipped without
-- a message. `useopen` finds the window already showing the file.
dap.defaults.fallback.switchbuf = 'usevisible,useopen,uselast'

vim.fn.sign_define('DapBreakpoint', { text = '●', texthl = 'DiagnosticError', numhl = 'DiagnosticError' })
vim.fn.sign_define('DapBreakpointCondition', { text = '◆', texthl = 'DiagnosticWarn', numhl = 'DiagnosticWarn' })
vim.fn.sign_define('DapLogPoint', { text = '◉', texthl = 'DiagnosticInfo', numhl = 'DiagnosticInfo' })
vim.fn.sign_define('DapStopped', { text = '▶', texthl = 'DiagnosticOk', linehl = 'DapStoppedLine', numhl = 'DiagnosticOk' })
vim.fn.sign_define('DapBreakpointRejected', { text = '✖', texthl = 'DiagnosticError', numhl = 'DiagnosticError' })

local widgets = require 'config.dap.widgets'
require 'config.dap.go'
require 'config.dap.js'
require 'config.dap.python'

-- Per adapter type: the exception filters for each level of the <leader>dE
-- cycle, and how <leader>dy serialises a value. js-debug's filters are `all`
-- (caught) and `uncaught`; debugpy's are `raised` and `uncaught`. Both start
-- at none, as in VS Code's js-debug panel; debugpy alone would break on
-- uncaught exceptions. debugpy answers `evaluate` with the value's repr, so a
-- str comes back quoted with \n escapes; the Python expression wraps the JSON
-- in an object whose repr is the JSON itself. The `clipboard` context skips
-- the length cap debugpy puts on repl values.
local languages = {
  ['pwa-node'] = {
    filters = { {}, { 'uncaught' }, { 'all' } },
    json = function(expr) return 'JSON.stringify(' .. expr .. ', null, 2)', 'repl' end,
  },
  python = {
    filters = { {}, { 'uncaught' }, { 'raised', 'uncaught' } },
    json = function(expr)
      local dumps = "__import__('json').dumps(" .. expr .. ', indent=2, default=str)'
      return "type('JSON', (), {'__repr__': lambda self, text=" .. dumps .. ': text})()', 'clipboard'
    end,
  },
}
local exception_labels = { 'none', 'uncaught', 'caught and uncaught' }
for type, language in pairs(languages) do
  dap.defaults[type].exception_breakpoints = language.filters[1]
end

-- Cycles none -> uncaught -> caught and uncaught for the running sessions
-- (attached children included) and every later one, in every language.
local exception_index = 1
vim.keymap.set('n', '<leader>dE', function()
  exception_index = exception_index % #exception_labels + 1
  for type, language in pairs(languages) do
    dap.defaults[type].exception_breakpoints = language.filters[exception_index]
  end
  local function apply(sessions)
    for _, session in pairs(sessions) do
      local language = languages[session.config.type]
      if language then session:set_exception_breakpoints(language.filters[exception_index]) end
      apply(session.children)
    end
  end
  apply(dap.sessions())
  vim.notify('Break on exceptions: ' .. exception_labels[exception_index], vim.log.levels.INFO)
end, { desc = 'Debug: Cycle [E]xception breakpoints' })

vim.keymap.set('n', '<leader>dy', function()
  local session = dap.session()
  if not session then return end
  local language = languages[session.config.type]
  if not language then
    vim.notify('No JSON yank for ' .. session.config.type, vim.log.levels.WARN)
    return
  end
  local expr = widgets.expr_under_cursor()
  local expression, context = language.json(expr)
  session:request('evaluate', {
    expression = expression,
    context = context,
    frameId = (session.current_frame or {}).id,
  }, function(err, resp)
    if err then
      vim.notify(tostring(err), vim.log.levels.ERROR)
      return
    end
    vim.fn.setreg('+', resp.result)
    vim.notify('Yanked ' .. expr .. ' to clipboard', vim.log.levels.INFO)
  end)
end, { desc = 'Debug: [Y]ank variable as JSON' })
