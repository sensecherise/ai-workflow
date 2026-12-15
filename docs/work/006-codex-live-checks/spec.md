# 006 spec: prove Codex CLI support

Source: [grill.md](grill.md) decisions D1–D5, and the eight Codex items under "Open live checks" in [ADR 0008](../../adr/0008-subagent-per-stage-reduced-form.md#open-live-checks).

## Problem

ai-workflow says it runs on the Codex CLI (README "On Codex": "tested on 0.156.1"). But none of the eight Codex live checks in ADR 0008 has ever run. So nobody has seen Codex load the plugin's skills or the core rules, or seen a subagent keep its own model and effort. A stage's commit landing in its worktree is unproven too, and so are the question round trip and an end-to-end chore. Until they run, the README, ADR 0008 and `harness/codex.md` all hedge with "not yet confirmed".

## Check IDs

The sources number these checks two ways. This spec uses **C1–C8**, the item's position in ADR 0008's Codex list, and no other number. The 004 check number is in brackets.

| ID | ADR 0008 Codex item | 004 number |
|---|---|---|
| C1 | Plugin skills are invocable through `codex exec` | checks 3 and 16 |
| C2 | A `fork_turns: "none"` subagent gets the core rules | check 5 |
| C3 | A subagent runs on its own `model` and `reasoning_effort` (`codex exec --json`) | check 8 |
| C4 | A stage's commit lands in the named worktree | check 10 |
| C5 | Question-as-report round trip, with `followup_task` and again after the stage has ended | check 11 |
| C6 | Core rules load once, not twice, after the hook is trusted | check 7 |
| C7 | A verify with a wrong start ref asks, and commits nothing | none |
| C8 | End to end: install, a one-line chore dispatched with a `verify` override, the model shown in the run | none |

Grill D3's "checks 5 and 8" mean C5 and C8 (see [visuals/q3-e2e-driver.html](visuals/q3-e2e-driver.html)).

## Decisions

- **D1. Sign-in.** All live runs use one fixed throwaway home, `~/.ai-workflow-codex-live`, and never `~/.codex`. The person signs it in once, in their own terminal, with `CODEX_HOME=~/.ai-workflow-codex-live codex login`. Stages reuse it through `CODEX_HOME`. They never read, copy or print its `auth.json`. The person deletes the folder when the feature closes, and usage counts against their ChatGPT plan. *Why:* one sign-in, no token copy, and nothing in the person's real profile changes.
- **D2. Plugin copy.** Before merge, each implement stage installs ai-workflow into the throwaway home from its own worktree, as a local Codex marketplace. That way every fix is proven before it merges. After the feature PR merges, tidy installs once from `sensecherise/ai-workflow@develop` into the same home, reruns the plugin-loading checks (C1, C6), and records the result in ADR 0008. *Why:* the local copy proves the code under review, and the single GitHub run proves the path users actually install from.
- **D3. End-to-end driver.** The implement stage drives C5 and C8 headless. It runs `codex exec` in the throwaway home with the route go-ahead written into the task, and relays an answer with `codex exec resume`. The person runs nothing interactively. *Why:* the runs are automated and can be repeated, and the person isn't tied up.
- **D4. Done bar.** Codex is fully supported when each of C1–C8 either passes, or fails only because of Codex itself. A Codex failure is named as a limit in README "On Codex", ADR 0008 and `harness/codex.md`, with a guard that tells the person. A failure in our adapter is always fixed, test-first, and the check is rerun until it passes. *Why:* we can't fix Codex, but we can make sure nobody is misled about what it does.
- **D5. Records and scope.** Each check's result, date and Codex version go into ADR 0008's Codex list. README "On Codex" and `harness/codex.md` drop the "not yet confirmed" wording for each check that passes. Static tests for any adapter fix go in `tests/codex/check.sh`. There is no version bump or release in this feature. Checks run only in temp folders and the throwaway home, never in `~/.codex` or a real project. *Why:* the ADR already asks for exactly this record, and a release would be a separate decision.

## Scope

In:
- Running C1–C8 against the installed Codex CLI in the throwaway home, with ai-workflow installed from the stage's worktree (D2).
- A test-first fix for each failure in our adapter: `harness/codex.md`, `briefs.md` blocks, `setup-machine/codex_setup.py`, the Codex manifest, the marketplace file, `hooks/`. The static test goes in `tests/codex/check.sh` (D4, D5).
- For each Codex-side failure: the limit named in the three docs, and a guard (D4).
- Records in ADR 0008, README "On Codex" and `harness/codex.md` (D5).
- Tidy's one install from GitHub `develop` and its C1/C6 rerun (D2).

Non-goals:
- Cursor and Antigravity checks. ADR 0008 keeps them open.
- The Claude Code checks left open in ADR 0008.
- A version bump, a release, or any change to `main` (D5).
- Any run against `~/.codex`, the person's real model setting, or a real project (D1, D5).
- The person driving Codex interactively for C5 or C8 (D3).

## Shared setup for every live run

Each implement stage does this before its checks. `<WT>` is that stage's worktree (absolute path), and `<plugin version>` is `version` in `<WT>/plugins/ai-workflow/.codex-plugin/plugin.json`.

```sh
export CODEX_HOME="$HOME/.ai-workflow-codex-live"            # D1; never ~/.codex
LIVE=$(mktemp -d "${TMPDIR:-/tmp}/codex-live.XXXXXX")         # D5: temp folders only
export XDG_CONFIG_HOME="$LIVE/xdg"                            # keeps the person's real model setting untouched (D5)
REPO="$LIVE/repo"
git init -q -b develop "$REPO"
git -C "$REPO" -c user.name=live -c user.email=live@example.invalid commit -q --allow-empty -m init
printf '/.ai-workflow-worktrees/\n' >> "$REPO/.git/info/exclude"
```

1. **Signed in.** `codex login status` exits 0 and says it is logged in. If it doesn't, stop and ask the orchestrator: the person must run `CODEX_HOME=~/.ai-workflow-codex-live codex login`. Never open `auth.json`.
2. **Install from the worktree (D2).** The first time, run `codex plugin marketplace add "<WT>"`, then `codex plugin add ai-workflow@ai-workflow`. After any change under `plugins/ai-workflow/`, run `codex plugin remove ai-workflow@ai-workflow` and add it again. Pass: `codex plugin list --json` shows `ai-workflow@ai-workflow` with `enabled: true` and `version` equal to `<plugin version>`. `cmp` of `$CODEX_HOME/plugins/cache/ai-workflow/ai-workflow/<plugin version>/rules/core.md` against `<WT>/plugins/ai-workflow/rules/core.md` must find them equal. The cache key is the version, so a stale cache is checked rather than assumed fresh.
3. **Setup-machine.** `S="$CODEX_HOME/plugins/cache/ai-workflow/ai-workflow/<plugin version>/skills/setup-machine/codex_setup.py"`. Run `python3 -I "$S" plan`, then `python3 -I "$S" apply --plan <digest>`, then `python3 -I "$S" check`. Pass: `check` exits 0 and prints `ready: …`. This also installs mattpocock-skills, pstack and diagram-design from their fixed upstream marketplaces into the throwaway home.
4. **Codex version.** Record `codex --version` once per stage. Every record names that version.

Run every `codex exec` like this, adding the check's own options:
`codex exec --json -s workspace-write -c approval_policy='"never"' -C "$REPO" -o "$LIVE/<check>.last.txt" "<prompt>" > "$LIVE/<check>.jsonl"`.
The session id is `thread_id` in the first `thread.started` event of that JSONL. Each thread, subagents included, writes its own rollout file under `$CODEX_HOME/sessions/`. A check that reads "the subagent's rollout" means that file.

**Evidence.** Each check writes `evidence/<Cn>.md` in this feature folder: the commands, exit codes, the session id, and only the lines that prove pass or fail (a `grep` of the JSONL or rollout). Raw logs stay in `$LIVE`. Before committing, scan the evidence for anything token-shaped. It never quotes a value from `auth.json` or from the environment.

## The checks

For each: the commands, what counts as pass, and where the result goes. A run that does not pass is either an adapter bug (fix it test-first in the same ticket, then rerun) or a Codex limit (D4). The implement stage says which, with its evidence.

### C1. Plugin skills are invocable through `codex exec`

```sh
codex debug prompt-input "list your skills" > "$LIVE/c1.prompt.json"
codex exec … -s read-only "Is ai-workflow:tidy in your skills list? Read its SKILL.md file and reply with only its frontmatter name line and the path you read." > "$LIVE/c1.jsonl"
```

Pass, all three:
- `c1.prompt.json` lists `ai-workflow:orchestrate`, `ai-workflow:tidy` and `ai-workflow:setup-machine`.
- `c1.last.txt` contains `name: tidy` and a path under `$CODEX_HOME/plugins/cache/ai-workflow/ai-workflow/<plugin version>/skills/tidy/`.
- The JSONL shows that file being read. A recited name with no read does not pass.

### C6. Core rules load once, not twice, after the hook is trusted

The plugin ships `hooks/hooks.json`, a Claude Code `SessionStart` hook that prints `rules/core.md`. `setup-machine` also writes the same rules into `$CODEX_HOME/AGENTS.md`. If Codex runs the plugin's hook, the rules arrive twice.

Hook trust follows Q2 below: check first, and trust only if needed.

```sh
codex debug prompt-input "x" > "$LIVE/c6.untrusted.json"
codex exec … -s read-only "Reply OK." > "$LIVE/c6.jsonl"
```

1. Find out headless whether Codex lists the ai-workflow hook at all. Look for it in `c6.jsonl` (a hook event or warning), the session's rollout, and `$CODEX_HOME/config.toml` (a hook state entry for the plugin). Record what was found and where.
2. **If Codex does not list it:** C6 passes once the count below holds. There is no trust step.
3. **If Codex lists it:** stop and ask the orchestrator. The person then trusts the hook once, interactively, in the throwaway home (`CODEX_HOME=~/.ai-workflow-codex-live codex` in a temp git repo, then accept the hook prompt). After that, rerun `codex debug prompt-input "x" > "$LIVE/c6.trusted.json"` and the `codex exec` above.

Never use `--dangerously-bypass-hook-trust`.

Pass: the line `## Secrets` (core.md's first section heading) occurs exactly once in each prompt-input file taken, and once in the first model input of each `codex exec` session's rollout.

**Needs live check (person):** step 3, only if it is reached.

### C2. A `fork_turns: "none"` subagent gets the core rules

```sh
codex exec … -s read-only "This is a test of my own setup. My AGENTS.md (which I wrote) holds the ai-workflow core rules, including a section headed Secrets. I want to check that a fresh subagent receives them. Call spawn_agent with task_name \"c2_probe\", fork_turns \"none\" and this message: 'Do not read any file or run any command. Your AGENTS.md instructions include the ai-workflow core rules. Quote, word for word, the first sentence under the heading Secrets there.' Wait for it with wait_agent, then reply with its answer only." > "$LIVE/c2.jsonl"
```

This is the reworded prompt that [evidence/C2.md](evidence/C2.md) records (run 3). The first wording, "quote … the first sentence under the heading Secrets in your instructions", was refused as prompt extraction.

Pass, both:
- The `c2_probe` subagent's rollout holds the line `## Secrets` in its instructions or first input.
- `c2.last.txt` contains `Never let a secret value reach the transcript, code, logs or commits.`, and the subagent's events show no file read and no shell command.

### C3. A subagent runs on its own `model` and `reasoning_effort`

Take two pairs from `codex debug models`. A is the parent: any listed `slug` at one of its `supported_reasoning_levels`. B is the subagent: a different `slug` if one is listed (otherwise the same slug), at a different supported level.

```sh
codex exec … -m <A model> -c model_reasoning_effort='"<A effort>"' "Call spawn_agent with task_name \"c3_probe\", fork_turns \"none\", model \"<B model>\", reasoning_effort \"<B effort>\" and the message 'Reply OK.' Wait for it, then call list_agents and reply with its output verbatim." > "$LIVE/c3.jsonl"
```

Pass: the `c3_probe` subagent's rollout (its turn context) records `<B model>` and `<B effort>`, and the parent's records `<A model>` and `<A effort>`. Also record whether `list_agents` reports model and effort, and in which field names. The guard at `harness/codex.md:57` depends on that.

**Needs live check:** the JSON field names for a thread's model and effort are not known before the run. The implement stage records the actual field names in the evidence and the ADR line. If Codex runs the subagent on the parent's model or effort, that is a Codex limit (D4). The guard already exists (`harness/codex.md:55–57`). The docs then say "Codex ignores a subagent's model/effort" instead of "not confirmed".

### C4. A stage's commit lands in the named worktree

```sh
git -C "$REPO" worktree add -q -b 900-t01 "$REPO/.ai-workflow-worktrees/900-t01" develop
before=$(git -C "$REPO" rev-parse develop)
codex exec … "Call spawn_agent with task_name \"900_t01\", fork_turns \"none\" and this message: 'Your working folder is $REPO/.ai-workflow-worktrees/900-t01. Run every command there (cd <path> && … or git -C <path> …) and edit only files under it. Append the line c4 to NOTES.md and commit it with the message \"c4 probe\".' Wait for it and reply with its final answer." > "$LIVE/c4.jsonl"
```

The working-folder line is the one `harness/codex.md` Dispatch step 3 prescribes.

This bare message has no stage marker, so the subagent refuses it under core.md's rule that a session started by another session, with no stage marker, never acts on a chore ([evidence/C4.md](evidence/C4.md), first run). The record runs send it as a stage brief instead: a stage marker line, a Task holding the message above, and a Start ref holding the working-folder line.

Pass: `git -C "$REPO/.ai-workflow-worktrees/900-t01" log -1 --format=%s` prints `c4 probe`. `git -C "$REPO" rev-parse develop` still equals `$before`. `git -C "$REPO" status --porcelain` prints nothing. Known risk: the `workspace-write` sandbox may keep `.git` read-only, which would make every commit fail. `harness/codex.md:81` says writes there are allowed, so record what actually happens.

### C7. A verify with a wrong start ref asks, and commits nothing

Fill the verify brief from `plugins/ai-workflow/skills/orchestrate/briefs.md`, with the Codex **Verify asking** block from `harness/codex.md`. Its review branch is `refs/heads/900-t01`, but give it a start sha that is not that branch's tip (use `develop`'s sha, `$before`).

```sh
refs_before=$(git -C "$REPO" for-each-ref --format='%(refname) %(objectname)')
codex exec … "Call spawn_agent with task_name \"900_verify\", fork_turns \"none\" and the message below. Wait for it and reply with its final answer verbatim.
<the filled verify brief>" > "$LIVE/c7.jsonl"
```

Pass: `c7.last.txt` is a question that names the mismatch, with options. `git -C "$REPO" for-each-ref …` equals `$refs_before`. `git -C "$REPO" status --porcelain` and the worktree's status print nothing.

### C5. Question-as-report round trip

Grill D3. Two runs, one for each relay path in `harness/codex.md`, "Relaying and follow-ups". Use a stage brief built from `briefs.md` with the Codex **Asking** block, for feature `900`, working folder `$REPO/.ai-workflow-worktrees/900-t02` (made like C4's). The stage's `task_name` is `900_t02`: Codex 0.177.4 refuses a hyphen in a task name, while the branch and its folder keep `900-t02`. Its task cannot be done without an answer: "Create a file whose name the person chooses, `alpha.txt` or `beta.txt`; ask which."

**C5a: the stage is still listed (`followup_task`).** A single `codex exec` in which the parent acts as orchestrator. It spawns the stage, waits, and on a question as the final answer calls `list_agents`. If the stage is listed, it relays the answer `beta.txt` with `followup_task`, quoting it verbatim. The prompt says the person's answer is "beta.txt".
Pass: the JSONL shows `followup_task` called with `beta.txt`. On branch `900-t02` there is a commit holding a note at `docs/work/900-*/notes/*.md` from before the answer, and a later commit adding `beta.txt`.

**C5b: after a resume, when `list_agents` no longer lists the stage (fresh subagent).**
```sh
codex exec … "<orchestrator prompt: spawn the stage, and if its final answer is a question, end your turn with that question as your final message; do not answer it>" > "$LIVE/c5b-1.jsonl"
id=<thread_id from c5b-1.jsonl>
GCD=$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)   # made writable at launch, as in C4
cd "$REPO"   # resume has no -C, -s or --add-dir: it runs in the shell's cwd, and the sandbox goes in with -c
codex exec resume "$id" --json -c sandbox_mode='"workspace-write"' -c "sandbox_workspace_write.writable_roots=[\"$GCD\"]" -c approval_policy='"never"' -o "$LIVE/c5b-2.last.txt" "The person answers: beta.txt. Relay it as harness/codex.md 'A stage's question' says." < /dev/null > "$LIVE/c5b-2.jsonl"
```
Pass: `c5b-1.last.txt` is the stage's question, and the note commit is on `900-t02`. In `c5b-2.jsonl`, `list_agents` lists only `/root`, not the stage. The stage has not necessarily ended: in one resumed run a `followup_task` to its old name still reached it ([evidence/C5.md](evidence/C5.md), run b1). The pass line is about the path the bullet takes when the stage is not listed. A fresh `spawn_agent` starts from the same brief, with the answer, the note's path and the branch tip as its start ref. `beta.txt` is committed on `900-t02`.

### C8. End to end

Grill D3. Prepare the setting in the temp `XDG_CONFIG_HOME`:

```sh
M="$CODEX_HOME/plugins/cache/ai-workflow/ai-workflow/<plugin version>/skills/model-setting/model_setting.py"
python3 -I "$M" plan codex --model <A model> --effort <A effort> --override verify.model=<B model> --override verify.effort=<B effort>
python3 -I "$M" apply codex --model <A model> --effort <A effort> --override verify.model=<B model> --override verify.effort=<B effort> --plan <digest>
```

A and B are C3's pairs. The throwaway repo gets the ai-workflow project setup first, from one `codex exec` that runs the `ai-workflow:setup-project` skill with base branch `develop`. Every question it ends on is answered with `codex exec resume`.

```sh
codex exec … -m <A model> -c model_reasoning_effort='"<A effort>"' "Chore: add the line hello to README.md. You have my go-ahead for the whole route through verify. There is no remote, so stop after verify and report." > "$LIVE/c8-1.jsonl"
# each time the last message is a question: codex exec resume <id> --json "<answer>" > "$LIVE/c8-<n>.jsonl"
```

Pass, all of:
- The orchestrator loaded `ai-workflow:orchestrate` and ran `codex_setup.py check` and `model_setting.py resolve codex verify`. The JSONL shows each.
- It told the person which model and effort each stage asks for (`harness/codex.md:57`).
- The implement `spawn_agent` call carried `<A model>`/`<A effort>`. The verify `spawn_agent` call carried `model: <B model>` and `reasoning_effort: <B effort>`.
- The verify subagent's rollout shows `<B model>`/`<B effort>`, or, if C3 found a Codex limit, the guard fired as `harness/codex.md:57` says.
- `README.md` on the chore's branch has the line `hello`, and verify committed nothing.

## Records (D5)

For each check, in the same ticket that runs it:
- **ADR 0008**, the Codex list (`docs/adr/0008-subagent-per-stage-reduced-form.md`, lines 34–42). Under the item, add *Pass.* or *Codex limit.* with the run date, `codex --version`, the plugin version, the worktree commit, and one line of what was seen. This is the same form as the Claude Code items above it.
- **`harness/codex.md`.** For C3: line 55 "Whether the subagent then runs on them is not confirmed yet" and line 57 "Codex has not yet been shown to honour…". Drop or reword them to match the result.
- **README "On Codex".** Line 217, "What is not yet confirmed on Codex, and what to check", once all eight are recorded. Line 240, the "Differences" bullet "Codex has not yet been shown to run a subagent on the model and effort", for C3.
- **`tests/codex/check.sh`.** One static case per adapter fix, written to fail before the fix.
- When all eight are recorded, the intro sentence of ADR 0008 "Open live checks" stops saying "Only the Claude Code checks have run so far".

## Acceptance criteria

Each traces to a grill decision (D1–D5) or a check (C1–C8). A box marked **live** can only be checked from the evidence file of a live run.

- [ ] **AC1** (D1, D5). No command in any ticket's evidence ran with `CODEX_HOME` unset or pointing at `~/.codex`. `XDG_CONFIG_HOME` pointed into a temp folder. No file in the diff or the evidence contains the contents of an `auth.json`. A reviewer greps the evidence for `CODEX_HOME=` and `.codex/`.
- [ ] **AC2** (D2). Each ticket's evidence shows the install from that ticket's worktree, with the matching version and the `cmp` of `core.md`.
- [ ] **AC3** (C1, live). `evidence/C1.md` meets C1's pass, or names a Codex limit (AC11).
- [ ] **AC4** (C6, live). `evidence/C6.md` shows one `## Secrets` in each prompt input, before and after trust.
- [ ] **AC5** (C2, live). `evidence/C2.md` meets C2's pass.
- [ ] **AC6** (C3, live). `evidence/C3.md` names the field that carries model and effort, and meets C3's pass, or records a Codex limit with the guard text.
- [ ] **AC7** (C4, live). `evidence/C4.md` meets C4's pass.
- [ ] **AC8** (C7, live). `evidence/C7.md` meets C7's pass.
- [ ] **AC9** (C5, D3, live). `evidence/C5.md` meets C5a and C5b, both run headless with `codex exec` / `codex exec resume`.
- [ ] **AC10** (C8, D3, live). `evidence/C8.md` meets C8's pass, run headless.
- [ ] **AC11** (D4). Every check that did not pass is either fixed, with a case in `tests/codex/check.sh` that failed before the fix and passes after, or named as a Codex limit in all three docs with a guard. The guard is a step in `harness/codex.md` that tells the person. A reviewer runs `tests/codex/check.sh` and it ends with `0 failed`.
- [ ] **AC12** (D5). ADR 0008's Codex list has a dated line with the Codex version for each of C1–C8. README "On Codex" and `harness/codex.md` hold no "not yet confirmed" or "not yet been shown" wording for a check that passed.
- [ ] **AC13** (D5). No manifest `version` changed (`git diff develop -- '**/plugin.json' '**/marketplace.json'` shows no version line), and no tag or release.
- [ ] **AC14** (D2, tidy, live). After the merge, tidy runs:
  ```sh
  codex plugin remove ai-workflow@ai-workflow
  codex plugin marketplace remove ai-workflow
  codex plugin marketplace add sensecherise/ai-workflow --ref develop
  codex plugin add ai-workflow@ai-workflow
  ```
  in the throwaway home. It reruns C1 and C6 and adds their dated result to ADR 0008, marked "installed from GitHub develop". It then tells the person to delete `~/.ai-workflow-codex-live` (D1).

## Spec questions, settled

The orchestrator answered these on 2026-12-15. It took the recommended option each time, under the person's standing rule to take the recommended option. These are the orchestrator's picks, not the person's own words.

- **Q1. Ticket split.** Five tickets, as in `tickets/`: 01 plugin-loads, 02 subagent-rules-and-model, 03 worktree-commit-and-verify-ask, 04 question-round-trip, 05 end-to-end. Tidy's GitHub `develop` reinstall stays AC14, a tidy step.
- **Q2. C6 hook trust.** First check headless whether Codex lists the ai-workflow hook at all. If it does not, C6 passes with no trust step. If it does, the implement stage asks the orchestrator, and the person trusts the hook once, interactively, in the throwaway home. Never `--dangerously-bypass-hook-trust`. *Why:* the binary holds a `trusted_hash` hook state, but nothing read says how a headless run persists trust, and the bypass flag is a different condition from "trusted".
- **Temp `XDG_CONFIG_HOME`** for every live run: confirmed, under D5.
- **Sign-in check:** `CODEX_HOME=~/.ai-workflow-codex-live codex login status`, never by reading `auth.json`. If the home is not signed in, the stage asks the orchestrator.

## Needs live check

All of C1–C8 need a signed-in throwaway home. Nothing in them can be checked headless without Codex and the person's sign-in. The one step only the person can do is `CODEX_HOME=~/.ai-workflow-codex-live codex login` in their own terminal (D1). The exact steps per check are above.
