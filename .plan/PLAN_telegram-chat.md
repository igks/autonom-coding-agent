# Plan: chat with any agent from Telegram

Created: 2026-12-29
Baseline: commit b5fff46
Issue list: none
Replaces: none

Run with the `execute-plan` skill: `execute .plan/PLAN_telegram-chat.md`. One task of at most 30 files per run; the owner tests and approves it, then the next task starts.

---

## 0. How to execute this plan

### 0.1 Before you start
- Read this plan, `README.md` ("Plan from Telegram", "Changing the kit") and the files the task names.
- Read `tests/helpers.sh` before writing a test. It copies `tools/agent-*` and `tools/*.py` to a temporary folder and replaces `gh`, `kilo` and `claude` with stand-ins.
- Read the pages of the Agent Client Protocol (ACP) that the task needs: <https://agentclientprotocol.com/protocol/initialization>, `/session-setup`, `/prompt-turn`, `/tool-calls` and `/session-config-options`. If a page and this plan disagree, follow the page and say so in Notes.
- This repo may be the installed kit itself: the cron job and the bot can run from this folder while a task's branch is checked out. See Guardrails.

### 0.2 Status legend
Tasks: `[ ]` to do, `[~]` in progress, `[x]` done, `[!]` blocked, `[-]` skipped
Phases: NOT STARTED, IN PROGRESS, DONE

### 0.3 Working rules
- One task per run, with at most 30 files. The owner approves each task before the next one starts.
- Write the test first and see it fail. Every new behaviour also has a test for the refused case.

### 0.4 Phase gate
```bash
tests/run.sh
for f in tools/*.sh tools/agent-* tests/*.sh; do bash -n "$f" || exit 1; done
for f in tools/*.py tests/*.py; do python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$f" || exit 1; done
if command -v shellcheck > /dev/null; then shellcheck -x -P tools:tests tools/*.sh tools/agent-* tests/*.sh; fi
```

### 0.5 Self-review checklist
- [ ] Only files the task needs were changed.
- [ ] New behaviour has tests, also for the refused case.
- [ ] Without the new settings, the loop, planning and the bot behave as before.
- [ ] No test starts a real agent, calls a model, GitHub or Telegram.
- [ ] The Telegram token can't reach the agent through its environment, arguments, log or saved chat.
- [ ] Every path that is not a clear approval by the owner refuses the action.
- [ ] No secrets, personal paths or names in code, logs or commits: this repo is public.

### 0.6 Project rules
- Base branch: `main`
- Services the gate needs: none
- Extra checks: none
- Read-only files: `skills/`, `tools/config.local.sh`, `tools/repos.txt`, `tools/state/`, `tools/logs/`
- Generated files: none
- Skill install commands: none
- Allowed interface changes: new command `agent-chat` (D-2); new settings `CHAT_*` in `tools/config.sh` (D-3, D-7); new bot commands `/chat`, `/sessions`, `/end` and `/model`, and `/cancel` also for chats (D-4)

## 1. Goal and scope
**Goal:** Work back and forth with a coding agent from Telegram, in one session that is remembered for days, with any agent that speaks ACP and any model that agent offers.

How it works: each message starts the agent, opens the saved session by its ID, sends the message and ends the agent after the answer. Nothing runs while the owner is away. Only an approval request keeps the agent running, for a limited time.

```
Telegram <-> telegram-bot.py <-> agent-chat (one process per message) <-> agent over ACP (stdin/stdout)
                                      |
                                      state/chats/<id>/   agent, repo, session ID, title, transcript
```

**Out of scope:**
- Changing how plans are written or how the loop builds them.
- Several chats working at the same time, group chats and other users.
- Voice, photos and files.
- Moving one session between agents.
- Any agent without ACP.

