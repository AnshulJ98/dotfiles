# Home Setup

Repos in `~/Dev` on the Mac (layout since 11-27):

- `dotfiles` (public): config and the pi harness; source of the global
  AGENTS.md. Its `install.sh` clones and links `agent-skills`.
- `agent-skills` (public): my skills, linked as `~/.agents/skills`.
- `agent-eval` (private): the eval harness for the pi config, frozen.
- `kitty-workspaces` (public): my kitty config with the zmx workspace
  layer (`zws`, `kmain`), linked as `~/.config/kitty`.
- `memory` (private): `memory.md`, linked from `~/.pi/agent/memory.md` and
  committed and pushed every 10 minutes by `memory-sync`. Memory never goes
  in dotfiles, which is public.
- `durable-agent` (public): the always-on agent service for winpc, with
  `browser/`.
- `labs` (public): finished `/learn` tutorials, one folder per lab.
- `scratchpad` (private): the base repo for throwaway work, in `spikes/`,
  `poc/` and `labs/` (labs in progress). Its README has the rule for each
  kind and for when one graduates to its own repo.
- `kits` (private): interview prep in `prep/`, take-homes in
  `take-homes/`.
- `compendium` (private): `STREAMS.md` (each stream and its state) and
  `LOG.md` (one dated line per finished thing, with a receipt). Keep it
  terse; add to it when I ask.
- `projects/`: rubiks-cube, tdb, zmk-config-silakka54, FItWeBall,
  sdlc-kit (stale; dotfiles is the source of truth),
  vscodext, clock-app.
- `archive/`: old repos kept as they were, plus `pi-lab` and `sim`, the
  agent-eval fixtures. Don't edit them.

winpc (`ssh winpc`, Ubuntu in WSL2) has every repo above except
`agent-eval`, `projects/` and `archive/`; its services are systemd user
units.

- Agent instructions live only at the global level: no `AGENTS.md` or
  `CLAUDE.md` in a repo, except a kit's own guard file.
- Deletions go through `trash`, never `rm`.
- Pi sessions in kitty panes are driven with the `kitty-orchestrate` skill.
