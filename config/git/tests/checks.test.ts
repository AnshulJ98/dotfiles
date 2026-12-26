// Run: node --test 'config/git/tests/*.test.ts'
// repo-check and the hooks `git-hooks-install --checks` adds. Real git, temp repos only.
import "../../pi/tests/hermetic.ts";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, join, resolve } from "node:path";
import { test } from "node:test";
import { setTimeout as sleep } from "node:timers/promises";

const ROOT = resolve(import.meta.dirname, "../../..");
const BIN = join(ROOT, "config/git/bin");
const TEMPLATE = join(ROOT, "config/git/template");
const MARK = "# repo-check-hook";

const tmp = (prefix: string) => mkdtempSync(join(tmpdir(), prefix));
const emptyConfig = join(tmp("checks-cfg-"), "gitconfig");
writeFileSync(emptyConfig, "");

const env = (extra: NodeJS.ProcessEnv = {}): NodeJS.ProcessEnv => ({
  ...process.env,
  GIT_CONFIG_GLOBAL: emptyConfig,
  GIT_CONFIG_NOSYSTEM: "1",
  GIT_AUTHOR_NAME: "t",
  GIT_AUTHOR_EMAIL: "t@t",
  GIT_COMMITTER_NAME: "t",
  GIT_COMMITTER_EMAIL: "t@t",
  PATH: `${BIN}${delimiter}${process.env.PATH ?? ""}`,
  ...extra,
});

function run(
  cwd: string,
  cmd: string,
  args: string[],
  extra?: NodeJS.ProcessEnv,
) {
  const r = spawnSync(cmd, args, { cwd, env: env(extra), encoding: "utf8" });
  return { status: r.status, out: r.stdout ?? "", err: r.stderr ?? "" };
}
const git = (cwd: string, ...args: string[]) =>
  run(cwd, "git", ["-c", "init.defaultBranch=main", ...args]);
function mustGit(cwd: string, ...args: string[]) {
  const r = git(cwd, ...args);
  assert.equal(r.status, 0, `git ${args.join(" ")}: ${r.err}`);
  return r.out.trim();
}

type Files = Record<string, string>;
/** Writes files; `check` and `check.sh` are made executable unless the name starts with "-". */
function put(repo: string, files: Files) {
  for (const [name, text] of Object.entries(files)) {
    const path = join(repo, name.replace(/^-/, ""));
    writeFileSync(path, text);
    if (name === "check" || name === "check.sh") chmodSync(path, 0o755);
  }
}
/** A repo on main with one commit holding files; the check hooks are installed unless hooks is false. */
function makeRepo(files: Files, hooks = true): string {
  const repo = tmp("checks-repo-");
  mustGit(repo, "init", "-q", "--template=");
  put(repo, { "a.txt": "a\n", ...files });
  mustGit(repo, "add", ".");
  mustGit(repo, "commit", "-qm", "init");
  if (hooks) {
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.equal(r.status, 0, r.err);
  }
  return repo;
}
/** A branch off the current one with one commit; ends on the branch it started from. */
function branch(repo: string, name: string, files: Files) {
  const from = mustGit(repo, "branch", "--show-current");
  mustGit(repo, "switch", "-qc", name);
  put(repo, files);
  mustGit(repo, "add", ".");
  mustGit(repo, "commit", "-qm", name);
  mustGit(repo, "switch", "-q", from);
}
const pkg = (scripts: Record<string, string>) => JSON.stringify({ scripts });
const PASS = "#!/bin/sh\nexit 0\n";
// Passes while good.txt says yes, so a branch breaks it by changing that file only.
const GOOD = "#!/bin/sh\ngrep -q yes good.txt\n";