## 2. Status board
| # | Phase | Status | Depends on | Exit gate |
|---|-------|--------|------------|-----------|
| 1 | A resumable chat from the command line | NOT STARTED | none | gate green; a second message continues the first session |
| 2 | Approvals, stopping and protection of the repo | NOT STARTED | 1 | gate green; nothing runs without approval, and the loop leaves an open chat alone |
| 3 | Chat from Telegram | NOT STARTED | 2 | gate green; a chat with approvals works from start to end in the bot tests |
| 4 | More agents and the guide | NOT STARTED | 3 | gate green; the README covers setup, use and risks |

## 3. Decision log
| ID | Decision | Default | Status |
|----|----------|---------|--------|
| D-1 | How to talk to agents | ACP version 1 over stdin and stdout, with a small client in Python's standard library. A new agent then needs a start command, not new code | OPEN |
| D-2 | Where the code lives | New files `tools/agent-chat`, `tools/chat.py` and `tools/acp.py`. Shared scripts change only where a task names them | OPEN |
| D-3 | Agents that can chat | `CHAT_AGENTS` in `config.local.sh`, e.g. `(kilo opencode claude)`. Empty by default, so chat is off until the owner turns it on. The first one is used when `/chat` names none | OPEN |
| D-4 | Bot commands | `/chat <repo> [agent] <message>` starts a chat, `/sessions` reopens one, `/end` closes it, `/model` changes the model, `/cancel` stops the current answer but keeps the chat | OPEN |
| D-5 | Conversations open at a time | One, planning or chat. Text without a command goes to the open one | OPEN |
| D-6 | How long a chat is kept | No expiry in the kit. The agent may delete its own sessions; then the chat continues in a new session that gets the saved transcript, and the owner is told | OPEN |
| D-7 | Time limits | `CHAT_TIMEOUT="60m"` for one answer, without the time spent waiting for the owner. `CHAT_APPROVAL_TIMEOUT="30m"` for an approval, then it is refused and the chat stays open | OPEN |
| D-8 | Approvals | Editing files, running commands and web access ask first. Reading inside the repo does not. Buttons offer only "Allow once" and "Refuse", also if the agent offers "always" | OPEN |
| D-9 | Repos that can be used | The same as for `/plan`: in `PROJECTS_ROOT` and without unfinished work of the loop. While a chat is open, planning, registering and the loop leave the repo alone | OPEN |
| D-10 | Branches and commits | The kit does not switch branches or commit. The agent does so only if the owner asks. `/end` lists the uncommitted files | OPEN |

---

## 4. Phase 1 — A resumable chat from the command line

- [ ] **P1-1 — Check that an agent can chat with `agent-chat --check`**
  - Do: add `tools/acp.py`, an ACP client: JSON-RPC 2.0 with one JSON object per line, requests with a time limit, notifications, requests from the agent, and an error text for a closed pipe, invalid JSON, an unknown method (`-32601`) or another protocol version. Announce no file or terminal capabilities, so the agent uses its own tools.
  - Do: add `tools/chat.py` and the wrapper `tools/agent-chat`, which sources `lib.sh` like `agent-bot` does. Built-in start commands: `kilo acp` and `opencode acp`. `agent-chat --check` starts each agent in `CHAT_AGENTS`, sends only `initialize`, and prints for each whether it works and can resume (`sessionCapabilities.resume` or `loadSession`). It creates no session and calls no model.
  - Do: python runs with `-I`, which leaves out the script's folder, so add the folder of the kit to `sys.path` explicitly, and set `sys.dont_write_bytecode` before importing `acp`.
  - Do: start the agent in its own process group, without `TELEGRAM_*` and `BOT_*` variables, and always end the whole group.
  - Do: add `CHAT_AGENTS=()` to `tools/config.sh` and, as a comment, to `tools/config.local.example.sh`.
  - Files: about 7; `tools/acp.py`, `tools/chat.py`, `tools/agent-chat`, `tools/config.sh`, `tools/config.local.example.sh`, `tests/fake-acp.py`, `tests/test-chat-agent.sh`
  - Ref: `tools/agent-bot` for the wrapper, `tests/fake-telegram.py` for the stand-in
  - Test: set `CHAT_AGENTS=(kilo)` in `config.local.sh` and run `agent-chat --check`; expect a line that Kilo works and can resume. Remove the setting; expect that chat is off
  - Verify: `tests/test-chat-agent.sh` covers a good agent, a missing command, an agent that exits, hangs, writes text that is not JSON, or has another protocol version, and that the token is not in the agent's environment

