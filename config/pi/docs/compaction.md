# Compaction

How a pi session shrinks its context, and what runs before and after. The pi version checked is 1.10.0, and pi-blackhole is 0.5.18.

## Who does what

| Piece | Where | Job |
|---|---|---|
| pi native auto-compaction | `settings.json` `compaction` | Fires at context window − `reserveTokens` (40k). On 1M-window models that is about 960k, so it is a last resort. `keepRecentTokens` is 16k. |
| pi-blackhole trigger | `pi-blackhole-config.json` | Checks on `turn_end` and `agent_end`. It compacts when the tokens since the last compaction reach `compactAfterTokens` (210000). With `midRunCompaction: "resume"` it compacts inline at the turn boundary and the run keeps going, without being aborted or resent. |
| pi-blackhole `session_before_compact` | npm package | Owns every compaction pi starts. It picks its own cut and writes the summary plus a memory projection. |
| pi-blackhole memory | npm package | Observer, reflector and dropper workers (Haiku 5.5, low) record observations as the session runs. The `recall` tool searches them. |
| `prime-reminder.ts` | `extensions/` | After every compaction it arms a one-shot reminder that is injected on the next turn (`before_agent_start`). After a `/compact` that aborted a running task, it sends a RESUME message 1.5 s later, but only if the session is idle by then. |
| `context-bar.ts` | `extensions/` | The footer: tokens used against blackhole's `compactAfterTokens`, read from its config when the session starts, plus cost and model. |
| `stream-watchdog.ts` | `extensions/` | Resumes a run whose model stream stalled. It doesn't depend on compaction. |
| `prompts/handoff.md`, `prompts/plan.md` | `prompts/` | Tell the agent to re-read its plan after a compaction. |

![components](compaction-map.svg)

## One compaction, step by step

![flow](compaction-flow.svg)

Verified in a throwaway session (12-16, `github-copilot/claude-haiku-5.5`, 1M window):

- The compaction entry had `tokensBefore: 210337` and `fromHook: true`.
- blackhole reported `74 source entries processed`.
- The run carried on to its last step, and the footer dropped to 72k.

## Why prime-reminder checks for idle

- pi's `compact()` hardcodes `reason: "manual"` on `session_compact` (`agent-session.js:2464`).
- blackhole relabels only the `_emit` stream, not the extension event (`inline-compaction.ts:868`).
- So a blackhole inline compaction looks the same as a `/compact` that aborted a task.
- Without the check, prime-reminder sent RESUME into the still-running task, and pi rejected it: `Agent is already processing`.
- `ctx.isIdle()` is false during any compaction, so the check runs when the 1.5 s timer fires, not in the handler.
- Known gap: if an inline-compacted run ends within those 1.5 s, RESUME still goes out. Its text tells the model to say it's ready and stop when nothing was in progress.

## Fragile spot

- blackhole's inline compaction patches pi internals (`AgentSession.abort`, `_disconnectFromAgent`, `_emit`) and checks their shape at load time.
- A pi update can disable it with `InlineCompactionUnavailableError`. What blackhole falls back to then is not verified.

## History

`extensions/compact-cap.ts` was the 210k trigger before blackhole. It aborted the run at `turn_end` and relied on prime-reminder to resume it. It was removed 12-16, once blackhole's trigger was shown to fire at 210k on its own.

## Diagrams

Sources are `compaction-flow.d2` and `compaction-map.d2`. Rebuild them with `d2 --theme 200 X.d2 X.svg`.
