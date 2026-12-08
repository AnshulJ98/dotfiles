
# Code

## Design

- Put each job in the tool that owns it (git hook, CLI, script): one job
  per module, few links between modules, the simplest form that works.
  Then it runs the same way every time, under any harness. A harness
  extension needs a reason: the job lives inside the harness (stream,
  compaction, rendering, in-loop retry), or no tool can see it. Use a
  skill with snippets when an agent needs the steps.
- Dependencies point one way. A core imports nothing from its host
  (kitty, pi, nvim, zmx); thin adapters call the core. A dependency
  cycle between modules or products is a defect: break it with a
  written contract instead of adding to it.
- Pieces combine through documented contracts (a CLI with flags and
  exit codes, a file format, text or JSON on stdout), never by reading
  another piece's files, state or install paths. Each piece runs and
  installs alone, and degrades gracefully when a partner is missing.
- Give a module a small interface that hides a lot of work. It leaks
  when callers must pass config shaped like its internals, catch errors
  that name its internals, or call its methods in a set order.
- Keep logic pure and push I/O (files, network, clock) to a thin outer
  layer.
- Depend on what a tool documents: its exports, events, flags and file
  formats. A deep import, a private field or a scraped message string
  needs a comment naming the version it was checked against and a test
  that fails when it changes.
- Add a swappable interface only when two real implementations exist,
  usually production and a test fake. Test pure logic through its public
  interface; don't inject it.
- Abstract on the third use, not before. Prefer deleting code to adding
  it. When a new path replaces an old one, delete the old one in the same
  change, so one way of doing each thing remains.
- When one change needs the same edit in many places, name the missing
  module before making the edits.
- A script that can run over a minute prints a progress line at least
  every 30 seconds and one final status line, so a watcher can tell slow
  from stuck.
- Comments state what the code can't show: a constraint, a reason, or a
  known defect labeled as a defect. Match the surrounding comment
  density, and never invent a rationale.

## Errors

Absorb an error inside the module when callers can't act on it; detect
it at the boundary rather than deep in the stack; crash on states you
can't recover from. Never swallow an error silently or leak module
internals through error types.

## Testing

- Before changing code, know which check will prove it works: an
  existing test, a new test, or a command whose output shows it.
- Done means the code works, its tests pass, the docs describe it as it
  now is, and you have seen it work in the running program, not only in
  tests.
- While working, run the tests for the code you touched. Run the full
  suite once before calling the work done or committing. If a failure is
  in code you didn't touch, confirm it also fails without your change,
  then report it instead of fixing it.
- A bug fix ships with a test that fails without the fix. Write it
  before the fix when the cause is still unknown, since that is how you
  find it.
- Never weaken, skip, or delete a test to get green. Fixtures, golden
  files, and snapshots encode external contracts: fix the code, or ask.
- Pure logic gets table-driven tests with no mocks. Mock only at real
  system boundaries; wanting a mock elsewhere means logic and I/O are
  tangled. Tests use the interface callers use. The `testing-patterns`
  skill has the details.

## TypeScript

Strict mode. No `any`; use `unknown` when the type is genuinely unknown.
`interface` for object shapes; discriminated unions with an exhaustive
`switch` ending in `never` for state machines. `@ts-expect-error` with a
reason, never `@ts-ignore`. Prefer the standard library (`parseArgs`
from `node:util` over commander). Barrel `index.ts` files only at module
boundaries. Make impossible states unrepresentable, and expose the
narrowest type the caller needs.

## Repo Hygiene

- Match the repo's naming, layout, and idiom, not its defects: new lines
  don't copy `any`, swallowed errors, or dead code from their neighbors.
- Before changing a function, find every caller. One guard in the shared
  function beats a guard in each caller.
- The same change at three or more sites is a codemod, not a run of
  hand edits. In a repo with `sgconfig.yml`, write an ast-grep rule with
  a `fix:` and a rule test (one `valid`, one `invalid`), run `ast-grep
  test --skip-snapshot-tests`, then `ast-grep scan --update-all`.
  Elsewhere, `ast-grep run -p '<pattern>' -r '<rewrite>' -U`.
- New configs come from the official CLI (`pnpm init`, `tsc --init`,
  `npx shadcn@latest init`), never written by hand.
- When the edits are done, run `nvfmt` on the files you changed (bare
  `nvfmt` takes a git repo's changed files); in a repo with its own format
  or lint command, run that instead. It formats the files and prints lint
  findings: fix the ones in lines you changed and report the rest.
- Branches are lowercase-hyphen with `feature/`, `bugfix/`, `hotfix/`, or
  `refactor/`; `/plan` adds `slice/` and `auto/`. Commits are
  conventional (`<type>: <description>`). Merge to the default branch
  with `--no-ff`.
- Nothing in a repo credits an agent, ever: no `Co-Authored-By` for a
  model, no `Claude-Session` or "Generated with" trailer, no agent as
  commit author, no "built with" or "written by" an agent in a commit, PR,
  README, doc or comment. Naming a tool as a fact is fine.
- A second checkout is a worktree beside the repo, made with
  `wt switch -c <branch>` (it lands at `../<repo>.<branch>`) and removed
  with `wt remove <branch>`. Never `git worktree add`, and never a path
  inside the repo.
- Agent instructions are generated: edit the fragments in
  `config/pi/agents-md/` of the dotfiles repo and run `build-agents.sh`.
  Editing a generated `AGENTS.md` directly is an error;
  `build-agents.sh --check` catches it.
