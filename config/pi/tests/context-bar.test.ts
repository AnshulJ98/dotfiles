// Run: node --test 'config/pi/tests/*.test.ts'
// extensions/context-bar.ts imports pi packages at runtime; they resolve from the installed pi release.
import "./hermetic.ts";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { register } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { pathToFileURL } from "node:url";
import { piPackage } from "./pi-package.ts";

const piModules = pathToFileURL(join(piPackage(), "package.json")).href;
register(
  `data:text/javascript,${encodeURIComponent(`
		export async function resolve(specifier, context, next) {
			if (/^(@earendil-works\\/|typebox)/.test(specifier)) return next(specifier, { ...context, parentURL: ${JSON.stringify(piModules)} });
			return next(specifier, context);
		}`)}`,
);

const { default: contextBar, blackholeThreshold } =
  await import("../extensions/context-bar.ts");

/** An agent dir whose pi-blackhole config holds `text`, or none when `text` is undefined. */
function agentDir(text?: string): string {
  const dir = mkdtempSync(join(tmpdir(), "agent-"));
  if (text !== undefined) {
    mkdirSync(join(dir, "pi-blackhole"));
    writeFileSync(join(dir, "pi-blackhole", "pi-blackhole-config.json"), text);
  }
  return dir;
}
const { visibleWidth } = await import("@earendil-works/pi-tui");

type Handler = (event: unknown, ctx: unknown) => unknown;
type Footer = { render(width: number): string[] };

type Paint = (color: string, text: string) => string;

async function footer(paint: Paint = (_color, text) => text): Promise<Footer> {
  const handlers: Record<string, Handler> = {};
  contextBar({
    on: (event: string, handler: Handler) => (handlers[event] = handler),
    getThinkingLevel: () => "low",
  } as never);
  process.env.PI_CODING_AGENT_DIR = agentDir(
    JSON.stringify({ compactAfterTokens: 150_000 }),
  );
  const usage = {
    input: 100,
    cacheRead: 13_000,
    cacheWrite: 200,
    cost: { total: 0.024 },
  };
  let factory: (...args: unknown[]) => Footer = () => ({ render: () => [] });
  await handlers.session_start(
    {},
    {
      cwd: "/x/dotfiles",
      model: {
        provider: "anthropic",
        id: "claude-sonnet-5-5",
        reasoning: true,
        contextWindow: 1_000_000,
      },
      getContextUsage: () => ({ tokens: 13_300, contextWindow: 1_000_000 }),
      sessionManager: {
        getBranch: () => [
          { type: "message", message: { role: "assistant", usage } },
        ],
      },
      ui: { setFooter: (f: typeof factory) => (factory = f) },
    },
  );
  return factory(
    { requestRender() {} },
    {
      fg: paint,
      getThinkingBorderColor: (level: string) => (text: string) =>
        paint(`thinking-${level}`, text),
    },
    {
      onBranchChange: () => () => {},
      getGitBranch: () => "dotfiles-v2-2026-05",
      getExtensionStatuses: () => new Map(),
    },
  );
}

test("cwd and branch sit left, the cost is pinned top right, and a half split wraps to two lines", async () => {
  const bar = await footer();
  const full =
    /cache 98% │ ▰+▱+ 13k\/150k \(1M\) 9% │ anthropic\/claude-sonnet-5-5 · low │ \$0\.024$/;
  const meter = /cache 98% │ ▰+▱+ 13k\/150k \(1M\) 9%$/;
  // [width, lines, top line ends, bottom line ends]
  const rows: Array<[number, number, RegExp, RegExp]> = [
    [200, 1, full, full],
    [120, 1, full, full],
    [92, 2, /anthropic\/claude-sonnet-5-5 · low │ \$0\.024$/, meter],
    [60, 2, /\.\.\. │ \$0\.024$/, meter],
    [40, 2, /dotfiles-v2-2026-05 +\$0\.024$/, meter],
    [24, 2, /\$0\.024$/, /9%$/],
  ];
  const plain = (line: string) => line.replace(/\x1b\[[0-9;]*m/g, "");
  for (const [width, count, top, bottom] of rows) {
    const lines = bar.render(width).map(plain);
    assert.equal(lines.length, count, `lines at ${width}`);
    assert.match(lines[0], /^dotfiles /, `left at ${width}`);
    assert.match(lines[0], top, `top right at ${width}`);
    assert.match(lines.at(-1) ?? "", bottom, `bottom right at ${width}`);
    for (const line of lines)
      assert.equal(
        visibleWidth(line),
        width,
        `flush to both edges at ${width}: ${line}`,
      );
  }
});

test("only the cache rate, the context meter and the thinking level are coloured", async () => {
  const bar = await footer((color, text) => `<${color}:${text}>`);
  const [line] = bar.render(240);
  assert.match(line, /<success:cache 98%>/);
  assert.match(line, /<success: 9%>/);
  assert.match(
    line,
    /<muted:anthropic\/claude-sonnet-5-5><muted: · ><thinking-low:low>/,
  );
  assert.match(line, /<muted:\$0\.024>$/);
});

for (const [name, text, want] of [
  ["the trigger from the config", '{"compactAfterTokens": 210000}', 210_000],
  ["no config file", undefined, 0],
  ["invalid JSON", "{", 0],
  ["no compactAfterTokens", '{"compaction": "auto"}', 0],
  ["zero", '{"compactAfterTokens": 0}', 0],
  ["a string", '{"compactAfterTokens": "210000"}', 0],
] as const) {
  test(`blackholeThreshold: ${name}`, () => {
    assert.equal(blackholeThreshold(agentDir(text)), want);
  });
}