test("which command it picks", async (t) => {
  const cases: [string, Files, string][] = [
    ["nothing", {}, ""],
    ["check", { check: PASS }, "./check"],
    ["check.sh", { "check.sh": PASS }, "./check.sh"],
    ["check wins over check.sh", { check: PASS, "check.sh": PASS }, "./check"],
    [
      "check.sh wins over package.json",
      { "check.sh": PASS, "package.json": pkg({ test: "x" }) },
      "./check.sh",
    ],
    [
      "check and test scripts",
      { "package.json": pkg({ check: "x", test: "x" }) },
      "npm run check && npm run test",
    ],
    [
      "check replaces lint",
      { "package.json": pkg({ check: "x", lint: "x" }) },
      "npm run check",
    ],
    [
      "lint and test scripts",
      { "package.json": pkg({ lint: "x", test: "x" }) },
      "npm run lint && npm run test",
    ],
    [
      "npm's placeholder test is no test",
      {
        "package.json": pkg({
          test: 'echo "Error: no test specified" && exit 1',
        }),
      },
      "",
    ],
    [
      "a real test that prints those words counts",
      { "package.json": pkg({ test: "echo no test specified; exit 3" }) },
      "npm run test",
    ],
    ["a package.json without scripts", { "package.json": "{}" }, ""],
    [
      "pnpm by its lockfile",
      { "package.json": pkg({ test: "x" }), "pnpm-lock.yaml": "" },
      "pnpm run test",
    ],
    [
      "yarn by its lockfile",
      { "package.json": pkg({ test: "x" }), "yarn.lock": "" },
      "yarn run test",
    ],
    [
      "bun by its lockfile",
      { "package.json": pkg({ test: "x" }), "bun.lock": "" },
      "bun run test",
    ],
  ];
  for (const [name, files, want] of cases)
    await t.test(name, () => {
      const r = run(makeRepo(files, false), "repo-check", ["--print"]);
      assert.equal(r.status, 0, r.err);
      assert.equal(r.out, `${want}\n`);
    });
});

test("by hand", async (t) => {
  const cases: [string, Files, number, RegExp][] = [
    ["passes", { check: PASS }, 0, /repo-check: by hand: \.\/check\n.*passed/s],
    ["fails", { check: "#!/bin/sh\nexit 3\n" }, 1, /failed \(exit 3\)/],
    ["nothing to run passes and says so", {}, 0, /nothing checked/],
    [
      "a check without the executable bit fails",
      { "-check": PASS },
      1,
      /check is not executable/,
    ],
    [
      "a broken package.json fails",
      { "package.json": "{" },
      1,
      /could not read .*package\.json/,
    ],
  ];
  for (const [name, files, status, says] of cases)
    await t.test(name, () => {
      const r = run(makeRepo(files, false), "repo-check", []);
      assert.equal(r.status, status, r.err);
      assert.match(r.err, says);
    });
  await t.test("from a subdirectory it runs at the top", () => {
    const repo = makeRepo({ check: "#!/bin/sh\ntest -f a.txt\n" }, false);
    run(repo, "mkdir", ["sub"]);
    assert.equal(run(join(repo, "sub"), "repo-check", []).status, 0);
  });
  await t.test("usage and no repo exit 2", () => {
    assert.equal(run(ROOT, "repo-check", ["post-merge"]).status, 2);
    assert.equal(run(tmp("checks-none-"), "repo-check", []).status, 2);
  });
  await t.test("a check over the limit is stopped", () => {
    const repo = makeRepo({ check: "#!/bin/sh\nsleep 30\n" }, false);
    const started = Date.now();
    const r = run(repo, "repo-check", [], { REPO_CHECK_SECS: "1" });
    assert.equal(r.status, 1);
    assert.match(r.err, /failed \(no result after 1s\)/);
    assert.ok(Date.now() - started < 10_000);
  });
  await t.test("at the limit nothing the check started runs on", async () => {
    const repo = makeRepo(
      {
        check:
          "#!/bin/sh\n(trap '' TERM; sleep 3; echo late >late.txt) &\nwait\n",
      },
      false,
    );
    const r = run(repo, "repo-check", [], { REPO_CHECK_SECS: "1" });
    assert.equal(r.status, 1);
    await sleep(2500);
    assert.ok(!existsSync(join(repo, "late.txt")));
  });
  await t.test("staged changes are named", () => {
    const repo = makeRepo({ check: PASS }, false);
    put(repo, { "a.txt": "staged\n" });
    mustGit(repo, "add", ".");
    assert.match(run(repo, "repo-check", []).err, /uncommitted changes/);
  });
  await t.test("a check that ignores the first signal is killed", () => {
    const repo = makeRepo(
      { check: "#!/bin/sh\ntrap '' TERM\nexec sleep 30\n" },
      false,
    );
    const started = Date.now();
    const r = run(repo, "repo-check", [], { REPO_CHECK_SECS: "1" });
    assert.equal(r.status, 1);
    assert.ok(Date.now() - started < 15_000);
  });
  await t.test("a signal stops the check too", async () => {
    const repo = makeRepo(
      { check: "#!/bin/sh\necho $$ >pid.txt\nsleep 30\necho late >late.txt\n" },
      false,
    );
    const child = spawn("repo-check", [], { cwd: repo, env: env() });
    const ended = new Promise((done) => child.on("exit", done));
    while (!existsSync(join(repo, "pid.txt"))) await sleep(20);
    child.kill("SIGINT");
    assert.equal(await ended, 1);
    await sleep(200);
    const pid = Number(readFileSync(join(repo, "pid.txt"), "utf8"));
    assert.throws(() => process.kill(pid, 0), "the check still runs");
  });
});

