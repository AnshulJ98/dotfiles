/**
 * Worker sensors: limits a `scout --rw` worker cannot argue past.
 *
 * Inert unless PI_WORKER_SPEC names a spec file; `scout --rw` sets it to the
 * brief and loads this file with `-e`. The spec frontmatter supplies
 * `files-allowed` (globs relative to the repo root), `tests` (a shell
 * command), an optional `max-lines` (default 400, from the handoff), and an
 * optional `allowed-commands` list of command prefixes exempt from the cloud
 * block (`cdk deploy MyStack-dev`), each given a purpose by /plan. An optional
 * `interface-frozen` glob list freezes the export headers of matching files:
 * at load every frozen TypeScript file must spell out its interface (rule
 * list below, FROZEN_RULES), and at settle `map.mjs --diff --json` must show
 * no export header added or removed in a frozen file the worker touched.
 *
 * A repo with `sgconfig.yml` at its root gets an ast-grep scan at settle:
 * an `error` hit in a changed file fails, and a `warning` rule whose
 * repo-wide count rises above `.ast-grep-baseline.json` (`{"rule-id": n}`,
 * read at the snapshot so the worker cannot raise it) fails as a ratchet;
 * without a baseline, warnings are only advice.
 *
 * Three layers. Git is guarded by bin/guard/git, a wrapper first on PATH for
 * every scout child, so history, stash, remote and tree-switching commands
 * are refused on the worker's own repo whatever the spelling (`sh -c`,
 * `g=git; $g push`). `tool_call` blocks edit/write outside files-allowed and
 * a short list of destructive bash (recursive delete, find -delete, package
 * changes, cloud calls); that scan is a tripwire, not a sandbox: bash can
 * still write files, and a command built from variables slips past it. A
 * bash call that changes a file outside files-allowed is told so in its own
 * result (`tool_result`, lib/bash-changes.ts), so it can be undone early. The
 * settle check is the authority: before the run settles it reruns the tests
 * and diffs the tree against a snapshot taken at load, so bash writes,
 * dependency changes, size overruns, and weakened tests are all caught there.
 * With PI_WORKER_BASE=<commit> (bin/auto-slice) the snapshot is that commit.
 * A failed check earns one continuation; a check that cannot run (missing
 * binary or service, exit 77, timeout) stops at once, because more model
 * turns cannot fix the environment.
 *
 * Known gaps: the settle diff cannot see gitignored paths (`dist/`,
 * `node_modules/`, `.env`) or anything outside the repo, a symlink inside
 * the repo can redirect a write outside it, and a push or deploy that slips
 * the token scan (`npm run deploy`, a script) leaves no trace in the tree.
 *
 * `**` in files-allowed does not match dotfiles (node:path matchesGlob);
 * list them explicitly.
 *
 * The verdict is written as JSON to PI_WORKER_REPORT (verdict.json), and
 * `WORKER-SENSORS: PASS|FAIL|CANNOT-RUN <reasons>` also goes to stdout. scout
 * reads the report, puts the verdict line first in the digest, and writes
 * CANNOT-RUN itself when no report exists.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { execFile, execFileSync, spawn } from "node:child_process";
import { createHash } from "node:crypto";
import {
  copyFileSync,
  existsSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { homedir, tmpdir } from "node:os";
import {
  basename,
  dirname,
  isAbsolute,
  join,
  matchesGlob,
  normalize,
  relative,
  resolve,
  sep,
} from "node:path";
import { promisify } from "node:util";
import {
  changedBy,
  snapshot as bashSnapshot,
  type Snapshot as BashSnapshot,
} from "../lib/bash-changes.ts";
import { subjectOf } from "../lib/bash-log.ts";
import { logEvent } from "../lib/events.ts";

const DEFAULT_MAX_LINES = 400;
const MAX_RETRIES = 1;
const TEST_TIMEOUT_MS = 300_000;
const OUTPUT_TAIL_LINES = 40;
const DEP_FIELDS = [
  "dependencies",
  "devDependencies",
  "peerDependencies",
  "optionalDependencies",
] as const;
// The installed map skill, the same path /plan and /review call.
const MAP_MJS = join(homedir(), ".agents/skills/map/map.mjs");
const MAP_TIMEOUT_MS = 120_000;

export interface WorkerSpec {
  filesAllowed: string[];
  tests: string;
  maxLines: number;
  allowedCommands: string[];
  /** Globs whose export headers must not change; empty means no freeze. */
  interfaceFrozen: string[];
}

export interface CheckFailure {
  kind: "fail" | "cannot-run";
  reason: string;
}

export type Step = "pass" | "retry" | "fail" | "cannot-run";

