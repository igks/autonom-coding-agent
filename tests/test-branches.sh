#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check evaluates its condition later, so quotes and "unused" values are intended
# Branches and PRs belong to one plan.
# shellcheck source=helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
use_fakes
make_repo
echo "$T/app|.plan/PLAN_new.md" > "$AGENT_HOME/repos.txt"
agent_does 'echo "AGENT_RESULT: WAITING"'

prefix() { bash -c 'source "$AGENT_HOME/lib.sh"; branch_prefix "$1"' _ "$1"; }
check "prefix: normal name" '[ "$(prefix .plan/PLAN_core.md)" = phase/core/ ]'
check "prefix: capitals, spaces and dots" '[ "$(prefix ".agent/PLAN_Rate-limiting v1.2.md")" = phase/rate-limiting-v1-2/ ]'
check "prefix: no name" '[ "$(prefix PLAN_.md)" = phase/plan/ ]'

pr() { echo "{\"number\": $1, \"state\": \"$2\", \"headRefName\": \"$3\", \"createdAt\": \"2026-01-0$4\"}"; }

echo TASK_CLOSED > "$STATE/app.result"
echo "[$(pr 1 MERGED phase/old/1-1-setup 3), $(pr 2 OPEN phase/new/1-1-setup 2)]" > "$T/api/prs"; tick
check "another plan's merged PR is not approval" '[ "$(runs)" = 0 ]'
check "agent-status shows this plan's PR" '"$AGENT_HOME/agent-status" | grep "#2 OPEN" > /dev/null'

echo "[$(pr 1 MERGED phase/newer/1-1-setup 3), $(pr 2 OPEN phase/new/1-1-setup 2)]" > "$T/api/prs"; tick
check "a similar plan name is not mixed up" '[ "$(runs)" = 0 ]'

echo "[$(pr 2 MERGED phase/new/1-1-setup 2)]" > "$T/api/prs"; tick
check "this plan's merged PR starts the agent" '[ "$(runs)" = 1 ]'
check "prompt names the skill, plan and prefix" \
  'grep -qx "Use the execute-plan skill. execute .plan/PLAN_new.md" "$T/prompt" && grep -qx "Mode: unattended" "$T/prompt" && grep -qx "BRANCH_PREFIX: phase/new/" "$T/prompt"'

skill="$KIT/skills/execute-plan"
check "the skill has a file for each mode and picks it by the line the loop sends" \
  '[ -s "$skill/attended.md" ] && [ -s "$skill/unattended.md" ] && grep -q "\`Mode: unattended\`.*\`unattended.md\`" "$skill/SKILL.md" && grep -q "\`attended.md\`" "$skill/SKILL.md"'
check "the unattended file has every result the loop accepts" \
  '(for word in $(grep -m1 -oE "\(TASK_CLOSED[A-Z_|]*\)" "$KIT/tools/lib.sh" | tr "()|" "   "); do grep -q "^| \`$word\`" "$skill/unattended.md" || exit 1; done)'

echo "[$(pr 2 MERGED phase/new/1-1-setup 2), $(pr 3 OPEN phase/new/1-2-login 3)]" > "$T/api/prs"
echo TASK_CLOSED > "$STATE/app.result"; tick
check "an earlier merged task does not start the agent while the next PR is open" '[ "$(runs)" = 1 ]'

echo PHASE_CLOSED > "$STATE/app.result"; tick
check "state from before PRs were per task: still waits for review" '[ "$(runs)" = 1 ]'
echo "[$(pr 3 MERGED phase/new/1-setup 3)]" > "$T/api/prs"; tick
check "state from before PRs were per task: merge starts the agent" '[ "$(runs)" = 2 ]'

finish
