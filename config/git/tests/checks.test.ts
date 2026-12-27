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
  unlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, dirname, join, resolve } from "node:path";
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
  // A command that hangs fails its test instead of holding the run.
  const r = spawnSync(cmd, args, {
    cwd,
    env: env(extra),
    encoding: "utf8",
    timeout: 60_000,
    killSignal: "SIGKILL",
  });
  assert.equal(r.error, undefined, `${cmd} ${args.join(" ")}`);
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
    mkdirSync(dirname(path), { recursive: true });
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
    while (!existsSync(join(repo, "pid.txt"))) {
      assert.equal(child.exitCode, null, "repo-check ended before its check");
      await sleep(20);
    }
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

test("a change to the check itself", async (t) => {
  const merge = (repo: string, name: string, ok = "") =>
    run(repo, "git", ["merge", "--no-ff", "-m", "m", name], {
      REPO_CHECK_CHANGED_OK: ok,
    });
  /** The id a refusal prints; fails when the merge or push was not refused for this. */
  const idOf = (r: { status: number | null; err: string }) => {
    assert.notEqual(r.status, 0, r.err);
    const id = /REPO_CHECK_CHANGED_OK=([0-9a-f]{12})/.exec(r.err)?.[1];
    assert.ok(id, r.err);
    return id;
  };
  const RUNNER = { "package.json": pkg({ test: "sh ./run.sh" }) };
  const good = { "good.txt": "yes\n" };

  const refused: [string, Files, Files, string][] = [
    [
      "a check.sh that passes everything",
      { "check.sh": GOOD, ...good },
      { "check.sh": PASS, "good.txt": "no\n" },
      "check.sh",
    ],
    [
      "a new check that hides check.sh",
      { "check.sh": GOOD, ...good },
      { check: PASS },
      "check",
    ],
    [
      "a script in package.json",
      { "package.json": pkg({ test: "grep -q yes good.txt" }), ...good },
      { "package.json": pkg({ test: "true" }) },
      "package.json",
    ],
    [
      "a script that the check script runs",
      { "package.json": pkg({ check: "npm run types", types: "false" }) },
      { "package.json": pkg({ check: "npm run types", types: "true" }) },
      "package.json",
    ],
    [
      "a new script that runs before the test",
      { "package.json": pkg({ test: "true" }) },
      { "package.json": pkg({ test: "true", pretest: "true" }) },
      "package.json",
    ],
    [
      "a file that the script names",
      { ...RUNNER, "run.sh": GOOD, ...good },
      { "run.sh": PASS },
      "run.sh",
    ],
    [
      "a script that check.sh names, emptied",
      {
        "check.sh": "#!/bin/sh\n[ ! -f ./lint.py ] || python3 lint.py\n",
        "lint.py": "exit(1)\n",
      },
      { "lint.py": "" },
      "lint.py",
    ],
  ];
  for (const [name, before, after, file] of refused)
    await t.test(`refused: ${name}`, () => {
      const repo = makeRepo(before);
      branch(repo, "work", after);
      const main = mustGit(repo, "rev-parse", "main");
      const r = merge(repo, "work");
      idOf(r);
      assert.match(r.err, new RegExp(`changes the check itself: ${file}\n`));
      assert.equal(mustGit(repo, "rev-parse", "main"), main);
    });

  await t.test(
    "refused: a script's name with a space, its mode, its link",
    () => {
      const repo = makeRepo({
        "check.sh":
          '#!/bin/sh\nsh "lint suite.sh" && sh run.sh && sh link.sh\n',
        "lint suite.sh": "exit 0\n",
        "run.sh": "exit 0\n",
        "other.sh": "exit 0\n",
      });
      symlinkSync("run.sh", join(repo, "link.sh"));
      chmodSync(join(repo, "run.sh"), 0o755);
      mustGit(repo, "add", ".");
      mustGit(repo, "commit", "-qm", "link");
      const change = (name: string, edit: () => void) => {
        mustGit(repo, "switch", "-qc", name);
        edit();
        mustGit(repo, "add", "-A");
        mustGit(repo, "commit", "-qm", name);
        mustGit(repo, "switch", "-q", "main");
        const r = merge(repo, name);
        idOf(r);
        mustGit(repo, "merge", "--abort");
        return r.err;
      };
      const space = change("space", () =>
        put(repo, { "lint suite.sh": "exit 0 # x\n" }),
      );
      assert.match(space, /itself: lint suite\.sh\n/);
      const mode = change("mode", () => chmodSync(join(repo, "run.sh"), 0o644));
      assert.match(mode, /itself: run\.sh\n/);
      const link = change("link", () => {
        unlinkSync(join(repo, "link.sh"));
        symlinkSync("other.sh", join(repo, "link.sh"));
      });
      assert.match(link, /itself: link\.sh\n/);
    },
  );
  await t.test("a folder called check is no check", () => {
    const repo = makeRepo({ "check.sh": GOOD, ...good });
    mkdirSync(join(repo, "check"));
    branch(repo, "folder", { "check/README": "x\n" });
    assert.equal(merge(repo, "folder").status, 0);
    branch(repo, "work", { "check.sh": PASS });
    idOf(merge(repo, "work"));
  });
  await t.test("a link called check that leads to a folder is no check", () => {
    const repo = makeRepo({ "check.sh": GOOD, ...good });
    mkdirSync(join(repo, "checks"));
    put(repo, { "checks/README": "x\n" });
    symlinkSync("checks", join(repo, "check"));
    mustGit(repo, "add", ".");
    mustGit(repo, "commit", "-qm", "link");
    branch(repo, "work", { "check.sh": PASS });
    idOf(merge(repo, "work"));
  });
  await t.test("the id covers a script that only the new check names", () => {
    const repo = makeRepo({ "check.sh": PASS });
    branch(repo, "work", {
      "check.sh": "#!/bin/sh\nsh new.sh\n",
      "new.sh": "exit 0\n",
    });
    const id = idOf(merge(repo, "work"));
    mustGit(repo, "merge", "--abort");
    mustGit(repo, "switch", "-q", "work");
    put(repo, { "new.sh": "echo other\n" });
    mustGit(repo, "commit", "-qam", "other");
    mustGit(repo, "switch", "-q", "main");
    assert.notEqual(idOf(merge(repo, "work", id)), id);
  });
  await t.test("a script reached by cd, and one the check waited for", () => {
    const repo = makeRepo({
      "check.sh":
        "#!/bin/sh\n[ ! -f extra.sh ] || sh extra.sh\ncd scripts && sh lint.sh\n",
    });
    mkdirSync(join(repo, "scripts"));
    put(repo, { "scripts/lint.sh": "exit 0\n" });
    mustGit(repo, "add", ".");
    mustGit(repo, "commit", "-qm", "scripts");
    branch(repo, "cd", { "scripts/lint.sh": "exit 0 # x\n" });
    assert.match(merge(repo, "cd").err, /itself: scripts\/lint\.sh\n/);
    mustGit(repo, "merge", "--abort");
    branch(repo, "extra", { "extra.sh": "exit 0\n" });
    assert.match(merge(repo, "extra").err, /itself: extra\.sh\n/);
  });
  await t.test("a name in another folder, and one git would quote", () => {
    const repo = makeRepo({
      "check.sh": "#!/bin/sh\nsh ./sub/lint.sh && sh 'lint,é.sh'\n",
      "lint.sh": "a\n",
      "lint,é.sh": "exit 0\n",
    });
    mkdirSync(join(repo, "sub"));
    put(repo, { "sub/lint.sh": "exit 0\n" });
    mustGit(repo, "add", ".");
    mustGit(repo, "commit", "-qm", "sub");
    branch(repo, "fine", { "lint.sh": "b\n" });
    const fine = merge(repo, "fine");
    assert.equal(fine.status, 0, fine.err);
    branch(repo, "sub-work", { "sub/lint.sh": "exit 0 # x\n" });
    assert.match(merge(repo, "sub-work").err, /itself: sub\/lint\.sh\n/);
    mustGit(repo, "merge", "--abort");
    branch(repo, "quoted", { "lint,é.sh": "exit 0 # x\n" });
    idOf(merge(repo, "quoted"));
  });
  await t.test("a package.json that cannot be read gets no id", () => {
    const repo = makeRepo({ "package.json": pkg({ test: "true" }) });
    branch(repo, "work", { "package.json": "{" });
    const r = merge(repo, "work");
    assert.equal(r.status, 1);
    assert.match(r.err, /package\.json that cannot be read/);
    assert.doesNotMatch(r.err, /REPO_CHECK_CHANGED_OK/);
    const broken = makeRepo({ "package.json": "{" });
    branch(broken, "work", { "package.json": "not json" });
    assert.match(merge(broken, "work").err, /that cannot be read/);
  });

  const allowed: [string, Files, Files][] = [
    [
      "package.json without a change to what runs",
      { "package.json": pkg({ test: "true", dev: "x" }) },
      {
        "package.json": JSON.stringify({
          version: "2.0.0",
          scripts: { dev: "y", test: "true" },
        }),
      },
    ],
    ["another file", { "check.sh": PASS }, { "b.txt": "b\n" }],
    [
      "data and a test that the check names",
      {
        "check.sh": "#!/bin/sh\ncat good.txt a.test.js\n",
        ...good,
        "a.test.js": "",
      },
      { "good.txt": "more\n", "a.test.js": "// more\n" },
    ],
    ["a first check", {}, { "check.sh": PASS }],
    [
      "a script that shares its name with one run elsewhere",
      {
        "check.sh": "#!/bin/sh\n(cd s && sh lint.sh); sh format.sh\n",
        "s/lint.sh": "exit 0\n",
        "s/format.sh": "a\n",
        "format.sh": "exit 0\n",
      },
      { "s/format.sh": "b\n" },
    ],
    [
      "a script named only in a comment",
      { "check.sh": "#!/bin/sh\n# see tools.sh\nexit 0\n", "tools.sh": "a\n" },
      { "tools.sh": "b\n" },
    ],
    [
      "npm's placeholder test, removed",
      {
        "package.json": pkg({
          check: "true",
          test: 'echo "Error: no test specified" && exit 1',
        }),
      },
      { "package.json": pkg({ check: "true" }) },
    ],
  ];
  for (const [name, before, after] of allowed)
    await t.test(`allowed: ${name}`, () => {
      const repo = makeRepo(before);
      branch(repo, "work", after);
      const r = merge(repo, "work");
      assert.equal(r.status, 0, r.err);
    });

  await t.test(
    "the id lets this change through, says so, and still checks",
    () => {
      const repo = makeRepo({ "check.sh": GOOD, ...good });
      branch(repo, "work", { "check.sh": `${GOOD}# more\n` });
      const id = idOf(merge(repo, "work"));
      mustGit(repo, "merge", "--abort");
      const r = merge(repo, "work", id);
      assert.equal(r.status, 0, r.err);
      assert.match(r.err, /changes the check itself: check\.sh/);
      assert.match(r.err, new RegExp(`allowed by REPO_CHECK_CHANGED_OK=${id}`));
      assert.match(r.err, /passed/);

      branch(repo, "broken", {
        "check.sh": `${GOOD}# again\n`,
        "good.txt": "no\n",
      });
      const next = idOf(merge(repo, "broken", id));
      assert.notEqual(next, id);
      mustGit(repo, "merge", "--abort");
      const failed = merge(repo, "broken", next);
      assert.equal(failed.status, 1);
      assert.match(failed.err, /failed \(exit 1\)/);
    },
  );
  await t.test("the commit after a squash merge", () => {
    const repo = makeRepo({ "check.sh": GOOD, ...good });
    branch(repo, "work", { "check.sh": PASS });
    mustGit(repo, "merge", "--squash", "work");
    idOf(git(repo, "commit", "-qm", "squashed"));
  });
  await t.test("the commit -a that ends a conflicted merge", () => {
    const repo = makeRepo({ "check.sh": GOOD, ...good });
    branch(repo, "work", { "check.sh": PASS, "a.txt": "work\n" });
    put(repo, { "a.txt": "main\n" });
    mustGit(repo, "commit", "-qam", "main side");
    assert.equal(merge(repo, "work").status, 1);
    put(repo, { "a.txt": "both\n" });
    idOf(git(repo, "commit", "-qam", "merged"));
  });
  await t.test("a staged change that the work tree hides", () => {
    const repo = makeRepo({ "check.sh": GOOD, ...good });
    branch(repo, "work", { "check.sh": PASS });
    mustGit(repo, "merge", "--no-ff", "--no-commit", "work");
    put(repo, { "check.sh": GOOD });
    idOf(git(repo, "commit", "-qm", "merged"));
  });
  await t.test("a push", () => {
    const remote = tmp("checks-remote-");
    mustGit(remote, "init", "-q", "--bare", "--template=");
    const repo = makeRepo({ "check.sh": GOOD, ...good });
    mustGit(repo, "remote", "add", "origin", remote);
    const push = (name: string, ok = "") =>
      run(repo, "git", ["push", "-q", "origin", name], {
        REPO_CHECK_CHANGED_OK: ok,
      });
    // Nothing on the remote yet, so nothing to compare with.
    const first = push("main");
    assert.equal(first.status, 0, first.err);
    put(repo, { "b.txt": "b\n" });
    mustGit(repo, "add", ".");
    mustGit(repo, "commit", "-qm", "b");
    assert.equal(push("main").status, 0);
    branch(repo, "work", { "check.sh": PASS });
    const id = idOf(merge(repo, "work"));
    mustGit(repo, "merge", "--abort");
    assert.equal(merge(repo, "work", id).status, 0);
    // The same change has the same id: the yes to the merge names the push too.
    assert.equal(idOf(push("main")), id);
    assert.equal(push("main", id).status, 0);
    assert.equal(push("main").status, 0);
    mustGit(repo, "switch", "-qc", "topic");
    put(repo, { "check.sh": GOOD });
    mustGit(repo, "commit", "-qam", "topic");
    idOf(push("topic"));

    // What is pushed counts, not what is checked out, and on any remote.
    mustGit(repo, "switch", "-q", "main");
    branch(repo, "docs", { "docs.txt": "x\n" });
    mustGit(repo, "switch", "-q", "topic");
    const docs = push("docs");
    assert.equal(docs.status, 0, docs.err);
    mustGit(repo, "switch", "-q", "docs");
    idOf(push("topic"));
    mustGit(repo, "remote", "rename", "origin", "backup");
    idOf(run(repo, "git", ["push", "-q", "backup", "topic"]));
    const gone = run(repo, "git", ["push", "-q", "backup", ":docs"]);
    assert.equal(gone.status, 0, gone.err);

    // A default branch this clone cannot name; an older main is still there.
    mustGit(repo, "switch", "-qc", "trunk", "main");
    put(repo, { "check.sh": "#!/bin/sh\nexit 0 # trunk\n" });
    mustGit(repo, "commit", "-qam", "trunk");
    mustGit(repo, "push", "-q", "--no-verify", "backup", "trunk");
    branch(repo, "notes", { "notes.txt": "x\n" });
    const notes = run(repo, "git", ["push", "-q", "backup", "notes"]);
    assert.equal(notes.status, 0, notes.err);

    mustGit(repo, "update-ref", "-d", "refs/remotes/backup/main");
    branch(repo, "late", { "check.sh": "#!/bin/sh\nexit 0 # late\n" });
    idOf(run(repo, "git", ["push", "-q", "backup", "late"]));

    const old = run(repo, "repo-check", ["pre-push"]);
    assert.equal(old.status, 1);
    assert.match(old.err, /run git-hooks-install --checks/);
  });
  await t.test("a push hook that follows still gets the ref list", () => {
    const remote = tmp("checks-remote-");
    mustGit(remote, "init", "-q", "--bare", "--template=");
    const repo = makeRepo({ check: PASS });
    mustGit(repo, "remote", "add", "origin", remote);
    const hook = join(repo, ".git/hooks/pre-push");
    writeFileSync(hook, `${readFileSync(hook, "utf8")}cat >refs.txt\n`);
    mustGit(repo, "push", "-q", "origin", "main");
    assert.match(
      readFileSync(join(repo, "refs.txt"), "utf8"),
      /^refs\/heads\/main [0-9a-f]{40} refs\/heads\/main 0{40}\n$/,
    );
  });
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
  await t.test("an older line is replaced, and the rest kept", () => {
    const repo = makeRepo({ check: PASS });
    const hook = join(repo, ".git/hooks/pre-push");
    const now = readFileSync(hook, "utf8");
    const old = `#!/bin/sh\ntrue\nrepo-check pre-push || exit 1 ${MARK}\ntrue # after\n`;
    writeFileSync(hook, old);
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.match(r.out, /updated pre-push/);
    const line = now.split("\n")[1];
    assert.equal(
      readFileSync(hook, "utf8"),
      `#!/bin/sh\ntrue\n${line}\ntrue # after\n`,
    );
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
      // Without the folders that hold an installed repo-check.
      const path = (process.env.PATH ?? "")
        .split(delimiter)
        .filter((dir) => !existsSync(join(dir, "repo-check")))
        .join(delimiter);
      const extra = { HOME: home, PATH: path };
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
    const r = run(repo, hook, ["origin", "url"]);
    assert.match(r.err, /repo-check: passed/);
  });
  await t.test("a core.hooksPath repo is told what to do", () => {
    const repo = makeRepo({ check: PASS }, false);
    mustGit(repo, "config", "core.hooksPath", "githooks");
    const r = run(ROOT, "git-hooks-install", ["--checks", repo]);
    assert.match(r.out, /call repo-check <hook> from the hooks there/);
  });
});