function unquote(value: string): string {
  return value.trim().replace(/^(['"])(.*)\1$/, "$2");
}

/** Split a flow list body on commas that sit outside `{a,b}` brace groups. */
function splitFlowList(body: string): string[] {
  const items: string[] = [];
  let depth = 0;
  let current = "";
  for (const char of body) {
    if (char === "{") depth += 1;
    if (char === "}") depth = Math.max(0, depth - 1);
    if (char === "," && depth === 0) {
      items.push(current);
      current = "";
    } else {
      current += char;
    }
  }
  items.push(current);
  return items.map(unquote).filter(Boolean);
}

/**
 * Parse the spec frontmatter subset the sensors need: flow (`[a, b]`) or
 * block (`- a`) lists for files-allowed, scalars for the rest. Returns an
 * error string instead of throwing so the shell can fail closed with it.
 */
export function parseSpec(text: string): WorkerSpec | string {
  const match = /^---\n([\s\S]*?)\n---/.exec(text.replace(/\r\n/g, "\n"));
  if (!match) return "spec has no frontmatter";
  const fields = new Map<string, string | string[]>();
  let listKey: string | undefined;
  for (const line of match[1].split("\n")) {
    const item = /^\s+-\s+(.*)$/.exec(line);
    if (item && listKey) {
      (fields.get(listKey) as string[]).push(unquote(item[1]));
      continue;
    }
    const pair = /^([\w-]+):\s*(.*)$/.exec(line);
    if (!pair) continue;
    const [, key, raw] = pair;
    listKey = undefined;
    if (/^[|>]/.test(raw))
      return `spec field ${key} uses a YAML block scalar; put it on one line`;
    if (raw === "") {
      fields.set(key, []);
      listKey = key;
    } else if (raw.startsWith("[") && raw.endsWith("]")) {
      fields.set(key, splitFlowList(raw.slice(1, -1)));
    } else {
      fields.set(key, unquote(raw));
    }
  }
  const filesAllowed = fields.get("files-allowed");
  if (!Array.isArray(filesAllowed) || filesAllowed.length === 0)
    return "spec frontmatter needs a non-empty files-allowed list";
  const tests = fields.get("tests");
  if (typeof tests !== "string" || tests === "")
    return "spec frontmatter needs a tests command";
  // A /tmp script vanishes or changes between runs, so the settle check cannot be reproduced
  if (TEMP_PATH.test(tests))
    return "spec tests must not run anything under /tmp or $TMPDIR; commit the script or use a single command";
  const rawMax = fields.get("max-lines");
  const maxLines = rawMax === undefined ? DEFAULT_MAX_LINES : Number(rawMax);
  if (!Number.isInteger(maxLines) || maxLines <= 0)
    return `spec max-lines must be a positive integer, got ${String(rawMax)}`;
  const allowed = fields.get("allowed-commands") ?? [];
  if (!Array.isArray(allowed))
    return "spec allowed-commands must be a list of command prefixes";
  const frozen = fields.get("interface-frozen") ?? [];
  if (!Array.isArray(frozen))
    return "spec interface-frozen must be a list of globs";
  return {
    filesAllowed,
    tests,
    maxLines,
    allowedCommands: allowed,
    interfaceFrozen: frozen,
  };
}

/** True when a repo-relative path matches one of the spec's globs. */
export function isAllowed(
  repoRelativePath: string,
  globs: readonly string[],
): boolean {
  if (!repoRelativePath || isAbsolute(repoRelativePath)) return false;
  const path = normalize(repoRelativePath);
  if (path.startsWith("..")) return false;
  return globs.some(
    (glob) => path === normalize(glob) || matchesGlob(path, glob),
  );
}

/**
 * Resolve a tool path the way pi does (`@` prefix stripped, `~` expanded,
 * relative to cwd), then make it relative to the repo root.
 */
export function repoRelative(
  input: string,
  cwd: string,
  root: string,
  home: string = homedir(),
): string {
  let path = input.startsWith("@") ? input.slice(1) : input;
  if (path === "~") path = home;
  else if (path.startsWith("~/")) path = join(home, path.slice(2));
  return relative(root, resolve(cwd, path));
}

const PACKAGE_MANAGERS = new Set(["npm", "pnpm", "yarn", "bun"]);
const PACKAGE_CHANGES = new Set([
  "add",
  "remove",
  "rm",
  "uninstall",
  "un",
  "update",
  "up",
  "upgrade",
  "dlx",
]);
const PACKAGE_INSTALLS = new Set(["install", "i"]);
const TEMP_PATH =
  /(^|[\s'"=:])(\/private)?\/tmp\/|\/var\/folders\/|\$\{?TMPDIR\b/;
const CDK_CHANGES = new Set(["deploy", "destroy", "bootstrap"]);
// aws <service> <operation>: create-*, put-*, update-*, delete-*, terminate-*, invoke, deploy
const AWS_CHANGE = /^(put|delete|create|update|terminate|invoke)(-|$)|^deploy$/;

/**
 * Split a shell command into words per simple command. Quotes and escapes
 * are dropped rather than honoured, so `sh -c 'git push'` and `eval "..."`
 * surface their inner words; over-blocking a quoted mention is the price.
 */
function shellSegments(command: string): string[][] {
  return command
    .replace(/["'\\]/g, " ")
    .split(/\$\(|[;&|\n`(){}]/)
    .map((segment) =>
      segment
        .split(/\s+/)
        .filter(Boolean)
        .map((word) => basename(word)),
    )
    .filter((words) => words.length > 0);
}

function cloudReason(
  word: string,
  rest: readonly string[],
): string | undefined {
  if (word === "cdk" && rest.some((a) => CDK_CHANGES.has(a)))
    return "cdk deploy/destroy/bootstrap changes the cloud account";
  if (word === "aws") {
    const op = rest.find((a) => AWS_CHANGE.test(a));
    if (op) return `aws ${op} changes the cloud account`;
  }
  return undefined;
}

function wordReason(word: string, rest: readonly string[]): string | undefined {
  if (
    word === "rm" &&
    rest.some((a) => a === "--recursive" || /^-[a-zA-Z]*[rR]/.test(a))
  )
    return "recursive rm is not allowed in a worker";
  if (word === "find" && rest.includes("-delete"))
    return "find -delete is not allowed in a worker";
  if (
    word === "bunx" ||
    (word === "npx" && rest.some((a) => a === "-y" || a === "--yes"))
  )
    return "fetching packages needs the operator";
  if (PACKAGE_MANAGERS.has(word)) {
    const sub = rest.find((a) => !a.startsWith("-"));
    if (sub && PACKAGE_CHANGES.has(sub))
      return "dependency changes need the operator";
    if (
      sub &&
      PACKAGE_INSTALLS.has(sub) &&
      rest.slice(rest.indexOf(sub) + 1).some((a) => !a.startsWith("-"))
    ) {
      return "dependency changes need the operator";
    }
  }
  return undefined;
}

/**
 * The reason a worker bash command is refused, or undefined when it may run.
 * Every word of every segment is checked as a potential command, which
 * catches wrappers (`command`, `env`, `xargs`, `sh -c`) without listing them.
 * Cloud-changing commands are refused unless they start with one of the
 * spec's allowed-commands prefixes (compared word by word).
 */
export function forbiddenBash(
  command: string,
  allowedCommands: readonly string[] = [],
): string | undefined {
  const allowed = allowedCommands
    .map((prefix) => shellSegments(prefix)[0] ?? [])
    .filter((words) => words.length > 0);
  for (const words of shellSegments(command)) {
    for (let i = 0; i < words.length; i += 1) {
      const rest = words.slice(i + 1);
      const reason = wordReason(words[i], rest);
      if (reason) return reason;
      const cloud = cloudReason(words[i], rest);
      const from = words.slice(i);
      if (
        cloud &&
        !allowed.some((prefix) => prefix.every((word, k) => from[k] === word))
      ) {
        return `${cloud}; list it under allowed-commands in the spec if the task needs it`;
      }
    }
  }
  return undefined;
}

const TEST_FILE = /(\.(test|spec)\.[cm]?[jt]sx?$)|(^|\/)__tests__\//;
const TEST_CASE = /\b(it|test|describe)\s*\(|\bassert\b|\bexpect\s*\(/g;
const TEST_SKIP =
  /\.(skip|only|todo)\s*\(|\b(xit|xdescribe|xtest|fit|fdescribe)\s*\(|\b(skip|only|todo)\s*:\s*true/g;

function occurrences(text: string | undefined, pattern: RegExp): number {
  return text === undefined ? 0 : (text.match(pattern) ?? []).length;
}

/**
 * Why a test file's change looks like the tests were weakened rather than
 * the code fixed: fewer cases or assertions than before, or new
 * skip/only markers. `undefined` content means the file does not exist.
 */
export function testWeakening(
  before: string | undefined,
  after: string | undefined,
): string | undefined {
  const casesBefore = occurrences(before, TEST_CASE);
  const casesAfter = occurrences(after, TEST_CASE);
  if (casesAfter < casesBefore)
    return `test cases or assertions dropped from ${casesBefore} to ${casesAfter}`;
  if (occurrences(after, TEST_SKIP) > occurrences(before, TEST_SKIP))
    return "new skip/only/todo markers";
  return undefined;
}

/**
 * Lines of `after` that `before` lacks, counted with repeats: what a diff shows as added, minus moved lines.
 * Untracked files have no git base to diff against. Binary text (a NUL byte) counts zero, as git numstat does.
 */
export function addedLines(before: string, after: string): number {
  if (after.includes("\0")) return 0;
  const left = new Map<string, number>();
  for (const line of before.split("\n"))
    left.set(line, (left.get(line) ?? 0) + 1);
  let added = 0;
  for (const line of after.split("\n")) {
    const n = left.get(line) ?? 0;
    if (n > 0) left.set(line, n - 1);
    else added += 1;
  }
  return added;
}

function dependencyMap(json: unknown): Map<string, string> {
  const out = new Map<string, string>();
  if (typeof json !== "object" || json === null) return out;
  const record = json as Record<string, unknown>;
  for (const field of DEP_FIELDS) {
    const deps = record[field];
    if (typeof deps !== "object" || deps === null) continue;
    for (const [name, version] of Object.entries(
      deps as Record<string, unknown>,
    )) {
      out.set(`${field}.${name}`, String(version));
    }
  }
  return out;
}

/** Dependency keys added, removed, or re-versioned between two package.json texts. */
export function depsChanged(
  before: string | undefined,
  after: string,
): string[] {
  let afterJson: unknown;
  try {
    afterJson = JSON.parse(after);
  } catch {
    return ["package.json does not parse"];
  }
  let beforeJson: unknown = {};
  try {
    beforeJson = before === undefined ? {} : JSON.parse(before);
  } catch {
    // A base package.json that never parsed has no dependency set to compare against.
  }
  const was = dependencyMap(beforeJson);
  const now = dependencyMap(afterJson);
  const keys = new Set([...was.keys(), ...now.keys()]);
  return [...keys].filter((key) => was.get(key) !== now.get(key)).sort();
}

/** Whether a failing tests command means "the code is wrong" or "this machine can't run it". */
export function classifyFailure(
  exitCode: number | null,
  output: string,
  timedOut: boolean,
): CheckFailure["kind"] {
  if (timedOut || exitCode === 126 || exitCode === 127 || exitCode === 77)
    return "cannot-run";
  if (/ECONNREFUSED|ENOTFOUND|EAI_AGAIN|command not found/.test(output))
    return "cannot-run";
  return "fail";
}

/** The settle decision: cannot-run beats everything, then one retry, then fail. */
export function nextStep(
  failures: readonly CheckFailure[],
  retriesUsed: number,
): Step {
  if (failures.length === 0) return "pass";
  if (failures.some((f) => f.kind === "cannot-run")) return "cannot-run";
  return retriesUsed < MAX_RETRIES ? "retry" : "fail";
}

interface RunResult {
  code: number | null;
  output: string;
  timedOut: boolean;
}

/** Kill a detached child and everything it started. Windows has no process groups (kill(-pid) throws ESRCH). */
export function killTree(pid: number): void {
  try {
    if (process.platform === "win32")
      execFileSync("taskkill", ["/pid", String(pid), "/T", "/F"], {
        stdio: "ignore",
      });
    else process.kill(-pid, "SIGKILL");
  } catch {
    // The tree exited between the timer firing and the kill.
  }
}

function runShell(command: string, cwd: string): Promise<RunResult> {
  return new Promise((done) => {
    const child = spawn("bash", ["-c", command], { cwd, detached: true });
    let output = "";
    let timedOut = false;
    const append = (chunk: Buffer): void => {
      output = (output + chunk.toString()).slice(-64_000);
    };
    child.stdout.on("data", append);
    child.stderr.on("data", append);
    const timer = setTimeout(() => {
      timedOut = true;
      if (child.pid) killTree(child.pid);
    }, TEST_TIMEOUT_MS);
    child.on("error", (error) => {
      clearTimeout(timer);
      done({ code: 127, output: `${output}\n${error.message}`, timedOut });
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      done({ code, output, timedOut });
    });
  });
}

function tail(text: string, lines: number): string {
  return text.trimEnd().split("\n").slice(-lines).join("\n");
}

interface Snapshot {
  root: string;
  base: string;
  /** Untracked files at load, by content hash; the snapshot commit leaves them out. */
  untrackedAtStart: Map<string, string>;
  /** Their text, to count lines added to them later; absent once UNTRACKED_TEXT_BUDGET bytes are kept. */
  untrackedText: Map<string, string>;
}

// Untracked build output or a stray dump can be large; past this budget a touched file counts all its lines instead.
const UNTRACKED_TEXT_BUDGET = 8_000_000;

function contentHash(path: string): string {
  return existsSync(path)
    ? createHash("sha1").update(readFileSync(path)).digest("hex")
    : "";
}

function hashUntracked(root: string): Map<string, string> {
  return new Map(
    listUntracked(root).map((file) => [file, contentHash(resolve(root, file))]),
  );
}

function git(root: string, args: string[]): string {
  return execFileSync("git", args, {
    cwd: root,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  });
}

/** Content at the snapshot, or undefined when the file did not exist there. */
function showAtBase(snap: Snapshot, file: string): string | undefined {
  try {
    return git(snap.root, ["show", `${snap.base}:${file}`]);
  } catch {
    return undefined;
  }
}

function readIfPresent(path: string): string | undefined {
  return existsSync(path) ? readFileSync(path, "utf8") : undefined;
}

/** Newline count, as git numstat counts; binary files count zero. */
function countLines(path: string): number {
  if (!existsSync(path)) return 0;
  const bytes = readFileSync(path);
  if (bytes.includes(0)) return 0;
  let lines = 0;
  for (const byte of bytes) if (byte === 0x0a) lines += 1;
  return lines;
}

function listUntracked(root: string): string[] {
  return git(root, ["ls-files", "--others", "--exclude-standard", "-z"])
    .split("\0")
    .filter(Boolean);
}

/**
 * A commit of the tracked files as they are on disk, built in a throwaway copy of the index so the real one is
 * untouched. Not `git stash create`: it fails on intent-to-add entries (`git add -N`), and bin/guard/git refuses stash.
 */
function worktreeCommit(root: string): string {
  const dir = mkdtempSync(join(tmpdir(), "worker-sensors-"));
  try {
    const index = join(dir, "index");
    const realIndex = resolve(
      root,
      git(root, ["rev-parse", "--git-path", "index"]).trim(),
    );
    const env = { ...process.env, GIT_INDEX_FILE: index };
    const run = (args: string[]) =>
      execFileSync("git", args, {
        cwd: root,
        env,
        encoding: "utf8",
        stdio: ["ignore", "pipe", "pipe"],
      });
    if (existsSync(realIndex)) copyFileSync(realIndex, index);
    else run(["read-tree", "HEAD"]);
    run(["add", "-u"]);
    const tree = run(["write-tree"]).trim();
    const who = [
      "-c",
      "user.name=worker-sensors",
      "-c",
      "user.email=worker-sensors@localhost",
    ];
    return run([
      ...who,
      "commit-tree",
      tree,
      "-p",
      "HEAD",
      "-m",
      "worker-sensors snapshot",
    ]).trim();
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

/**
 * Snapshot the tree as the worker found it, so pre-existing dirt is never blamed on the worker.
 * PI_WORKER_BASE=<commit> says the checkout was clean at that commit and all of it is merged on a pass
 * (bin/auto-slice): everything that differs from it is judged, so what a failed dispatch left behind,
 * committed or not, cannot ride through the rework as "pre-existing".
 */
function takeSnapshot(cwd: string): Snapshot {
  const root = git(cwd, ["rev-parse", "--show-toplevel"]).trim();
  const from = process.env.PI_WORKER_BASE;
  const base = from
    ? git(root, ["rev-parse", "--verify", `${from}^{commit}`]).trim()
    : worktreeCommit(root);
  const untrackedAtStart = from
    ? new Map<string, string>()
    : hashUntracked(root);
  const untrackedText = new Map<string, string>();
  let budget = UNTRACKED_TEXT_BUDGET;
  for (const file of untrackedAtStart.keys()) {
    const path = resolve(root, file);
    const size = existsSync(path) ? statSync(path).size : Infinity;
    if (size > budget) continue;
    budget -= size;
    untrackedText.set(file, readFileSync(path, "utf8"));
  }
  return { root, base, untrackedAtStart, untrackedText };
}

// --- interface-frozen ---

const TS_SOURCE = /\.(ts|tsx|mts|cts)$/;
const EXPORTED = { kind: "export_statement", inside: { kind: "program" } };
const EXPORTED_VARS = {
  any: [{ kind: "lexical_declaration" }, { kind: "variable_declaration" }],
  inside: EXPORTED,
};
const FUNCTIONS = [
  "function_declaration",
  "generator_function_declaration",
  "function_expression",
  "generator_function",
  "arrow_function",
].map((kind) => ({ kind }));

/**
 * What map's export headers cannot see, so a body edit could change the interface unseen: an inferred
 * return or const type, class members (a class header stops at `{`), and an `export { a }` list, whose
 * signatures sit on declarations elsewhere in the file. A frozen file must have none of these.
 */
const FROZEN_RULES: Record<string, { why: string; rule: object }> = {
  "untyped-function": {
    why: "exported function without a return type",
    rule: {
      all: [
        { any: FUNCTIONS },
        {
          any: [
            { inside: EXPORTED },
            {
              inside: {
                field: "value",
                kind: "variable_declarator",
                inside: EXPORTED_VARS,
              },
            },
          ],
        },
        { not: { has: { field: "return_type", kind: "type_annotation" } } },
      ],
    },
  },
  "untyped-const": {
    why: "exported variable without a type annotation",
    rule: {
      kind: "variable_declarator",
      inside: EXPORTED_VARS,
      not: {
        any: [
          { has: { field: "type", kind: "type_annotation" } },
          { has: { field: "value", any: FUNCTIONS } },
        ],
      },
    },
  },
  "exported-class": {
    why: "exported class, whose members map cannot see",
    rule: {
      any: [
        { kind: "class_declaration" },
        { kind: "abstract_class_declaration" },
        { kind: "class" },
      ],
      inside: EXPORTED,
    },
  },
  "export-list": {
    why: "`export { ... }` list, which hides the signatures",
    rule: {
      kind: "export_statement",
      inside: { kind: "program" },
      has: { kind: "export_clause" },
      not: { has: { field: "source", pattern: "$S" } },
    },
  },
};

/**
 * Check at load that every tracked file under interface-frozen spells out its interface in map's headers.
 * Throws on a setup problem (no match, no ast-grep, no map skill) so the worker fails closed before editing.
 */
function frozenGaps(root: string, globs: readonly string[]): string[] {
  if (!existsSync(MAP_MJS))
    throw new Error(`interface-frozen needs the map skill at ${MAP_MJS}`);
  const files = git(root, ["ls-files", "-z"])
    .split("\0")
    .filter((f) => f && isAllowed(f, globs));
  if (files.length === 0)
    throw new Error(
      `interface-frozen matches no tracked file: ${globs.join(", ")}`,
    );
  const ts = files.filter((f) => TS_SOURCE.test(f));
  if (ts.length === 0) return [];
  const yaml = ["TypeScript", "Tsx"]
    .flatMap((language) =>
      Object.entries(FROZEN_RULES).map(([id, { rule }]) =>
        JSON.stringify({ id, language, rule }),
      ),
    )
    .join("\n---\n");
  const out = execFileSync(
    "ast-grep",
    ["scan", "--inline-rules", yaml, "--json=compact", "--", ...ts],
    {
      cwd: root,
      encoding: "utf8",
      maxBuffer: 1 << 28,
      timeout: MAP_TIMEOUT_MS,
      stdio: ["ignore", "pipe", "pipe"],
    },
  );
  const hits = JSON.parse(out || "[]") as Array<{
    ruleId: string;
    file: string;
    range: { start: { line: number } };
  }>;
  return hits
    .map(
      (h) =>
        `${h.file}:${h.range.start.line + 1} ${FROZEN_RULES[h.ruleId]?.why ?? h.ruleId}`,
    )
    .sort();
}

interface ExportChange {
  file: string;
  added: string[];
  removed: string[];
}

function isExportChanges(value: unknown): value is ExportChange[] {
  return (
    Array.isArray(value) &&
    value.every(
      (e) =>
        typeof e?.file === "string" &&
        Array.isArray(e.added) &&
        Array.isArray(e.removed),
    )
  );
}

const execFileAsync = promisify(execFile);

/** Export headers added or removed in the given frozen files, per map.mjs --diff against the snapshot. */
async function frozenChanges(
  snap: Snapshot,
  frozen: readonly string[],
): Promise<CheckFailure[]> {
  if (frozen.length === 0) return [];
  let stdout: string;
  try {
    ({ stdout } = await execFileAsync(
      "node",
      [MAP_MJS, snap.root, "--diff", snap.base, "--json"],
      {
        cwd: snap.root,
        timeout: MAP_TIMEOUT_MS,
        maxBuffer: 1 << 28,
      },
    ));
  } catch (error) {
    return [
      {
        kind: "cannot-run",
        reason: `interface-frozen: map --diff failed: ${tail(error instanceof Error ? error.message : String(error), 3)}`,
      },
    ];
  }
  const exports: unknown = (JSON.parse(stdout) as { exports?: unknown })
    .exports;
  if (!isExportChanges(exports))
    return [
      {
        kind: "cannot-run",
        reason: "interface-frozen: map --diff --json has no exports list",
      },
    ];
  const short = (header: string): string =>
    header.replace(/\s+/g, " ").slice(0, 160);
  return exports
    .filter((e) => frozen.includes(e.file))
    .map((e) => ({
      kind: "fail" as const,
      reason:
        `${e.file}: frozen export headers changed (${[...e.added.map((h) => `+ ${short(h)}`), ...e.removed.map((h) => `- ${short(h)}`)].join(" | ")}). ` +
        "Restore the headers and change only bodies",
    }));
}

// --- ast-grep rules (sgconfig.yml) ---

const SGCONFIG = "sgconfig.yml";
const RULE_BASELINE = ".ast-grep-baseline.json";
const LISTED_HITS = 5;

interface RuleHit {
  ruleId: string;
  severity: string;
  file: string;
  line: number;
  message: string;
}

function isScanOutput(value: unknown): value is Array<{
  ruleId: string;
  severity: string;
  file: string;
  message?: string;
  range: { start: { line: number } };
}> {
  return (
    Array.isArray(value) &&
    value.every(
      (h) =>
        typeof h?.ruleId === "string" &&
        typeof h.file === "string" &&
        typeof h.range?.start?.line === "number",
    )
  );
}

/** The repo's own rules over the whole tree. ast-grep exits 1 when an error-severity rule matched; that is still a result. */
async function scanRules(root: string): Promise<RuleHit[] | CheckFailure> {
  let stdout: string;
  try {
    ({ stdout } = await execFileAsync(
      "ast-grep",
      ["scan", "-c", SGCONFIG, "--json=compact"],
      { cwd: root, timeout: MAP_TIMEOUT_MS, maxBuffer: 1 << 28 },
    ));
  } catch (error) {
    const failed = error as {
      code?: unknown;
      stdout?: unknown;
      message?: string;
    };
    if (
      failed.code !== 1 ||
      typeof failed.stdout !== "string" ||
      failed.stdout === ""
    ) {
      return {
        kind: "cannot-run",
        reason: `ast-grep scan failed: ${tail(failed.message ?? String(error), 3)}`,
      };
    }
    stdout = failed.stdout;
  }
  const hits: unknown = JSON.parse(stdout || "[]");
  if (!isScanOutput(hits))
    return {
      kind: "cannot-run",
      reason: "ast-grep scan printed no JSON match list",
    };
  return hits.map((h) => ({
    ruleId: h.ruleId,
    severity: h.severity,
    // git's form (always /), so it matches the changed paths; normalize gives \ on Windows
    file: normalize(h.file).split(sep).join("/"),
    line: h.range.start.line + 1,
    message: h.message ?? "",
  }));
}

/** Pure: error hits in changed files, and warning rules counted past the baseline; no baseline, no warning ratchet. */
export function ruleFailures(
  hits: readonly RuleHit[],
  changed: ReadonlySet<string>,
  baseline: Readonly<Record<string, number>> | undefined,
): string[] {
  const reasons: string[] = [];
  const errors = hits.filter(
    (h) => h.severity === "error" && changed.has(h.file),
  );
  if (errors.length) {
    const listed = errors
      .slice(0, LISTED_HITS)
      .map(
        (h) =>
          `${h.file}:${h.line} ${h.ruleId}${h.message ? ` (${h.message})` : ""}`,
      );
    const more =
      errors.length > LISTED_HITS
        ? `, +${errors.length - LISTED_HITS} more`
        : "";
    reasons.push(
      `ast-grep error rules hit in changed files: ${listed.join(", ")}${more}`,
    );
  }
  if (!baseline) return reasons;
  const counts = new Map<string, number>();
  for (const h of hits)
    if (h.severity === "warning")
      counts.set(h.ruleId, (counts.get(h.ruleId) ?? 0) + 1);
  for (const [rule, count] of [...counts].sort(([a], [b]) =>
    a.localeCompare(b),
  )) {
    const allowed = Object.hasOwn(baseline, rule) ? baseline[rule] : 0;
    if (count > allowed)
      reasons.push(
        `ast-grep warning ${rule}: ${count} hits, baseline ${allowed} in ${RULE_BASELINE}`,
      );
  }
  return reasons;
}

function parseBaseline(
  text: string | undefined,
): Record<string, number> | undefined | string {
  if (text === undefined) return undefined;
  try {
    const data: unknown = JSON.parse(text);
    if (
      data &&
      typeof data === "object" &&
      !Array.isArray(data) &&
      Object.values(data).every((n) => Number.isInteger(n) && n >= 0)
    ) {
      return data as Record<string, number>;
    }
  } catch {
    // Falls through to the same message as a wrong shape.
  }
  return `${RULE_BASELINE} at the snapshot is not a {"rule-id": count} object`;
}

async function rulesCheck(
  snap: Snapshot,
  changed: ReadonlySet<string>,
): Promise<CheckFailure[]> {
  if (!existsSync(resolve(snap.root, SGCONFIG))) return [];
  const baseline = parseBaseline(showAtBase(snap, RULE_BASELINE));
  if (typeof baseline === "string")
    return [{ kind: "cannot-run", reason: baseline }];
  const hits = await scanRules(snap.root);
  if (!Array.isArray(hits)) return [hits];
  return ruleFailures(hits, changed, baseline).map((reason) => ({
    kind: "fail",
    reason,
  }));
}

async function runChecks(
  spec: WorkerSpec,
  snap: Snapshot,
): Promise<{ failures: CheckFailure[]; testOutput: string }> {
  const failures: CheckFailure[] = [];
  const untrackedBeforeTests = new Set(listUntracked(snap.root));
  const tests = await runShell(spec.tests, snap.root);
  if (tests.code !== 0) {
    const kind = classifyFailure(tests.code, tests.output, tests.timedOut);
    const why = tests.timedOut
      ? `timed out after ${TEST_TIMEOUT_MS / 1000}s`
      : `exit ${String(tests.code)}`;
    failures.push({ kind, reason: `tests: \`${spec.tests}\` ${why}` });
  }

  const untrackedNow = hashUntracked(snap.root);
  // A file this rerun of the tests created is the spec's doing, not the worker's: no edit of its own can make it go away.
  const leftByTests = [...untrackedNow.keys()].filter(
    (f) => !untrackedBeforeTests.has(f),
  );
  if (leftByTests.length) {
    failures.push({
      kind: "cannot-run",
      reason: `tests: \`${spec.tests}\` leaves untracked files behind (${leftByTests.join(", ")}); ignore them or fix the command, then dispatch again`,
    });
  }
  const newFiles = [...untrackedNow.keys()].filter(
    (f) => !snap.untrackedAtStart.has(f) && !leftByTests.includes(f),
  );
  const touchedUntracked = [...snap.untrackedAtStart]
    .filter(([f, hash]) => untrackedNow.get(f) !== hash)
    .map(([f]) => f);
  const tracked = git(snap.root, [
    "diff",
    "--no-renames",
    "--numstat",
    snap.base,
  ])
    .split("\n")
    .filter(Boolean);
  const changed = new Map<string, number>();
  for (const row of tracked) {
    const [added, , file] = row.split("\t");
    changed.set(file, added === "-" ? 0 : Number(added));
  }
  for (const file of newFiles)
    changed.set(file, countLines(resolve(snap.root, file)));
  // A pre-existing untracked file has no git base; diff against its text at load, or count every line when too big to keep.
  for (const file of touchedUntracked) {
    const before = snap.untrackedText.get(file);
    const path = resolve(snap.root, file);
    changed.set(
      file,
      before === undefined
        ? countLines(path)
        : addedLines(before, readIfPresent(path) ?? ""),
    );
  }

  const outside = [...changed.keys()].filter(
    (f) => !isAllowed(f, spec.filesAllowed),
  );
  if (outside.length)
    failures.push({
      kind: "fail",
      reason: `files outside files-allowed: ${outside.join(", ")}`,
    });

  const added = [...changed.values()].reduce((sum, n) => sum + n, 0);
  if (added > spec.maxLines)
    failures.push({
      kind: "fail",
      reason: `${added} lines added, cap ${spec.maxLines}`,
    });

  const packageJson = readIfPresent(resolve(snap.root, "package.json"));
  if (changed.has("package.json") && packageJson !== undefined) {
    const deps = depsChanged(showAtBase(snap, "package.json"), packageJson);
    if (deps.length)
      failures.push({
        kind: "fail",
        reason: `dependency changes: ${deps.join(", ")}`,
      });
  }

  for (const file of [...changed.keys()].filter(
    (f) => TEST_FILE.test(f) && !snap.untrackedAtStart.has(f),
  )) {
    const why = testWeakening(
      showAtBase(snap, file),
      readIfPresent(resolve(snap.root, file)),
    );
    if (why)
      failures.push({
        kind: "fail",
        reason: `${file}: ${why}. Restore the tests and fix the code instead`,
      });
  }

  // A file untracked at load has no base to compare, so map would call all its headers new.
  const frozen = [...changed.keys()].filter(
    (f) => isAllowed(f, spec.interfaceFrozen) && !snap.untrackedAtStart.has(f),
  );
  failures.push(...(await frozenChanges(snap, frozen)));
  failures.push(...(await rulesCheck(snap, new Set(changed.keys()))));
  return { failures, testOutput: tests.output };
}

export default function workerSensors(pi: ExtensionAPI) {
  const specPath = process.env.PI_WORKER_SPEC;
  if (!specPath) return;

  // Fail closed: a worker whose sensors cannot arm may not edit at all.
  let setupError: string | undefined;
  let spec: WorkerSpec | undefined;
  let snap: Snapshot | undefined;
  try {
    const parsed = parseSpec(readFileSync(specPath, "utf8"));
    if (typeof parsed === "string") setupError = `${specPath}: ${parsed}`;
    else spec = parsed;
    snap = takeSnapshot(process.cwd());
    if (spec && spec.interfaceFrozen.length > 0) {
      const gaps = frozenGaps(snap.root, spec.interfaceFrozen);
      if (gaps.length) {
        setupError = `interface-frozen files must spell out their interface before a freeze (fix these, or unfreeze the file): ${gaps.join("; ")}`;
      }
    }
  } catch (error) {
    setupError ??= `worker-sensors setup: ${error instanceof Error ? error.message : String(error)}`;
  }

  const bashBefore = new Map<string, BashSnapshot>();
  // Events carry the scout directory's name (sessions/scout/<pid>), as bin/scout's own do
  const record = (kind: string, detail: string) =>
    logEvent(
      kind,
      detail,
      process.env.PI_WORKER_REPORT
        ? basename(dirname(process.env.PI_WORKER_REPORT))
        : "",
    );
  let retriesUsed = 0;
  let verdict: { step: Exclude<Step, "retry">; reasons: string[] } | undefined;

  pi.on("tool_call", async (event) => {
    if (
      event.toolName !== "edit" &&
      event.toolName !== "write" &&
      event.toolName !== "bash"
    )
      return undefined;
    if (setupError || !spec || !snap)
      return { block: true, reason: setupError ?? "worker-sensors not armed" };
    const input = event.input as Record<string, unknown>;
    if (event.toolName === "bash") {
      const reason = forbiddenBash(
        String(input.command ?? ""),
        spec.allowedCommands,
      );
      if (reason) record("worker.block", `bash ${subjectOf(input)}`);
      if (reason) return { block: true, reason: `Blocked: ${reason}.` };
      const before = bashSnapshot(process.cwd());
      if (before) bashBefore.set(event.toolCallId, before);
      return undefined;
    }
    const target = repoRelative(
      String(input.path ?? ""),
      process.cwd(),
      snap.root,
    );
    if (isAllowed(target, spec.filesAllowed)) return undefined;
    record("worker.block", `${event.toolName} ${target}`);
    return {
      block: true,
      reason: `${target} is outside files-allowed (${spec.filesAllowed.join(", ")}). If the spec needs it, stop and report it under Blocked on me.`,
    };
  });

  // A bash call that changes files outside files-allowed is named in its own result, not only at settle.
  pi.on("tool_result", async (event) => {
    if (event.toolName !== "bash") return undefined;
    const before = bashBefore.get(event.toolCallId);
    bashBefore.delete(event.toolCallId);
    if (!before || !spec) return undefined;
    const allowed = spec.filesAllowed;
    const after = bashSnapshot(process.cwd());
    if (!after) return undefined;
    // Putting a file back, or removing an untracked one, is the undo this note asks for
    const undone = (c: { path: string; kind: string }): boolean =>
      c.kind === "reverted" ||
      (c.kind === "deleted" && before.files.get(c.path)?.status === "??");
    const outside = changedBy(before, after).filter(
      (c) => !isAllowed(c.path, allowed) && !undone(c),
    );
    if (!outside.length) return undefined;
    record("worker.outside", outside.map((c) => c.path).join(", "));
    const note =
      `\n[worker-sensors] this command changed ${outside.map((c) => c.path).join(", ")}, outside files-allowed (${allowed.join(", ")}). ` +
      "Undo it now (git restore, or rm for a new file), or the run fails at settle.\n";
    // Codemode scripts get structuredContent, not content: bash's declared result there is { output, ... } (pi 1.5.2).
    const structured = event.structuredContent as
      { output?: unknown } | undefined;
    return {
      content: [...event.content, { type: "text" as const, text: note }],
      structuredContent:
        structured && typeof structured.output === "string"
          ? { ...structured, output: structured.output + note }
          : event.structuredContent,
    };
  });

  pi.on("agent_before_settle", async (event) => {
    if (verdict) return undefined;
    if (setupError || !spec || !snap) {
      verdict = {
        step: "cannot-run",
        reasons: [setupError ?? "worker-sensors not armed"],
      };
      return undefined;
    }
    if (event.outcome !== "completed") {
      verdict = {
        step: "cannot-run",
        reasons: [`run ended: ${event.outcome}`],
      };
      return undefined;
    }
    const { failures, testOutput } = await runChecks(spec, snap);
    const step = nextStep(failures, retriesUsed);
    const reasons = failures.map((f) => f.reason);
    if (step !== "retry") {
      verdict = { step, reasons };
      return undefined;
    }
    retriesUsed += 1;
    record("worker.retry", reasons.join("; "));
    const content =
      `The worker sensors reran the checks and they failed:\n- ${reasons.join("\n- ")}\n\n` +
      `Last ${OUTPUT_TAIL_LINES} lines of \`${spec.tests}\`:\n\`\`\`\n${tail(testOutput, OUTPUT_TAIL_LINES)}\n\`\`\`\n` +
      "Fix these within files-allowed, then end with the four report headings again. This is the only retry.";
    return {
      entries: [
        {
          type: "custom_message",
          customType: "worker-sensors",
          content,
          display: true,
        },
      ],
      continue: true,
    };
  });

  pi.on("agent_settled", async () => {
    const final = verdict ?? {
      step: "cannot-run" as const,
      reasons: ["settle check never ran"],
    };
    const label = final.step.toUpperCase();
    process.stdout.write(
      `\nWORKER-SENSORS: ${label}${final.reasons.length ? ` ${final.reasons.join("; ")}` : ""}\n`,
    );
    record(
      "worker.verdict",
      `${label} retries=${retriesUsed}${final.reasons.length ? ` ${final.reasons.join("; ")}` : ""}`,
    );
    const reportPath = process.env.PI_WORKER_REPORT;
    if (reportPath)
      writeFileSync(
        reportPath,
        `${JSON.stringify({ verdict: label, reasons: final.reasons, retriesUsed })}\n`,
      );
  });
}
