// Run: node --test 'config/pi/tests/*.test.ts'
import "./hermetic.ts";
import assert from "node:assert/strict";
import { mock, test } from "node:test";
import primeReminder from "../extensions/prime-reminder.ts";

type Handler = (event: unknown, ctx: unknown) => Promise<unknown>;

/** Runs one compaction through prime-reminder; returns the messages it sent once its 1.5 s timer fired. */
async function resumesAfter(
  event: { reason: string; willRetry: boolean },
  idleAtSend: boolean,
): Promise<number> {
  const handlers: Record<string, Handler> = {};
  let sent = 0;
  primeReminder({
    on: (name: string, handler: Handler) => (handlers[name] = handler),
    sendUserMessage: () => (sent += 1),
  } as never);
  mock.timers.enable({ apis: ["setTimeout"] });
  try {
    await handlers.session_compact(event, {
      isIdle: () => idleAtSend,
      ui: { notify: () => undefined },
    });
    mock.timers.tick(1500);
  } finally {
    mock.timers.reset();
  }
  return sent;
}

for (const [name, event, idleAtSend, want] of [
  [
    "/compact that aborted a run: resume",
    { reason: "manual", willRetry: false },
    true,
    1,
  ],
  [
    "blackhole inline compaction (labelled manual, run still open): no resume",
    { reason: "manual", willRetry: false },
    false,
    0,
  ],
  [
    "threshold compaction: no resume",
    { reason: "threshold", willRetry: false },
    true,
    0,
  ],
  [
    "overflow that pi retries itself: no resume",
    { reason: "overflow", willRetry: true },
    true,
    0,
  ],
] as const) {
  test(`prime-reminder: ${name}`, async () => {
    assert.equal(await resumesAfter({ ...event }, idleAtSend), want);
  });
}