test("a merge", async (t) => {
  await t.test("a failing test stops a merge into main", () => {
    const repo = makeRepo({ check: GOOD, "good.txt": "yes\n" });
    branch(repo, "broken", { "good.txt": "no\n" });
    const before = mustGit(repo, "rev-parse", "main");
    const r = git(repo, "merge", "--no-ff", "-m", "m", "broken");
    assert.equal(r.status, 1);
    assert.match(r.err, /failed \(exit 1\): the merge is not committed/);
    assert.equal(mustGit(repo, "rev-parse", "main"), before);
    mustGit(repo, "merge", "--abort");
  });
  await t.test("a passing test lets it through", () => {
    const repo = makeRepo({ check: GOOD, "good.txt": "yes\n" });
    branch(repo, "fine", { "b.txt": "b\n" });
    const r = git(repo, "merge", "--no-ff", "-m", "m", "fine");
    assert.equal(r.status, 0, r.err);
    assert.match(r.err, /repo-check: passed/);
  });
  await t.test("it checks the merged result, not either side", () => {
    // Each branch passes alone; together the two files make the check fail.
    const both =
      "#!/bin/sh\nif [ -f x.txt ] && [ -f y.txt ]; then exit 1; fi\n";
    const repo = makeRepo({ check: both });
    branch(repo, "x", { "x.txt": "x\n" });
    branch(repo, "y", { "y.txt": "y\n" });
    assert.equal(git(repo, "merge", "--no-ff", "-m", "m", "x").status, 0);
    assert.equal(git(repo, "merge", "--no-ff", "-m", "m", "y").status, 1);
  });
  await t.test("with no main, master or origin every branch counts", () => {
    const repo = makeRepo({ check: "#!/bin/sh\nexit 1\n" });
    branch(repo, "work", { "b.txt": "b\n" });
    mustGit(repo, "branch", "-m", "trunk");
    assert.equal(git(repo, "merge", "--no-ff", "-m", "m", "work").status, 1);
  });
  await t.test("a branch named origin/main does not hide the default", () => {
    const repo = makeRepo({ check: "#!/bin/sh\nexit 1\n" });
    branch(repo, "work", { "b.txt": "b\n" });
    mustGit(repo, "update-ref", "refs/remotes/origin/main", "HEAD");
    mustGit(
      repo,
      "symbolic-ref",
      "refs/remotes/origin/HEAD",
      "refs/remotes/origin/main",
    );
    mustGit(repo, "branch", "origin/main");
    assert.equal(git(repo, "merge", "--no-ff", "-m", "m", "work").status, 1);
  });
  await t.test("a merge into another branch is not checked", () => {
    const repo = makeRepo({ check: "#!/bin/sh\nexit 1\n" });
    branch(repo, "work", { "b.txt": "b\n" });
    mustGit(repo, "switch", "-qc", "topic");
    const r = git(repo, "merge", "--no-ff", "-m", "m", "work");
    assert.equal(r.status, 0, r.err);
    assert.doesNotMatch(r.err, /repo-check/);
  });
  await t.test("the commit that ends a conflicted merge is checked", () => {
    const repo = makeRepo({ check: GOOD, "good.txt": "yes\n" });
    branch(repo, "side", { "a.txt": "side\n" });
    put(repo, { "a.txt": "main\n" });
    const plain = git(repo, "commit", "-qam", "main side");
    assert.equal(plain.status, 0, plain.err);
    assert.doesNotMatch(plain.err, /repo-check/, "a plain commit is unchecked");
    assert.equal(git(repo, "merge", "--no-ff", "-m", "m", "side").status, 1);
    put(repo, { "a.txt": "both\n", "good.txt": "no\n" });
    mustGit(repo, "add", ".");
    const refused = git(repo, "commit", "-qm", "merged");
    assert.equal(refused.status, 1);
    assert.match(refused.err, /the merge is not committed/);
    put(repo, { "good.txt": "yes\n" });
    mustGit(repo, "add", ".");
    mustGit(repo, "commit", "-qm", "merged");
  });
  await t.test("the commit after a squash merge is checked", () => {
    const repo = makeRepo({ check: "#!/bin/sh\nexit 1\n" });
    branch(repo, "side", { "b.txt": "b\n" });
    mustGit(repo, "merge", "--squash", "side");
    assert.equal(git(repo, "commit", "-qm", "squashed").status, 1);
  });
  await t.test("the check can use git in a repo of its own", () => {
    // In a linked worktree git gives its hooks GIT_DIR, which would point the check's git here.
    const inner =
      '#!/bin/sh\nset -e\nd=$(mktemp -d)\ncd "$d"\ngit init -q\necho x >x\ngit add x\ngit commit -qm inner\n';
    const repo = makeRepo({ check: inner });
    branch(repo, "fine", { "b.txt": "b\n" });
    mustGit(repo, "switch", "-qc", "elsewhere");
    const linked = join(tmp("checks-linked-"), "w");
    mustGit(repo, "worktree", "add", "-q", linked, "main");
    const r = git(linked, "merge", "--no-ff", "-m", "m", "fine");
    assert.equal(r.status, 0, r.err);
    assert.match(r.err, /repo-check: passed/);
    assert.equal(mustGit(linked, "log", "-1", "--format=%s"), "m");
    assert.equal(mustGit(linked, "log", "--format=%s", "-1", "main^1"), "init");
    assert.equal(mustGit(linked, "ls-files"), "a.txt\nb.txt\ncheck");
  });
  await t.test("uncommitted files are named", () => {
    const repo = makeRepo({ check: PASS });
    branch(repo, "fine", { "b.txt": "b\n" });
    put(repo, { "stray.txt": "s\n" });
    const r = git(repo, "merge", "--no-ff", "-m", "m", "fine");
    assert.match(r.err, /uncommitted changes are part of this check/);
  });
});

