-- Node.js and TypeScript through js-debug-adapter (vscode-js-debug).
-- nvim-dap is added in config/dap/init.lua.

local dap = require 'dap'

-- Resolved per session, not at startup: `get_package` raises when mason has
-- never fetched its registry, which on a new machine aborted the rest of
-- init.lua. nvim-dap calls the function when a `pwa-node` config is run
-- (dap.lua:645), so a missing package is reported where it can be acted on.
dap.adapters['pwa-node'] = function(callback, config)
  -- VS Code injects __workspaceFolder into every js-debug config; without it
  -- js-debug drops ${workspaceFolder} defaults (outFiles, rootPath) and
  -- never binds source-mapped breakpoints. nvim-dap does not inject it.
  config.__workspaceFolder = config.__workspaceFolder or vim.fn.getcwd()
  local install_path = require('mason-registry').get_package('js-debug-adapter'):get_install_path()
  callback {
    type = 'server',
    host = 'localhost',
    port = '${port}',
    executable = {
      command = 'node',
      args = { install_path .. '/js-debug/src/dapDebugServer.js', '${port}' },
    },
  }
end

-- launch.json configs written for VS Code use `type: "node"`. VS Code's
-- js-debug extension rewrites that to `pwa-node` before the DAP server sees
-- it; the standalone server never answers an attach typed `node`.
dap.adapters.node = function(callback, config)
  config.type = 'pwa-node'
  dap.adapters['pwa-node'](callback, config)
end

-- js-debug answers setBreakpoints with provisional entries that omit `line`.
-- nvim-dap then keys sign state on a nil line, every breakpoint shares one
-- state table, and the Rejected sign never clears on the later ones
-- (nvim-dap #1501). DAP guarantees response order matches the request, so
-- the line is recoverable by index. Must run before nvim-dap's own handler.
dap.listeners.before.setBreakpoints['js-debug-line'] = function(_, err, response, request)
  if err or not response or not request then return end
  for i, bp in ipairs(response.breakpoints or {}) do
    bp.line = bp.line or (request.breakpoints[i] or {}).line
  end
end

for _, lang in ipairs { 'typescript', 'javascript', 'typescriptreact', 'javascriptreact' } do
  dap.configurations[lang] = {
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'Launch (node --enable-source-maps ./dist/index.js)',
      program = '${workspaceFolder}/dist/index.js',
      cwd = '${workspaceFolder}',
      runtimeArgs = { '--enable-source-maps' },
      sourceMaps = true,
      resolveSourceMapLocations = { '${workspaceFolder}/**', '!**/node_modules/**' },
      skipFiles = { '<node_internals>/**', '**/node_modules/**' },
    },
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'Launch current file',
      program = '${file}',
      cwd = '${workspaceFolder}',
      runtimeArgs = { '--enable-source-maps' },
      sourceMaps = true,
      skipFiles = { '<node_internals>/**', '**/node_modules/**' },
    },
    {
      type = 'pwa-node',
      request = 'launch',
      name = 'NestJS (nest start --debug)',
      runtimeExecutable = 'npx',
      runtimeArgs = { 'nest', 'start', '--debug' },
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      resolveSourceMapLocations = { '${workspaceFolder}/**', '!**/node_modules/**' },
      skipFiles = { '<node_internals>/**', '**/node_modules/**' },
      console = 'integratedTerminal',
    },
    {
      type = 'pwa-node',
      request = 'attach',
      name = 'Attach (port 9229)',
      -- node --inspect listens on 127.0.0.1 only; js-debug's default,
      -- localhost, tries ::1 first on macOS and the attach never answers.
      address = '127.0.0.1',
      port = 9229,
      cwd = '${workspaceFolder}',
      sourceMaps = true,
      skipFiles = { '<node_internals>/**', '**/node_modules/**' },
      restart = true,
    },
  }
end