- [ ] **P1-2 — Start a chat with `agent-chat start <repo> [agent]`**
  - Do: read the message from stdin with the limit of `read_owner_text`. Find the repo with the same rules as `find_repo` in `tools/agent-plan`; move `valid_repo` and `find_repo` to `lib.sh` only if that changes no behaviour. Hold the repo's lock (`lock_repo`) during the turn.
  - Do: `initialize`, `session/new` with the repo's absolute path, then `session/prompt`. Collect the text of `agent_message_chunk` and print it. Explain every `stopReason` other than `end_turn`.
  - Do: save `state/chats/<id>/` (mode 0700, files 0600) with agent, repo, dir, session, title (start of the first message), status `OPEN`, updated, and a transcript of the last 30,000 characters. Write each file to a temporary name first, then rename it.
  - Do: refuse every `session/request_permission` with the agent's `reject_once` option, or with outcome `cancelled` if there is none. Phase 2 adds approvals.
  - Do: per agent, set permissions to ask for editing, commands and web access, and to deny reading `.env` files. For Kilo use `KILO_CONFIG_CONTENT`, as `ask_planner` does. Read the documentation of the installed version for the exact names; don't assume that asking is the default.
  - Files: about 7; `tools/chat.py`, `tools/agent-chat`, `tools/lib.sh`, `tools/agent-plan`, `tests/fake-acp.py`, `tests/helpers.sh`, `tests/test-chat-agent.sh`
  - Ref: `ask_planner`, `find_repo` and `read_owner_text` in `tools/agent-plan`
  - Test: `echo "What does this project do?" | agent-chat start <repo>`; expect an answer and a chat ID. Ask it to create a file; expect a refusal and no file. This uses your model
  - Verify: tests cover the answer, the saved files and their modes, an unknown repo, an agent not in `CHAT_AGENTS`, an empty message, a second open chat, a refused permission, and a lock that is taken

- [ ] **P1-3 — Continue a chat with `agent-chat say`, also days later**
  - Do: continue the open chat. Use `session/resume` if the agent has it, otherwise `session/load`, and ignore the old messages that `session/load` sends before its answer. Print only the new answer.
  - Do: if the session is gone or can't be opened, start a new one with the transcript as earlier conversation, save the new ID and say so (D-6). A failure to start or log in to the agent is not a lost session: report it and keep the ID.
  - Do: add `CHAT_TIMEOUT` (D-7). After the limit, stop the agent and keep the chat.
  - Do: add `agent-chat list`, `agent-chat open <id>` and `agent-chat end`, which sets the status to `CLOSED` and lists uncommitted files (D-10). `end` deletes nothing.
  - Files: about 6; `tools/chat.py`, `tools/agent-chat`, `tools/config.sh`, `tools/config.local.example.sh`, `tests/fake-acp.py`, `tests/test-chat-agent.sh`
  - Test: start a chat with "Remember the number 42", then `echo "Which number?" | agent-chat say`; expect 42. Try it again after a restart of the computer, or a day later
  - Verify: tests cover resume, load without repeated messages, a lost session, a login error that keeps the ID, the time limit, and closing and reopening

**Exit:** the gate is green, a second message continues the same session, and every request for permission is refused.

## 5. Phase 2 — Approvals, stopping and protection of the repo