test("a push", async (t) => {
  const withRemote = (repo: string) => {
    const remote = tmp("checks-remote-");
    mustGit(remote, "init", "-q", "--bare", "--template=");
    mustGit(repo, "remote", "add", "origin", remote);
    return remote;
  };
  await t.test("a failing test stops it, from any branch", () => {
    const repo = makeRepo({ check: "#!/bin/sh\nexit 1\n" });
    const remote = withRemote(repo);
    mustGit(repo, "switch", "-qc", "topic");
    const r = git(repo, "push", "origin", "topic");
    assert.notEqual(r.status, 0);
    assert.match(r.err, /failed \(exit 1\): nothing was pushed/);
    assert.equal(mustGit(remote, "branch", "--list"), "");
  });
  await t.test(
    "a passing test lets it through, and a later hook body still gets the ref list",
    () => {
      const repo = makeRepo({ check: "#!/bin/sh\ncat >/dev/null\n" });
      withRemote(repo);
      const hook = join(repo, ".git/hooks/pre-push");
      writeFileSync(
        hook,
        `${readFileSync(hook, "utf8")}read -r ref rest && echo "body got $ref" >&2\n`,
      );
      const r = git(repo, "push", "origin", "main");
      assert.equal(r.status, 0, r.err);
      assert.match(r.err, /body got refs\/heads\/main/);
    },
  );
});

