// Run: node --test 'config/pi/tests/*.test.ts'
import "./hermetic.ts";
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  type Digest,
  type DigestEntry,
  pickDigest,
} from "../lib/scout-digest.ts";

const user = (text: string): DigestEntry => ({
  type: "message",
  message: { role: "user", content: [{ type: "text", text }] },
});
const reply = (
  text: string,
  stopReason = "stop",
  errorMessage?: string,
): DigestEntry => ({
  type: "message",
  message: {
    role: "assistant",
    content: text ? [{ type: "text", text }] : [],
    stopReason,
    ...(errorMessage === undefined ? {} : { errorMessage }),
  },
});
// pi-web-access delivers fetched content after the answer (seen 12-06).
const webReady: DigestEntry = { type: "custom_message" };
const LONG = "the full answer ".repeat(10).trim();

const cases: {
  name: string;
  entries: DigestEntry[];
  worker: boolean;
  want: Digest;
}[] = [
  {
    name: "one answer",
    entries: [user("q"), reply("answer")],
    worker: false,
    want: { text: "answer", failed: false },
  },
  {
    name: "read scout: answer, custom message, short answer keeps both in order",
    entries: [user("q"), reply(LONG), webReady, reply("short follow-up")],
    worker: false,
    want: { text: `${LONG}\n\nshort follow-up`, failed: false },
  },
  {
    name: "worker: the same sequence returns the last only",
    entries: [user("q"), reply(LONG), webReady, reply("short follow-up")],
    worker: true,
    want: { text: "short follow-up", failed: false },
  },
  {
    name: "a user message between two answers drops the earlier one",
    entries: [user("q"), reply("first"), user("again"), reply("second")],
    worker: false,
    want: { text: "second", failed: false },
  },
  {
    name: "tool-use turns between answers are not part of the digest",
    entries: [user("q"), reply("looking", "toolUse"), reply("found it")],
    worker: false,
    want: { text: "found it", failed: false },
  },
  {
    name: "a last turn that errored with no text returns its error message",
    entries: [user("q"), reply("", "error", "model error 404")],
    worker: false,
    want: { text: "model error 404", failed: true },
  },
  {
    name: "an error after an answer still fails, with the error message",
    entries: [user("q"), reply("answer"), webReady, reply("", "error", "boom")],
    worker: false,
    want: { text: "boom", failed: true },
  },
  {
    name: "an aborted turn with no error message names the stop reason",
    entries: [user("q"), reply("", "aborted")],
    worker: true,
    want: { text: "pi stopped: aborted", failed: true },
  },
  {
    name: "an errored turn with text returns the text",
    entries: [user("q"), reply("partial", "error", "boom")],
    worker: false,
    want: { text: "partial", failed: true },
  },
  {
    name: "no reply at all",
    entries: [user("q")],
    worker: false,
    want: { text: "pi stopped: no reply", failed: true },
  },
];

for (const c of cases)
  test(`pickDigest: ${c.name}`, () => {
    assert.deepEqual(pickDigest(c.entries, c.worker), c.want);
  });