- [ ] **P2-1 — Answer approval requests with `agent-chat --events`**
  - Do: add `--events` to `start` and `say` for the bot. Input and output are then one JSON object per line. Events: `text`, `tool` (title, kind, status), `permission` (random ID, title, kind, details) and `done` (result). Input: the message first, then `{"permission": "<id>", "allow": true|false}`.
  - Do: show what would run: the full command, or the files and changes. If it is too long for one Telegram message, say in the event that it is cut.
  - Do: allow only with the agent's `allow_once` option, looked up by kind. If the agent offers none, refuse. Refuse after `CHAT_APPROVAL_TIMEOUT` (D-7), when stdin closes, and for an unknown or used ID. Stop the clock of `CHAT_TIMEOUT` while waiting.
  - Do: without `--events`, keep refusing.
  - Files: about 6; `tools/chat.py`, `tools/acp.py`, `tools/config.sh`, `tools/config.local.example.sh`, `tests/fake-acp.py`, `tests/test-chat-approval.sh`
  - Test: automated tests only
  - Verify: `tests/test-chat-approval.sh` covers allow, refuse, two requests in one turn, timeout, closed stdin, a wrong ID, a second answer to the same ID, only "always" offered, and cut details

- [ ] **P2-2 — Stop an answer with `agent-chat cancel`**
  - Do: record the turn's process. `cancel` checks that the process is really an `agent-chat` turn before it signals it. The turn sends `session/cancel`, answers open permission requests with `cancelled`, waits up to 10 seconds for the agent, then ends the process group.
  - Do: keep the chat and the session ID. A turn that was killed leaves no lock and does not stop the next message.
  - Files: about 4; `tools/chat.py`, `tools/agent-chat`, `tests/fake-acp.py`, `tests/test-chat-approval.sh`
  - Ref: `cancel` in `tools/agent-plan`
  - Test: ask for a long answer in one terminal, run `agent-chat cancel` in another; expect that it stops, and that `agent-chat say` still works
  - Verify: tests cover cancel during an answer and during an approval, an agent that ignores cancel, a reused process ID, no running turn, and that no process is left

- [ ] **P2-3 — Keep planning and the loop away from an open chat**
  - Do: add one function in `lib.sh` that tells if a chat is open for a repo. Use it in `process_repo` (skip the repo), in `require_idle` and `list_repos` in `tools/agent-plan` (state `CHAT`), and in `agent-register` (refuse to register).
  - Do: `agent-chat start` and `open` refuse a repo with a plan or unfinished work, and a planning chat that is open anywhere. Planning refuses to start while a chat is open anywhere (D-5). Both take the same `.chat` lock, so two commands at the same moment can't both start.
  - Do: show the open chat in `agent-status`.
  - Files: about 9; `tools/lib.sh`, `tools/agent-plan`, `tools/agent-register`, `tools/agent-status`, `tools/chat.py`, `tools/agent-chat`, `tests/test-chat-approval.sh`, `tests/test-loop.sh`, `tests/test-register.sh`
  - Test: open a chat, then run `agent-status`; expect the chat. Try `agent-register` for that repo; expect a refusal
  - Verify: tests prove that a tick changes no uncommitted file in a repo with an open chat, that each refusal works in both directions, and that the existing tests pass unchanged

**Exit:** the gate is green, nothing is allowed without a clear answer from the owner, and the loop can't delete the work of an open chat.

## 6. Phase 3 — Chat from Telegram

- [ ] **P3-1 — Start, continue and end a chat from the bot**
  - Do: add `/chat` and `/end`, and send text without a command to the open planning chat or chat. Extend `/cancel`, `/status` and `/help`. If the agent name is left out, use the first of `CHAT_AGENTS`; a second word counts as an agent only if it is in `CHAT_AGENTS`. If the repo is missing or unknown, ask with buttons as `/plan` does.
  - Do: run `agent-chat --events` in the existing worker thread, so the bot keeps listening. Refuse all permission requests until P3-2. If chat is off, `/chat` says how to turn it on.
  - Do: keep messages that arrive during an answer and send them next, as planning does. After a restart of the bot, tell the owner that the answer was interrupted; never repeat a message.
  - Files: about 4; `tools/telegram-bot.py`, `tools/agent-bot`, `tests/test-bot-chat.sh`, `tests/helpers.sh`
  - Ref: `Bot.begin`, `Bot.plan` and `Bot.on_answer` in `tools/telegram-bot.py`; `tests/test-bot.sh`
  - Test: restart the bot, send `/chat <repo> what does this project do?`, then a second question, then `/end`; expect answers that belong together
  - Verify: tests cover the whole chat, strangers and groups, chat turned off, planning refused meanwhile and the other way round, a message during an answer, a restart, and that `tests/test-bot.sh` passes unchanged

