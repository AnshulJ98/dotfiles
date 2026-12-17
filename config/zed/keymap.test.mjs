import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

function readConfig(name) {
  const source = readFileSync(new URL(name, import.meta.url), "utf8");
  // Zed reads JSONC and writes trailing commas when it saves settings itself.
  return JSON.parse(
    source.replace(/^[ \t]*\/\/.*$/gm, "").replace(/,(\s*[}\]])/g, "$1"),
  );
}

const keymap = readConfig("keymap.json");
const editor = keymap.find(
  (entry) => entry.context === "VimControl && !menu",
).bindings;

test("the legend opens immediately and no leader is also an action", () => {
  assert.deepEqual(readConfig("settings.json").which_key, {
    enabled: true,
    delay_ms: 0,
  });
  assert.equal(editor.space, null);
  for (const chord of Object.keys(editor).filter((key) =>
    key.startsWith("space "),
  )) {
    const prefix = chord.split(" ").slice(0, -1).join(" ");
    assert.ok(!editor[prefix], prefix + " would time out");
  }
});

for (const mode of ["normal", "visual"]) {
  test(mode + " surround prefix cannot fall back to substitute", () => {
    const { bindings } = keymap.find(
      (entry) => entry.context === "vim_mode == " + mode + " && !menu",
    );
    assert.equal(bindings.s, null);
    assert.equal(bindings["s a"], "vim::PushAddSurrounds");
  });
}

test("debug console and logpoint use their nvim keys", () => {
  assert.equal(editor["space d shift-p"], "debugger::FocusConsole");
  assert.equal(editor["space d shift-l"], "editor::EditLogBreakpoint");
  assert.notEqual(editor["space shift-b"], "editor::EditLogBreakpoint");
});

test("Pi can attach to the same target with or without mapped sources", () => {
  const configs = readConfig("debug.json");
  const original = configs.find(({ label }) => label === "pi attach 9229");
  const fallback = configs.find(
    ({ label }) => label === "pi attach 9229 (installed JS)",
  );
  assert.equal(original.sourceMaps, true);
  const { resolveSourceMapLocations, ...base } = original;
  assert.deepEqual(fallback, {
    ...base,
    label: "pi attach 9229 (installed JS)",
    sourceMaps: false,
  });
});

test("SSH uses the same formatter and server configuration on either host", () => {
  const settings = readConfig("settings.json");
  assert.ok(settings.ssh_connections.some(({ host }) => host === "winpc"));
  assert.doesNotMatch(JSON.stringify(settings), /\/(Users|home)\//);
  for (const lang of ["TypeScript", "TSX", "JavaScript"]) {
    const { external } = settings.languages[lang].formatter.find(
      (entry) => entry.external,
    );
    assert.equal(external.arguments.at(-1), "{buffer_path}");
    assert.doesNotMatch(external.arguments[1], /\{buffer_path\}/);
  }
});

test("file and project diffs have separate keys", () => {
  assert.equal(editor["space h d"], "git::OpenFileDiff");
  assert.equal(editor["space h shift-d"], "git::DiffHead");
  assert.equal(editor["space h shift-b"], "git::Blame");
});
