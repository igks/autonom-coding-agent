# Attended mode

The owner is in the session. You do one task, leave it **uncommitted**, and the owner reviews it in the local folder. `approve` commits it. All tasks of the plan go on one local branch, `feature/<plan>`.

- Never push, open a pull request, comment on GitHub or send a notification, unless the owner asks for it in this session.
- Don't print an `AGENT_RESULT` line.
- Ask when you need a decision. Don't guess, and don't mark the run blocked for something the owner can answer now.
- Uncommitted work may be the owner's. Never reset, clean, stash, overwrite or discard it.

`§<number>` refers to `SKILL.md`, `§A<number>` to this file.

## A1. Check the folder

Do this before any checkout or edit.

1. **Not a folder of the cron loop.** The loop deletes uncommitted work in its folders:

   ```bash
   cat ~/agent-kit/tools/repos.txt ~/agent-kit/tools/state/planning/*/dir 2>/dev/null | cut -d'|' -f1 | grep -Fx "$(git rev-parse --show-toplevel)"
   ```

   If this prints the folder, stop. Tell the owner to use another clone, or to release this folder first: `agent-register --remove` if the loop runs a plan here, `agent-plan cancel` if a plan is being written or reviewed here.
2. **Read** as in §2.
3. **Uncommitted changes** are fine if they are the plan file, other files in the plan's folder, or the work of the task that is `[~]`. For anything else, list the files and ask the owner what to do.
4. **Not already run by the loop.** If a branch `phase/<plan>/...` exists (`git branch -a --list '*phase/<plan>/*'`) with commits that are not on the base branch, a task may be in review on GitHub. Tell the owner and ask how to continue.

## A2. The feature branch

One branch for the whole plan: `feature/<plan>`, e.g. `feature/rate-limiting`. Later sessions use it again.

- **It exists:** check it out if you are not on it. If all its commits are already on the base branch, bring it up to date with `git merge --ff-only <base>`.
- **It does not exist:** create it before the first edit.
  1. If there is a remote, run `git fetch origin`. If that fails, continue with what is here and say so.
  2. If you are on the base branch, update it with `git merge --ff-only origin/<base>`. If that is not possible, for example because it has local commits, leave it as it is and say so.
  3. `git checkout -b feature/<plan>`. An uncommitted plan file comes along.

  If you are on another branch than base, ask whether to start from it or from base.

If git refuses a checkout or merge because of uncommitted changes, stop and ask. Never force it.

The plan file in the working folder, on this branch, is the truth. It doesn't have to be on GitHub or even be committed.

## A3. What to do in this run

A task that is `[~]` is **in review** if its newest Progress Log row starts with "Ready for review". Otherwise it was interrupted.

| State of the plan | The owner said | Do |
| --- | --- | --- |
| A task is in review | `approve`, or clearly the same in other words | §A5 |
| | `fix: <text>`, or asks for a change | §A6 |
| | only `execute <plan-file>` | Print the reminder from §A4 and stop. This is not an approval |
| | a question | Answer it. The task stays in review |
| A task was interrupted | anything | Compare its uncommitted changes with the task, tell the owner what is there, and finish it from there (§4) |
| A task is `[!]` | anything | Give the reason from the Progress Log and ask if it is solved. If so, set it to `[~]` and continue |
| None of these | `execute <plan-file>` | Find the current task (§3) and execute it (§4), then §A4 |
| None of these | `fix: <text>` | A fix to an approved task: §A6 |
| All phases are done | anything else | §A7 |

`skip P<x>-<y>: <reason>`: mark the task `[-]`, log the reason, and continue with the next task. If that task has uncommitted work, ask first what should happen with it. If another task is in review, that one must be approved first.

A task that needed no code (§4 step 3) or was skipped has nothing to review. Mention it in the report and continue with the next task. Its plan update is committed with that task.

**Count the files** (§5) with this; it leaves the owner's staging alone:

```bash
git status --porcelain -uall
```

Leave out the plan file and files that are not part of the task.

## A4. Hand over for review

1. The phase gate has passed on the code as it is now.
2. In the plan, keep the task `[~]` and add its Progress Log row, starting with "Ready for review": what changed, tests added, test counts. A new session needs this to know where you stopped.
3. Run `git add -N <new files of the task>`, so that new files show up in `git diff`. Stage and commit nothing.
4. Give the report (§6), then:

   > **P<N>-<n> is ready for your review.** Nothing is committed yet.
   >
   > - Look at it: `git diff`
   > - Test it: <exact steps: how to start the app, what to do, what to expect. Start from the task's _Test_ line. If there is nothing to try by hand, give the test command>
   > - Then say `approve` to commit it and start the next task, `approve and stop` to only commit it, or `fix: <what to change>`.

   For the last task of a phase, add the Exit line with its evidence.
5. Stop and wait. Never approve for the owner.

## A5. Approve

1. Look at `git status` and `git diff`. The owner may have edited files during the review: keep those edits. If a changed file has nothing to do with the task, ask whether it belongs in the commit.
2. Run the phase gate again if the code may have changed since it last passed, or if you can't tell. If it fails, show the failure, fix it, and hand over again (§A4) instead of committing.
3. Complete the task in the plan (§4), but change its "Ready for review" row into the final row instead of adding another.
4. Commit once: `P<N>-<n>: <short summary>`. Stage the files of the task by name, never with `git add -A`.
   - Add the plan file if git tracks it. If it is untracked, leave it untracked: some owners keep plans out of git. If `git ls-files --error-unmatch <plan-file>` fails, it is untracked.
   - If a commit hook fails, fix the cause and commit again; never use `--no-verify`. If the fix changes more than formatting, hand over again (§A4).
5. If this closed a phase, clean up your temporary files (§8).
6. Say what was committed. Continue with the next task (§3), unless the owner said to stop. If no task is left, go to §A7.

## A6. Fix

1. Make the requested changes in the same uncommitted work. If something is unclear or you disagree, say so and ask.
2. Run the affected tests and the phase gate again. If the task now has more than 30 files, tell the owner; don't split it during the review.
3. Update the "Ready for review" row, and hand over again (§A4). Say what changed in this round and what did not.

If the fix concerns a task that is already committed:

- **No task is in review:** make the change, add a Progress Log row "Ready for review: fix P<N>-<n>, <what>", and hand it over. Leave the task `[x]`. On `approve`, turn the row into the final one and commit as `P<N>-<n>: fix <short summary>`. In a new session, such a row with uncommitted changes means this fix is in review.
- **Another task is in review:** ask whether to include the fix in it or do it after the approval.

## A7. All tasks are done

1. If a plan update is not committed yet, for example because the last task was skipped, and git tracks the plan, commit it as `plan: all phases complete`.
2. Report: the branch, its commits (`git log --oneline <base>..feature/<plan>`), and that nothing was pushed.
3. Ask what should happen with the branch: leave it, push it, or push it and open one pull request for the whole plan. Do only what the owner chooses.
4. As the very last step, clean up again (§8): before you ask if you no longer need the files, otherwise after the choice is carried out.

## Blocked

1. Stop, keep the uncommitted work, and explain the problem with the options you see and the one you suggest.
2. Continue when the owner has answered. If the answer settles a decision, record it in the plan's decision log as `DECIDED` with the date.
3. Only if the owner wants to leave it for later: mark the task `[!]` and add a Progress Log row with the reason. Don't commit half-finished work unless the owner asks.
