-- Reading view for markdown, on md-render.nvim. <leader>mr swaps the window
-- between source and a read-only rendering. Images and diagrams are read in the
-- browser: <leader>mp through the mpls language server (config.lsp), which
-- updates as you type, <leader>mg through go-grip, with GitHub's stylesheet,
-- <leader>mh as the page of the repo's built site.
-- Unlike render-markdown's wrapped tables (virt_lines over conceal_lines), every
-- screen row here is a buffer line, so j/k and <C-d> move one row at a time.
local MARGIN = 3 -- columns each side, about VS Code's 26px preview padding

-- The colours of the editing view: render-markdown's H1 colour (colorscheme.lua)
-- for every heading level, its inline-code background on @markup.raw, and in the
-- window, @markup.strong bold, bullet-blue list markers and @markup.link links.
-- md-render defines its groups with default = true, so these win.
local function highlights()
  local function hl(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end
  local band = hl 'RenderMarkdownH1Bg'
  for level = 1, 6 do
    vim.api.nvim_set_hl(0, 'MdRenderH' .. level, { fg = band.fg or hl('@markup.heading').fg, bg = band.bg, bold = true })
  end
  vim.api.nvim_set_hl(0, 'MdReadingBand', { bg = band.bg })
  vim.api.nvim_set_hl(0, 'MdRenderInlineCode', { fg = hl('@markup.raw').fg, bg = hl('RenderMarkdownCodeInline').bg })
end

-- Full-width bands: md-render colours only the heading text, so a decoration
-- provider paints the row behind each MdRenderH highlight. Drawn per redraw,
-- so md-render's rebuilds need no hook, and nothing is added to the buffer.
local band_ns = vim.api.nvim_create_namespace 'markdown-reading-band'
local band_rows = {}
vim.api.nvim_set_decoration_provider(band_ns, {
  on_win = function(_, _, buf, top, bot)
    if not vim.b[buf].md_render then return false end
    band_rows = {}
    local marks = vim.api.nvim_buf_get_extmarks(buf, -1, { top, 0 }, { bot, -1 }, { details = true, type = 'highlight' })
    for _, mark in ipairs(marks) do
      if tostring(mark[4].hl_group):match '^MdRenderH%d$' then band_rows[mark[2]] = true end
    end
  end,
  on_line = function(_, _, buf, row)
    if band_rows[row] then
      vim.api.nvim_buf_set_extmark(buf, band_ns, row, 0, {
        end_row = row + 1,
        hl_group = 'MdReadingBand',
        hl_eol = true,
        priority = 1, -- under md-render's own highlights
        ephemeral = true,
      })
    end
  end,
})

-- Render at the window's width less both margins: the default 80-column cap
-- truncated wide tables. The statuscolumn supplies the left margin.
local function fit(win) vim.g.md_render_max_width = math.max(20, vim.api.nvim_win_get_width(win) - 2 * MARGIN) end

-- mpls shows the Markdown buffer entered last, so this works from the reading
-- view too, where no client is attached.
local function mpls_preview()
  local client = vim.lsp.get_clients({ name = 'mpls' })[1]
  if not client then return vim.notify('mpls is not running', vim.log.levels.WARN) end
  client:exec_cmd { title = 'Preview markdown with mpls', command = 'open-preview' }
end

local function markdown_path() return (vim.api.nvim_buf_get_name(0):gsub(' %[render%]$', '')) end

-- mdd draws directly in a graphics terminal, not in an nvim terminal buffer.
local function mdd_preview()
  local block = vim.env.REX_BLOCK
  if not block then return vim.notify('Open nvim inside Rex to use mddog', vim.log.levels.WARN) end
  local mdd = vim.fn.exepath 'mdd-d2'
  if mdd == '' then mdd = vim.fn.exepath 'mdd' end
  if mdd == '' then return vim.notify('mddog (mdd) is not installed', vim.log.levels.WARN) end
  local file = markdown_path()
  if vim.fn.filereadable(file) == 0 then return vim.notify('Save the Markdown file first', vim.log.levels.WARN) end
  vim.system({ 'rex', 'split', '-b', block, '--shell=none', '--', mdd, file }, { text = true }, function(result)
    if result.code ~= 0 then vim.schedule(function() vim.notify('Rex split failed: ' .. result.stderr, vim.log.levels.ERROR) end) end
  end)
end

-- On the Mac the default browser is Safari, whose HTTPS-only mode refuses
-- http://localhost.
local function browse(url)
  if vim.fn.has 'mac' == 1 then
    vim.system { 'open', '-a', 'Brave Browser', url }
  else
    vim.ui.open(url)
  end
end

-- sites.txt lists "<source-folder> <output-file>" per site. The deepest
-- match owns the file. Page ids follow html-docs-microsite build.py at c7e2a40.
local function site_preview()
  local file = vim.fs.normalize(markdown_path())
  local list = vim.fs.find('sites.txt', { upward = true, path = vim.fs.dirname(file), type = 'file' })[1]
  if not list then return vim.notify('No sites.txt above this file', vim.log.levels.WARN) end
  local root = vim.fs.dirname(list)
  local source, output
  for line in io.lines(list) do
    local src, out = line:match '^%s*([^#%s]%S*)%s+(%S+)'
    local dir = src and vim.fs.normalize(root .. '/' .. src)
    if dir and vim.startswith(file, dir .. '/') and (not source or #dir > #source) then
      source, output = dir, out
    end
  end
  if not source then return vim.notify('No site in sites.txt holds this file', vim.log.levels.WARN) end
  local html = root .. '/' .. output
  if vim.fn.filereadable(html) == 0 then return vim.notify('Build the microsite first: ' .. html, vim.log.levels.WARN) end
  local parts = {}
  for part in file:sub(#source + 2):gmatch '[^/]+' do
    parts[#parts + 1] = part:gsub('^%d+[-_. ]*', ''):gsub('%.[mM][dD]$', '')
  end
  local id = table.concat(parts, '-'):lower():gsub('[^a-z0-9-]+', '-'):gsub('^-+', ''):gsub('-+$', '')
  browse(vim.uri_from_fname(html) .. '#' .. (id == '' and 'page' or id))
end

-- go-grip serves one file's folder until stopped, so each call replaces the
-- last server. Port 0 takes a free port; the first log line carries the URL.
-- -b=false because it would open the default browser itself.
local grip
local function github_preview()
  local file = markdown_path()
  if grip then vim.fn.jobstop(grip) end
  grip = vim.fn.jobstart({ vim.fn.expand '~/go/bin/go-grip', '-b=false', '-p', '0', file }, {
    on_stderr = function(_, lines)
      local url = table.concat(lines, '\n'):match 'https?://%S+'
      if url then browse(url) end
    end,
  })
end

local function map_keys(buf)
  vim.keymap.set('n', '<leader>mr', function() vim.cmd.MdRender 'toggle' end, { buffer = buf, desc = '[M]arkdown [R]eading view' })
  vim.keymap.set('n', '<leader>md', mdd_preview, { buffer = buf, desc = '[M]arkdown in m[d]dog (Rex pane)' })
  vim.keymap.set('n', '<leader>mp', mpls_preview, { buffer = buf, desc = '[M]arkdown [P]review in the browser (mpls)' })
  vim.keymap.set('n', '<leader>mg', github_preview, { buffer = buf, desc = '[M]arkdown, [G]itHub style, in the browser (go-grip)' })
  vim.keymap.set('n', '<leader>mh', site_preview, { buffer = buf, desc = '[M]arkdown as its built [H]TML site page' })
end

local group = vim.api.nvim_create_augroup('markdown-reading', { clear = true })

vim.api.nvim_create_autocmd('FileType', {
  desc = 'Reading view keymaps',
  group = group,
  pattern = 'markdown',
  callback = function(ev)
    if not vim.g.md_reading_loaded then
      vim.g.md_reading_loaded = true
      vim.pack.add { { src = 'https://github.com/delphinus/md-render.nvim', version = vim.version.range '3.*' } }
      -- md-render leaves a link click to the terminal when it speaks OSC 8, but
      -- with the mouse on, nvim gets the click and the terminal never sees it.
      -- Claiming no OSC 8 makes md-render open the
      -- link itself with vim.ui.open, so a plain click works everywhere.
      local ok_du, display_utils = pcall(require, 'md-render.display_utils')
      if ok_du then display_utils.supports_osc8 = function() return false end end
      -- Rex draws kitty graphics, but md-render's probe gets no answer there
      -- and TERM_PROGRAM=rex is not on its list, so it leaves images as links.
      -- _set_kitty_supported is md-render's test hook, not public API (checked
      -- against v3.15.0); tests/markdown_images.lua fails if it goes.
      if vim.env.TERM_PROGRAM == 'rex' then require('md-render.image')._set_kitty_supported(true) end
      -- md-render decodes PNG, JPEG and WebP only, so a local SVG stays a link.
      -- With rsvg-convert installed (Yazi's svg opener uses it too), image.resolve
      -- hands back a cached PNG instead. resolve is an internal function (checked
      -- against v3.15.0); tests/markdown_images.lua fails if it goes. A remote
      -- SVG is not covered: md-render rejects it before resolve sees a file.
      if vim.fn.executable 'rsvg-convert' == 1 then
        local image = require 'md-render.image'
        local resolve = image.resolve
        local dir = vim.fn.stdpath 'cache' .. '/md-render/svg'
        image.resolve = function(src, base_dir)
          local path = resolve(src, base_dir)
          if not path or not path:lower():match '%.svg$' then return path end
          local stat = vim.uv.fs_stat(path)
          local png = ('%s/%s.png'):format(dir, vim.fn.sha256(path .. ':' .. (stat and stat.mtime.sec or 0)))
          if vim.fn.filereadable(png) == 1 then return png end
          vim.fn.mkdir(dir, 'p')
          local done = vim.system({ 'rsvg-convert', '-w', '2000', '-o', png, path }):wait()
          return done.code == 0 and png or path
        end
      end
      local ok_ts, text_size = pcall(require, 'md-render.text_size')
      -- Headings stay at text size: md-render scales them with kitty's
      -- text-sizing sequence, which Rex drops.
      if ok_ts then text_size.setup { enabled = false } end
      highlights()
      vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
    end
    map_keys(ev.buf)
  end,
})

-- Something outside md-render sometimes deletes every line of a hidden render
-- buffer (seen 11-15: one empty line, all of md-render's marks on row 0, its
-- own copy of the page intact). md-render only checks that the source is
-- unchanged and the buffer still exists, so the next toggle showed the empty
-- buffer. Until the culprit is known, log a traceback whenever a change
-- leaves a render buffer with one empty line while its source has text;
-- md-render's own rebuilds write the full page and never trip it.
local blank_log = vim.fs.joinpath(vim.fn.stdpath 'state', 'md-render-blank.log')
local function watch_for_blanking(buf)
  if vim.b[buf].md_reading_watched then return end
  vim.b[buf].md_reading_watched = true
  vim.api.nvim_buf_attach(buf, false, {
    on_lines = function(_, _, _, first, last_old, last_new)
      if first ~= 0 or last_old <= 1 or vim.api.nvim_buf_line_count(buf) > 1 then return end
      if vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= '' then return end
      -- An empty source renders to an empty page; that is not the bug.
      local ok, preview = pcall(require, 'md-render.preview')
      local session = ok and preview._sessions and preview._sessions[buf]
      if session and not table.concat(session.source_lines or {}):find '%S' then return end
      local trace = debug.traceback('', 2)
      -- Ex commands and writefile are not allowed while the change is applied.
      vim.schedule(function()
        local report = {
          ('%s buf %d (%s) lost %d lines (new %d)'):format(os.date '%F %T', buf, vim.api.nvim_buf_get_name(buf), last_old, last_new),
          'last : command: ' .. vim.fn.histget(':', -1),
          'mode: ' .. vim.api.nvim_get_mode().mode .. ', current buffer: ' .. vim.api.nvim_buf_get_name(0),
          trace,
          '',
        }
        vim.fn.mkdir(vim.fs.dirname(blank_log), 'p')
        vim.fn.writefile(vim.split(table.concat(report, '\n'), '\n'), blank_log, 'a')
        vim.notify('md-render: reading view was emptied; traceback in ' .. blank_log, vim.log.levels.WARN)
      end)
    end,
  })
end

-- The rendered buffer gets no FileType event; b:md_render marks it.
vim.api.nvim_create_autocmd('BufWinEnter', {
  desc = 'Style the reading view',
  group = group,
  callback = function(ev)
    if not vim.b[ev.buf].md_render then return end
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.signcolumn = 'no'
    vim.opt_local.foldcolumn = '0'
    vim.opt_local.statuscolumn = string.rep(' ', MARGIN)
    vim.opt_local.winhighlight = 'Bold:@markup.strong,Special:RenderMarkdownBullet,Underlined:@markup.link'
    vim.opt_local.fillchars:append { eob = ' ' }
    fit(vim.api.nvim_get_current_win())
    map_keys(ev.buf)

    -- Open every table expanded (cells wrap, as `za` does) rather than cut off
    -- with `…`. md-render has no option for this, so it reaches into the
    -- session's expand_state; if a release renames that, tables just stay folded.
    local ok, preview = pcall(require, 'md-render.preview')
    local session = ok and preview._sessions and preview._sessions[ev.buf]
    if session and type(session.expand_state) == 'table' and not getmetatable(session.expand_state) then
      setmetatable(session.expand_state, {
        __index = function() return true end,
      })
      session:rebuild()
      -- As md-render does after its own rebuilds: without it the images stay
      -- placed for the folded layout and never appear.
      session:refresh_images()
    end
    -- The rebuild behind the blank-buffer workaround above: md-render keeps
    -- the page it last wrote in session.content, so a buffer that no longer
    -- holds it is rewritten before it is shown.
    if session and session.content and vim.api.nvim_buf_line_count(ev.buf) ~= #session.content.lines then
      session:rebuild()
      session:refresh_images()
    end
    watch_for_blanking(ev.buf)
  end,
})

vim.api.nvim_create_autocmd('WinResized', {
  desc = 'Keep the reading view at window width',
  group = group,
  callback = function()
    -- A `:doautocmd WinResized` has no window list.
    for _, win in ipairs(vim.v.event.windows or vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_is_valid(win) and vim.b[vim.api.nvim_win_get_buf(win)].md_render then fit(win) end
    end
  end,
})
