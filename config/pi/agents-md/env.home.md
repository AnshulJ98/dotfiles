# Home Setup

Repos in `~/Dev` on the Mac:

- `dotfiles` (public): config and the pi harness; source of the global
  AGENTS.md. Its `install.sh` clones and links `agent-skills`
  and Anthropic's document skills. Work happens on
  `dev` on the Mac and merges to `master` with `--no-ff`; winpc pulls
  `master`.
- `agent-skills` (public): my skills, linked as `~/.agents/skills`. Tests:
  `./check.sh`, run by CI.
- `agent-eval` (private): the eval harness for the pi config, frozen.
- `kitty-workspaces` (public): legacy checkout of my kitty config with the
  zmx workspace layer (`zws`, `kmain`); not automatically cloned or linked
  by `install.sh`. Tests:
  `config/kitty/check.sh`, run by CI.
- `memory` (private): `memory.md`, linked from `~/.pi/agent/memory.md` and
  committed and pushed every 10 minutes by `memory-sync`. Memory never goes
  in dotfiles, which is public.
- `durable-agent` (private): the always-on agent service for winpc, with
  `browser/`.
- `scratchpad` (private): the base repo for throwaway work, in `spikes/`,
  `poc/` and `labs/` (`/learn` tutorials, one folder per lab). Its README
  has the rule for each kind and for when one graduates to its own repo.
- `kits` (private): interview prep in `prep/`, take-homes in
  `take-homes/`.
- `compendium` (private): where the work stands. `README.md` is the
  board, one row per stream, and the page GitHub shows; `STREAMS.md` has
  three lines per stream and links into `streams/`, one file per stream with
  its resume note and detail; open decisions and things not started are
  GitHub issues there, labelled `decision` and `future`; `LOG.md`
  has one dated line per finished thing, with a receipt; `HANDOFFS.md` has
  session ids for projects that moved folders; `system-map/` is the
  architecture review of the setup, its own site, with its source in
  `system-map/src`. Keep it terse and
  current: when a stream's state changes, a decision is made or a thing is
  finished, update it as part of that work.
- `projects/`: rubiks-cube, tdb, zmk-config-silakka54, FItWeBall,
  sdlc-kit (stale; dotfiles is the source of truth),
  vscodext, clock-app.
- `archive/`: old repos kept as they were, plus `pi-lab` and `sim`, the
  agent-eval fixtures. Don't edit them.

winpc (`ssh winpc`, Ubuntu in WSL2) has every repo above except
`agent-eval`, `projects/` and `archive/`; its services are systemd user
units.

Where work goes:

- New throwaway work starts in `scratchpad`: a question in `spikes/`, a
  proof of concept in `poc/`, a tutorial in `labs/`. A finished lab worth
  showing moves to the `labs` repo on GitHub, which has no local clone
  (don't create `~/Dev/labs`); a tool used on both machines
  or weekly gets its own repo. The steps are in the scratchpad README.
- Public repos (`dotfiles`, `agent-skills`, `kitty-workspaces`,
  `zmk-config-silakka54`) hold finished work only, under MIT.
- `dotfiles` links and installs. A tool of mine lives in its own repo, with
  a README, a licence, one test command and CI.
- Docs are Markdown, read as a site. A repo with `sites.txt` at its root
  (`scratchpad`, `compendium`, `kits`) keeps each built site as one HTML file
  beside its source. After changing Markdown there, run
  `~/.agents/skills/html-docs-microsite/scripts/sites.sh` from the repo
  root and commit the HTML with the source; `--check` names a stale file.

- Agent instructions live only at the global level: no `AGENTS.md` or
  `CLAUDE.md` in a repo, except a kit's own guard file.
- Deletions go through `trash`, never `rm`.
- Pi sessions in kitty panes are driven with the `kitty-orchestrate` skill.