test("git-hooks-install --checks", async (t) => {
  await t.test("the template gives no new repo these hooks", () => {
    for (const name of readdirSync(join(TEMPLATE, "hooks")))
      assert.doesNotMatch(
        readFileSync(join(TEMPLATE, "hooks", name), "utf8"),
        /repo-check/,
      );
  });
  await t.test("after the guard's line, once, whichever comes first", () => {
    for (const order of [
      [[], ["--checks"]],
      [["--checks"], []],
    ]) {
      const repo = makeRepo({ check: PASS }, false);
      for (const flags of [...order, ["--checks"]])
        run(ROOT, "git-hooks-install", [...flags, repo]);
      const lines = readFileSync(join(repo, ".git/hooks/pre-push"), "utf8")
        .trimEnd()
        .split("\n");
      assert.equal(lines.length, 3);
      assert.match(lines[1], /auto-guard pre-push/);
      assert.ok(lines[2].endsWith(MARK));
    }
  });
  await t.test("a refusal by the guard runs no check", () => {
    const repo = makeRepo({ check: PASS }, false);
    for (const flags of [[], ["--checks"]])
      run(ROOT, "git-hooks-install", [...flags, repo]);
    branch(repo, "fine", { "b.txt": "b\n" });
    put(repo, { "AUTO.md": "auto\n" });
    const r = git(repo, "merge", "--no-ff", "-m", "m", "fine");
    assert.equal(r.status, 1);
    assert.match(r.err, /auto-guard: AUTO\.md is present/);
    assert.doesNotMatch(r.err, /repo-check/);
  });
  await t.test(
    "a short PATH finds it in ~/.local/bin; without it the merge stops",
    () => {
      const repo = makeRepo({ check: PASS });
      branch(repo, "fine", { "b.txt": "b\n" });
      const home = tmp("checks-home-");
      const extra = { HOME: home, PATH: process.env.PATH };
      const merge = ["merge", "--no-ff", "-m", "m", "fine"];
      const missing = run(repo, "git", merge, extra);
      assert.equal(missing.status, 1);
      assert.match(missing.err, /repo-check: .*not found/);
      mustGit(repo, "merge", "--abort");
      mkdirSync(join(home, ".local/bin"), { recursive: true });
      symlinkSync(join(BIN, "repo-check"), join(home, ".local/bin/repo-check"));
      const found = run(repo, "git", merge, extra);
      assert.equal(found.status, 0, found.err);
      assert.match(found.err, /repo-check: passed/);
    },
  );
  await t.test("a hook it cannot add to safely is left alone and named", () => {
    const repo = makeRepo({ check: PASS }, false);
    const hook = (name: string) => join(repo, ".git/hooks", name);
    mkdirSync(join(repo, ".git/hooks"), { recursive: true });
    const shared = join(tmp("checks-shared-"), "hook");
    writeFileSync(shared, "#!/bin/sh\ntrue\n", { mode: 0o755 });
    symlinkSync(shared, hook("pre-commit"));
    writeFileSync(hook("pre-merge-commit"), "#!/bin/sh\ntrue\n", {
      mode: 0o644,
    });
    writeFileSync(hook("pre-push"), "#!/bin/sh\r\ntrue\r\n", { mode: 0o755 });
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.equal(r.out.match(/skipped pre-/g)?.length, 3, r.out);
    assert.doesNotMatch(readFileSync(shared, "utf8"), /repo-check/);
  });
  await t.test("a hooks folder it may not write is a failure", () => {
    const repo = makeRepo({ check: PASS }, false);
    const hooks = join(repo, ".git/hooks");
    mkdirSync(hooks, { recursive: true });
    chmodSync(hooks, 0o555);
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    chmodSync(hooks, 0o755);
    assert.equal(r.status, 1);
    assert.doesNotMatch(r.out, /installed/);
  });
  await t.test("a hook it may not write is a failure", () => {
    const repo = makeRepo({ check: PASS }, false);
    mkdirSync(join(repo, ".git/hooks"), { recursive: true });
    const hook = join(repo, ".git/hooks/pre-push");
    writeFileSync(hook, "#!/bin/sh\ntrue\n", { mode: 0o555 });
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.equal(r.status, 1);
    assert.match(r.out, /failed pre-push: no permission/);
  });
  await t.test("a hook that is one line without a newline still runs", () => {
    const repo = makeRepo({ check: PASS }, false);
    const hook = join(repo, ".git/hooks/pre-push");
    mkdirSync(join(repo, ".git/hooks"), { recursive: true });
    writeFileSync(hook, "#!/bin/sh", { mode: 0o755 });
    run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.match(run(repo, hook, []).err, /repo-check: passed/);
  });
  await t.test("a core.hooksPath repo is told what to do", () => {
    const repo = makeRepo({ check: PASS }, false);
    mustGit(repo, "config", "core.hooksPath", "githooks");
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.match(r.out, /call repo-check <hook> from the hooks there/);
  });
});
