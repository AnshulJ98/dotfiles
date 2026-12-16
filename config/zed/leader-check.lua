-- From dotfiles: nvim --headless -i NONE -n -l config/zed/leader-check.lua
-- Check action names, not GUI behaviour. false means no normal-mode counterpart.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
local expected = {
	["/"] = "buffer_search::Deploy",
	["?"] = "zed::OpenKeymapFile", -- commented user keymap, not a popup
	["b"] = "editor::ToggleBreakpoint",
	["c"] = "pane::CloseActiveItem",
	["d["] = false,
	["d]"] = false,
	["da"] = false,
	["dc"] = "debugger::RunToCursor",
	["de"] = false, -- Zed binds it in visual mode only, while stopped
	["df"] = "debugger::FocusVariables", -- variables pane, not the floating view
	["dh"] = false,
	["dk"] = "debugger::FocusFrames", -- frames pane, not a floating view
	["dl"] = "debugger::Rerun",
	["dp"] = "debugger::Pause",
	["dr"] = "debugger::Restart",
	["dE"] = false,
	["dL"] = "editor::EditLogBreakpoint",
	["dP"] = "debugger::FocusConsole",
	["dt"] = "debugger::Stop",
	["dv"] = "editor::ToggleInlineValues",
	["dw"] = false,
	["dy"] = false,
	["f"] = "editor::Format",
	["hb"] = "editor::BlameHover",
	["hd"] = "git::OpenFileDiff", -- file diff uses Zed’s diff base, not necessarily the index
	["hi"] = "editor::ToggleSelectedDiffHunks", -- same hunk view as h p
	["hp"] = "editor::ToggleSelectedDiffHunks",
	["hq"] = "editor::ExpandAllDiffHunks", -- expands this file’s hunks, not a quickfix list
	["hr"] = "git::Restore",
	["hs"] = "git::ToggleStaged",
	["hD"] = "git::DiffHead", -- diff against HEAD is project-wide
	["hQ"] = "git::Diff", -- project diff, not a quickfix list
	["hR"] = "git::RestoreFile",
	["hS"] = "git::StageFile",
	["j"] = "vim::HelixJumpToWord", -- jumps to words, not arbitrary points
	["md"] = false,
	["mg"] = "task::Spawn",
	["mh"] = false,
	["mp"] = false, -- no mpls preview (Zed's space m o is Zed-only)
	["mr"] = "markdown::OpenPreview",
	["q"] = "diagnostics::Deploy",
	["s."] = "file_finder::Toggle", -- file finder, not an oldfiles-only list
	["s/"] = false,
	["sc"] = "command_palette::Toggle",
	["sd"] = "diagnostics::Deploy",
	["sf"] = "file_finder::Toggle",
	["sg"] = "pane::DeploySearch",
	["sh"] = false,
	["sk"] = "zed::OpenKeymap",
	["sn"] = "zed::OpenSettingsFile", -- Zed settings, not the nvim config picker
	["sr"] = false,
	["ss"] = "command_palette::Toggle", -- command palette, not the picker of pickers
	["sR"] = "pane::DeploySearch",
	["sw"] = "pane::DeploySearch", -- whole-word search; query depends on Zed’s search settings
	["B"] = false, -- right-click the gutter breakpoint
	[" "] = "tab_switcher::Toggle",
	["tb"] = "editor::ToggleGitBlameInline",
	["td"] = "editor::ToggleDiagnostics",
	["tg"] = "editor::ToggleAllDiffHunks",
	["to"] = "outline_panel::ToggleFocus",
	["tv"] = "editor::ToggleInlineDiagnostics", -- all lines/off, no current-line setting
	["tw"] = false,
	["u"] = false,
	["w-"] = "pane::SplitDown",
	["w="] = "vim::ResetPaneSizes",
	["wh"] = "vim::ResizePaneLeft",
	["wj"] = "vim::ResizePaneDown",
	["wk"] = "vim::ResizePaneUp",
	["wl"] = "vim::ResizePaneRight",
	["wo"] = "workspace::CloseInactiveTabsAndPanes", -- also closes inactive tabs
	["wq"] = "pane::CloseAllItems", -- closes all tabs in the pane, not just a window
	["wr"] = false,
	["wsh"] = "workspace::SwapPaneLeft",
	["wsj"] = "workspace::SwapPaneDown",
	["wsk"] = "workspace::SwapPaneUp",
	["wsl"] = "workspace::SwapPaneRight",
	["wv"] = "pane::SplitRight",
	["wz"] = "workspace::ToggleZoom",
	["xf"] = false,
	["xx"] = "workspace::NewFile", -- untitled file without a type prompt
}

local function chord(lhs)
	local out = { "space" }
	for c in lhs:gmatch(".") do
		out[#out + 1] = c == " " and "space" or c:match("%u") and "shift-" .. c:lower() or c
	end
	return table.concat(out, " ")
end

-- Load the installed plugins without installing, updating or starting servers.
local function load_nvim()
	local installed = {}
	for _, p in ipairs(vim.pack.get(nil, { info = false })) do
		installed[p.spec.name] = true
	end
	local noop = function() end
	local function blocked(command)
		error("unexpected child process: " .. vim.inspect(command))
	end
	vim.uv.spawn, vim.fn.jobstart, vim.system = blocked, blocked, blocked
	vim.loader.enable, vim.lsp.enable, vim.lsp.start = noop, noop, noop
	local on_attach
	vim.pack.add = function(specs)
		for _, s in ipairs(specs) do
			local src = type(s) == "string" and s or s.src
			local name = (type(s) == "table" and s.name) or src:match("[^/]+$"):gsub("%.git$", "")
			assert(installed[name], "plugin not installed: " .. name)
			vim.cmd.packadd(name)
			if name == "blink.cmp" then
				-- No insert-mode completion or binary download in a normal-mode check.
				require("blink.cmp").setup = noop
			elseif name == "gitsigns.nvim" then
				-- Capture the real mapping callback without opening a tracked file or running git.
				require("gitsigns").setup = function(cfg)
					on_attach = cfg.on_attach
				end
			end
		end
	end
	vim.opt.runtimepath:prepend(root .. "/../nvim")
	dofile(root .. "/../nvim/init.lua")
	assert(vim.g.mapleader == " ", "Zed expects a Space leader")
	return assert(on_attach, "no gitsigns on_attach")
end

local function compare(keys, bindings)
	local errors = {}
	for lhs, desc in pairs(keys) do
		local want, name = expected[lhs], chord(lhs)
		local action = bindings[name]
		if type(action) == "table" then
			action = action[1]
		end
		if want == nil then
			table.insert(errors, "unaccounted nvim key: " .. name .. " (" .. desc .. ")")
		elseif want == false and action and action ~= vim.NIL then
			table.insert(errors, name .. " now has a Zed binding; review " .. tostring(action))
		elseif want and action ~= want then
			table.insert(errors, name .. " (" .. desc .. ") needs " .. want .. ", found " .. tostring(action))
		end
	end
	return errors
end

local on_attach = load_nvim()
local keys = {}
local function collect(maps)
	for _, m in ipairs(maps) do
		if vim.startswith(m.lhs, " ") then
			keys[m.lhs:sub(2)] = m.desc or ""
		end
	end
end
collect(vim.api.nvim_get_keymap("n"))
vim.bo.buftype, vim.bo.filetype = "nofile", "markdown"
collect(vim.api.nvim_buf_get_keymap(0, "n"))
vim.cmd.enew()
on_attach(vim.api.nvim_get_current_buf())
collect(vim.api.nvim_buf_get_keymap(0, "n"))

local text = ("\n" .. table.concat(vim.fn.readfile(root .. "/keymap.json"), "\n")):gsub("\n[ \t]*//[^\n]*", "")
local entry = vim.iter(vim.json.decode(text)):find(function(e)
	return e.context == "VimControl && !menu"
end)
local bindings = assert(entry, "no Zed VimControl bindings").bindings
local problems = compare(keys, bindings)
assert(#compare({ sf = "files" }, {}) == 1, "missing Zed key not flagged")
assert(#compare({ sf = "files" }, { ["space s f"] = "other" }) == 1, "rebound Zed key not flagged")
assert(#compare({ ["<probe>"] = "new key" }, bindings) == 1, "new nvim key not flagged")
for _, msg in ipairs(problems) do
	io.stderr:write(msg, "\n")
end
if #problems > 0 then
	os.exit(1)
end

local gaps = {}
for lhs, desc in pairs(keys) do
	if not expected[lhs] then
		table.insert(gaps, chord(lhs) .. ": " .. desc)
	end
end
table.sort(gaps)
print(
	("Zed: %d normal leader keys checked (global, Markdown, gitsigns); %d without a binding:"):format(
		vim.tbl_count(keys),
		#gaps
	)
)
for _, line in ipairs(gaps) do
	print("  " .. line)
end