- [ ] **P3-2 — Approve with buttons**
  - Do: send each permission request with the buttons "Allow once" and "Refuse", and the repo's name, the kind of action and the details from P2-1. Buttons carry a random ID that works once, and never the command itself.
  - Do: keep approvals apart from `pending.json`, so `/plan` buttons and approvals don't replace each other. Say what happened after a press, a timeout or `/cancel`. Text sent while an approval is open is kept for later and is never taken as approval.
  - Files: about 3; `tools/telegram-bot.py`, `tests/test-bot-chat.sh`, `tests/fake-telegram.py`
  - Ref: `Bot.on_button` in `tools/telegram-bot.py`
  - Test: ask the agent to create a file. Press "Refuse"; expect no file. Ask again and press "Allow once"; expect the file
  - Verify: tests cover both buttons, a second press, a button from an earlier turn or before a restart, a stranger's press, the word "yes" as text, and a timeout

- [ ] **P3-3 — Show progress during long answers**
  - Do: show "typing" while the agent works, and one status message with the current step, edited at most every 5 seconds. Send the answer as new messages, so the phone gives a notification. A failure to show progress never stops the answer.
  - Files: about 3; `tools/telegram-bot.py`, `tests/fake-telegram.py`, `tests/test-bot-chat.sh`
  - Test: ask for something that takes a minute; expect one message that changes and then the answer
  - Verify: tests cover the limit on edits, a refused edit, a 429 from Telegram, and that steps are not sent as separate messages

- [ ] **P3-4 — Reopen an earlier chat with `/sessions`**
  - Do: show the last 10 chats as buttons with repo, agent, title and date. Pressing one opens it with the checks of P2-3. If files in the repo changed since the last message, or 24 hours have passed, add a line to the next prompt that asks the agent to read the current files again.
  - Files: about 4; `tools/telegram-bot.py`, `tools/chat.py`, `tests/test-bot-chat.sh`, `tests/test-chat-agent.sh`
  - Test: end a chat, start another one and end it, then open the first with `/sessions` and ask what you talked about; expect that it remembers
  - Verify: tests cover reopening, no chats, a repo that was removed or is busy, a chat that is already open, and an old button

- [ ] **P3-5 — Choose the model with `/model`**
  - Do: read the option with category `model` from the agent's `configOptions`. `/model` shows the current model; `/model <text>` lists at most 10 matches as buttons, because an agent may offer hundreds. Set it with `session/set_config_option`, save it for the chat, and set it again when the session is opened. If the agent offers no such option, say where its own settings are.
  - Files: about 5; `tools/chat.py`, `tools/agent-chat`, `tools/telegram-bot.py`, `tests/fake-acp.py`, `tests/test-bot-chat.sh`
  - Test: send `/model`, then `/model <part of a name>`, press one and ask a question; expect that `/model` shows the new one, also after `/end` and `/sessions`
  - Verify: tests cover choosing, many matches, none, a model that no longer exists, an agent without the option, and `/model` during an answer

**Exit:** the gate is green, and the bot tests run a chat with an approval, a stop and a reopened session from start to end.

## 7. Phase 4 — More agents and the guide

