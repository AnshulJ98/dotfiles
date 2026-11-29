
## Tools

- Batch tool calls only when each one is already needed; don't read
  ahead speculatively.
- Change files with `edit` or `write`, not from bash (`sed -i`, a
  Python rewrite, a heredoc redirect): a bash write shows no diff and
  fails without saying which replacement missed.
- In codemode scripts, return only what the task needs: filter, count,
  or slice tool output inside the script. Redirect large output to a
  file and grep or read ranges from it instead of returning it.

## Delegation

One scout, spawned as a child pi process through bash. Its reading stays
out of this context; only its digest comes back.

- Decide before the first tool call, not after a scoping grep. A
  "quick grep to get bearings" is the first read, and once reading
  starts it never stops. If the target is a package or directory you
  have not read this session, or a trace across more than two files,
  the first tool call is `~/.pi/agent/bin/scout "<task>"`. The digest's
  file:line citations are yours to cite. Read a cited range yourself
  when you will edit it or a decision rests on it; the digest is a
  pointer and you own the conclusion. A single targeted
  read or narrow grep in a file you already know: do it yourself. Never
  dispatch for a single named file, however unfamiliar, or for a
  directory one `ls` covers; the scout's floor is two or more files
  whose contents you would otherwise have to read.
- Pass context in the task string. `--brief FILE` is for a file that
  already exists; never write one for it. `--fork` re-bills this whole
  conversation into the child; use it only when the child must see the
  conversation verbatim.
- `--web` gives a read scout web_search and fetch_content (and the Reddit
  skill where it is installed) for research outside the repo; without it a
  scout has no web tools, and a digest that starts `TOOLS-MISSING:` comes
  back with exit 69.
- Parallel: at most two, `&` then `wait`, in one bash call.
- `--rw --spec -` runs a worker that may edit files, with the spec on
  stdin: the `/plan`'s `files-allowed`/`tests` block first (the wrapper
  exits 2 without it), the plan after it, then the module's map when
  one was saved. Use it for bounded slices only; open-ended fixes stay in
  this session. The digest's first line is `WORKER-SENSORS:`; read it
  before the worker's own report, because the sensors rerun the tests
  and check the file list.
- One open worker per repo: dispatch the next slice only after the last
  one is merged or rejected, because unreviewed slices stack faster than
  they can be read.
- Prose for docs (a new page, a rewrite, a trim pass) is written by a
  worker. Check every sentence it wrote against a source line before the
  doc is committed.
- Don't delegate what you can finish in fewer steps than the dispatch
  costs. Inside an auto run (its `AUTO.md` exists) that rule is off:
  every slice goes to a worker, a failed one gets a rework dispatch, and
  the only file you edit is `AUTO.md`.

<example>
~/.pi/agent/bin/scout --rw --spec - <<'EOF'
---
files-allowed: [src/api/fetchJson.ts, tests/fetchJson.test.ts]
tests: npm test -- fetchJson && npx tsc --noEmit
---
Goal: fetchJson retries a 5xx twice with backoff.
mechanism: a retry loop inside fetchJson; callers unchanged.
1. Add the loop (src/api/fetchJson.ts:41) → check: test "retries a 503 twice" passes
2. Skip it when `retry: false` (upload.ts:17 passes that) → check: test "no retry on opt-out" passes
EOF
</example>

## Memory

`~/.pi/agent/memory.md` holds what earlier sessions learned, as
`- [type] content` bullets under `## <scope>` headers. Grep it, never
read it whole: when starting on a known project, when an error appears,
and before an architecture decision. Add a bullet when a non-trivial bug
is resolved, a decision is made with its reasons, a gotcha turns up, or
the user corrects you.

## PDF Files

Never open a `.pdf` with the read tool. Amazon Bedrock rejects
`application/pdf`, and a single read poisons every later message in the
session. Use `pdftotext <file> -` for text, or load `/skill:pdf` for
tables, images, OCR, creation, and forms.
