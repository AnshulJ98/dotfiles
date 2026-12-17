/**
 * Compaction UX: post-compaction instruction reminder + manual-compact resume.
 *
 * Two behaviors, both timed to the moment instructions/tasks actually break:
 *
 * 1. A manual /compact that ABORTS a running task gets an auto-resume (pi never
 *    retries the run itself: AgentSession.compact() disconnects + aborts).
 *    One queued continuation message resumes the task. pi-blackhole's inline
 *    compaction at 210k is labelled "manual" too but leaves the run open, so
 *    it gets no resume.
 *
 * 2. Every compaction (blackhole, native threshold, overflow, manual) arms a
 *    one-shot reminder injected on the NEXT turn: rebuild the task from the
 *    summary (target, left, next, waiting), show `left:` and `next:`, then a
 *    brief pointer back to the rules, not a re-injection of them.
 *    Sessions that never compact never pay a token.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { ownRun } from "./auto-run.ts";

const REMINDER =
  "Post-compaction: the summary above stands in for the conversation, so rebuild the task before acting.\n" +
  "- target: the outcome I asked for. My latest message wins over the summary.\n" +
  '- left: what is still open. A "done" in the summary is reported, not checked; check it against the files or git before you build on it.\n' +
  "- next: the one action you take now.\n" +
  "- waiting: anything that needs my decision.\n" +
  'If the summary lost a goal, a check or a decision, say "lost in compaction"; do not guess.\n' +
  "Before your first tool call, write two lines, `left:` and `next:`, then carry on. " +
  "Your instructions still bind: lead with the answer, keep every change inside the " +
  "request, take the first option in Before Writing Code that holds, and delegate " +
  "per the dispatch rule.";

/** The pointer back to an auto run's runbook; it sits in the run's worktree, which is rarely the session's checkout. */
function autoRunPointer(sessionId: string): string {
  try {
    const run = ownRun(process.cwd(), sessionId);
    return run
      ? ` You are orchestrating an auto run: re-read ${run}/AUTO.md before anything else.`
      : "";
  } catch {
    return ""; // the reminder still goes out
  }
}

const RESUME =
  "A task was likely in progress when this compaction interrupted the run: resume it " +
  "from where it left off using the compaction summary above. If nothing was actually " +
  "in progress, say you are ready and stop. Do not ask interactive questions " +
  "(ask_user) to resume — if input is genuinely required, state what is needed and stop.";

export default function primeReminder(pi: ExtensionAPI) {
  if (process.env.PI_PRIME_REMINDER_DEBUG === "1") {
    pi.on("session_start", async (_event, ctx) => {
      ctx.ui.notify("prime-reminder: loaded, handlers registered", "info");
    });
  }

  let pending = false;
  let resumeScheduled = false; // dedup: one resume per compaction cycle

  pi.on("session_compact", async (event, ctx) => {
    if (process.env.PI_PRIME_REMINDER_DEBUG === "1") {
      ctx.ui.notify(
        `prime-reminder: session_compact reason=${event.reason} willRetry=${String(event.willRetry)}`,
        "info",
      );
    }
    // Always arm the passive reminder — whichever turn comes next (auto-resume
    // or the user's manual re-prompt) gets the pointer injected. Fail-open.
    pending = true;
    // Resume when a manual /compact aborted a RUNNING task. Sends from
    // inside THIS handler race the compaction's agent-disconnect window
    // (session_compact is emitted before reconnect) and get eaten; deferring
    // 1500ms clears both that window and the aborted run's unwind. The send
    // itself is guarded — an uncaught throw inside setTimeout kills the pi
    // process (learned 2026-07-23). Fail-open: if the send is still lost,
    // the armed reminder above injects on the user's next prompt.
    const manualInterrupt = event.reason === "manual" && !event.willRetry;
    if (manualInterrupt && !resumeScheduled) {
      resumeScheduled = true; // dedup: one resume per compaction cycle
      // Debug notifies must never throw: ctx.ui's getter asserts the runtime
      // is still active and throws stale-ctx after a session switch/reload —
      // uncaught inside a timer, that kills pi.
      const debugNotify = (msg: string, type: "info" | "warning") => {
        if (process.env.PI_PRIME_REMINDER_DEBUG !== "1") return;
        try {
          ctx.ui.notify(msg, type);
        } catch {
          // stale ctx — drop the notify
        }
      };
      debugNotify("prime-reminder: scheduling RESUME send", "info");
      setTimeout(() => {
        resumeScheduled = false;
        try {
          // pi-blackhole's inline compaction also reaches here as "manual"
          // (AgentSession.compact() hardcodes it, agent-session.js:2464 in pi
          // 1.10.0), but its run never stopped: a send now is rejected with
          // "Agent is already processing". isIdle() is false during any
          // compaction, so it can only tell the two apart after it ends.
          if (!ctx.isIdle()) {
            debugNotify("prime-reminder: run still open, no RESUME", "info");
            return;
          }
          // pi.sendUserMessage, NOT ctx.sendUserMessage: 0.81.x exposes the
          // send on the ExtensionAPI object; the events ctx lacks it (calling
          // it there throws "not a function" — the silent resume failure).
          pi.sendUserMessage(RESUME);
          debugNotify(
            "prime-reminder: RESUME sendUserMessage returned",
            "info",
          );
        } catch (e) {
          // reminder remains armed; never crash the harness from a timer
          debugNotify(
            `prime-reminder: RESUME send threw: ${e instanceof Error ? e.message : String(e)}`,
            "warning",
          );
        }
      }, 1500);
    }
  });

  pi.on("before_agent_start", async (_event, ctx) => {
    if (!pending) return;
    pending = false;
    return {
      message: {
        customType: "prime-reminder",
        content: REMINDER + autoRunPointer(ctx.sessionManager.getSessionId()),
        display: true,
      },
    };
  });
}
