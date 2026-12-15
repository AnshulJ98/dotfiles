-- Direct shortcuts from kitty.conf. Rex defaults remain unless overridden below.
rex.bind("shift+cmd+i", "client.tab.rename") -- :204
rex.bind("alt+left", "pane.send_key", { key = "alt+b" }) -- :208 send_text \x1bb
rex.bind("alt+right", "pane.send_key", { key = "alt+f" }) -- :209 send_text \x1bf
rex.bind("ctrl+cmd+left", "pane.resize", { direction = "left" }) -- :233 narrower
rex.bind("ctrl+cmd+right", "pane.resize", { direction = "right" }) -- :234 wider
rex.bind("ctrl+cmd+up", "pane.resize", { direction = "up" }) -- :235 taller
rex.bind("ctrl+cmd+down", "pane.resize", { direction = "down" }) -- :236 shorter
rex.unbind("alt+cmd+f", "client.sidebar.filter.focus")
rex.bind("alt+cmd+f", "pane.zoom") -- :242 toggle_layout stack
rex.bind("shift+cmd+b", "client.tab.move_to_new_window") -- :293 detach_tab

-- Both+N uses New Session instead of the host picker.
rex.unbind("alt+cmd+n", "session.new.on_host")
rex.bind("alt+cmd+n", "session.new")

-- Silakka Lower + Raise sends these chords on E, B, comma and period.
rex.bind("alt+cmd+e", "pane.copy_mode.enter")
rex.bind("alt+cmd+b", "client.sidebar.toggle")
rex.bind("ctrl+alt+[", "session.previous")
rex.bind("ctrl+alt+]", "session.next")

-- Rex Mac 1.0.0 resolves queued selections on the local connection, even
-- for remote IDs. Use the app's connection to the session's host instead.
local function select_session(ctx, target)
	if not ctx.server or ctx.server == "" then
		rex.client.queue("session.select", target)
		return
	end

	local list = assert(rex.call("client.list", { session_id = ctx.session_id, kinds = { "app" } }))
	local client_id
	for _, client in ipairs(list.clients) do
		if client.connection_state ~= "lost" and client.info and client.info.platform == "macos" then
			assert(not client_id, "Multiple Macs connected to " .. ctx.server .. "; use Cmd+P")
			client_id = client.client_id
		end
	end
	assert(client_id, "No Mac connected to " .. ctx.server .. "; use Cmd+P")
	assert(rex.call("client.perform", {
		client_id = client_id,
		action = "session.select",
		args = target,
		timeout_ms = 1500,
	}))
end

-- Resolve the current server's order on each press. This does not inspect sidebar filters.
rex.action({
	name = "session_by_number",
	title = "Go to Session by Number",
	args = { index = "integer" },
	run = function(ctx, args)
		local list = assert(rex.call("session.list", {}))
		local session = list.sessions and list.sessions[args.index]
		if session then
			select_session(ctx, { session_id = session.session_id })
		end
	end,
})

for index = 1, 10 do
	rex.bind("alt+cmd+" .. (index % 10), "session_by_number", { index = index })
end

-- Rex numbers tabs across sessions. Use the current session's tab order instead.
rex.action({
	name = "tab_by_number",
	title = "Go to Tab in Current Session",
	args = { index = "integer" },
	run = function(ctx, args)
		local view = assert(rex.session.view({}))
		local tab = view.windows and view.windows[args.index]
		if tab then
			select_session(ctx, { session_id = view.session_id, window_id = tab.window_id })
		end
	end,
})

for index = 1, 9 do
	rex.bind("cmd+[Digit" .. index .. "]", "tab_by_number", { index = index })
end

-- Copy mode: the focused pane's scrollback, colours kept, in a disposable Neovim
-- over it (config/rex/copy-mode, vendored). install.sh links that folder beside
-- this file. The server's PATH may lack Homebrew, so nvim and rex are found here.
do
	local dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*/)")
	local function first(candidates, name)
		for _, path in ipairs(candidates) do
			local file = io.open(path)
			if file then
				file:close()
				return path
			end
		end
		return name
	end
	local home = os.getenv("HOME") or ""
	dofile(dir .. "copy-mode/copy-mode.lua").setup({
		key = "ctrl+shift+h",
		nvim = first({ "/opt/homebrew/bin/nvim", "/usr/local/bin/nvim" }, "nvim"),
		rex = first({ "/opt/homebrew/bin/rex", home .. "/.local/bin/rex" }, "rex"),
	})
end

-- Custom: nvim has no resume report, so Rex detects it from the command line.
-- Only bare `nvim` and `nvim FILE` come back after a server restart; any
-- flag or second argument (`nvim +40 f`, `nvim a b`) is not resumed.
rex.set("resume.trust.nvim", { command = { "nvim", rex.match.any }, detect = true })
rex.set("resume.trust.nvim_bare", { command = { "nvim" }, detect = true })