- [ ] **P4-1 — Add Claude Code and other ACP agents**
  - Do: add the start command for Claude Code: the adapter `claude-agent-acp` from the npm package `@agentclientprotocol/claude-agent-acp`. `agent-chat --check` says how to install it if it is missing; the kit never installs it. Check its README for the version, login and settings files.
  - Do: add `CHAT_COMMANDS`, a list of other agents by name and start command, e.g. `declare -A CHAT_COMMANDS=([myagent]="myagent acp")`. Split the command into words without `eval`.
  - Do: for OpenCode and Claude, set the permissions of D-8 as P1-2 does for Kilo. If the kit can't set them for an agent, `--check` prints a warning that the agent's own settings decide what runs without asking.
  - Files: about 6; `tools/chat.py`, `tools/agent-chat`, `tools/config.sh`, `tools/config.local.example.sh`, `tests/fake-acp.py`, `tests/test-chat-agent.sh`
  - Test: install the adapter, add `claude` to `CHAT_AGENTS`, run `agent-chat --check`, then ask Claude and OpenCode in separate chats to create a file; expect an approval request from both
  - Verify: tests cover each start command, a custom command with arguments, characters such as `;` and `$()` that must not run, a missing adapter, and the warning

- [ ] **P4-2 — Describe chat in the README**
  - Do: add "Chat from Telegram" after "Plan from Telegram": setup, commands, how long a chat is kept, approvals, updating and turning it off. Extend "Day to day" and "Troubleshooting".
  - Do: state the risks plainly: whoever controls the Telegram account can approve commands on this machine; approval is not a sandbox; an allowed command can read every file of the user, also `config.local.sh`; allow rules in an agent's own settings may skip the question; messages and answers go through Telegram and the model's provider.
  - Files: about 3; `README.md`, `tools/config.local.example.sh`, `tests/test-readme.sh`
  - Test: follow the new section from the start on this machine
  - Verify: `tests/test-readme.sh` checks that the settings and commands in the section exist, and that a clone has no chat files

**Exit:** the gate is green, and the README is enough to set up a chat with Kilo, OpenCode or Claude Code.

## 8. Guardrails
- Never run the real bot, `agent-tick.sh`, `agent-register`, `agent-plan` or `agent-chat` against the real `tools/state` during a task. Test with `tests/run.sh`, which uses temporary folders.
- Never restart, stop or change the owner's `agent-bot` service or cron jobs. The PR says when the owner must restart the bot.
- Never read or print `tools/config.local.sh`, `.env*` files or tokens.
- Run the whole gate before every commit. A mistake in `lib.sh`, `config.sh`, `agent-tick.sh` or `agent-plan` can stop the loop that builds this plan, so change them as little as possible, and never leave them broken between steps.
- Never send a prompt to a real model in a task. Real chats are for the owner, under Test.
- Never weaken a check on the owner, the private chat, one-time buttons or `.env` files to make a test pass.
- Only Python's standard library and the tools the kit already needs. New packages are for the owner to install.
- When in doubt, refuse the agent's action and tell the owner.

## 9. Traceability
| Need of the owner | Tasks |
|-------------------|-------|
| Interactive work from Telegram | P3-1, P3-3 |
| Any agent | P1-1, P4-1 |
| Any model | P3-5 |
| Remembers the session after a long time | P1-3, P3-4 |
| Approve actions | P2-1, P3-2 |
| Stop an answer | P2-2 |
| The loop deletes nothing from a chat | P2-3 |

## 10. Backlog
| Item | Why later |
|------|-----------|
| Several chats at the same time, one Telegram topic each | Needs a queue and a lock per chat |
| Photos, files and voice | Text is enough to start |
| Turn a chat into a plan | Useful, but `/plan` works after `/end` |
| Pass a chat from one agent to another | Possible with the transcript of P1-3 |
| "Always allow" for safe commands | Only after experience with single approvals |
| Plan and build with any ACP agent | Would replace working code in the loop |

## 11. Progress log
| Date | Phase | Task | Note |
|------|-------|------|------|
| 2026-12-29 | none | none | Plan created. |
