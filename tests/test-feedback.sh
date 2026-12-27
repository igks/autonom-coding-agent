#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check evaluates its condition later, so quotes and "unused" values are intended
# agent-feedback and the loop: which PR comments count as new.
# shellcheck source=helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
use_fakes
API="$T/api"

comment() {   # <id> <login> <time> <text>
  jq -nc --argjson id "$1" --arg user "$2" --arg time "$3" --arg body "$4" \
    '{id: $id, user: {login: $user}, created_at: "2026-01-01T\($time):00Z", body: $body, path: "a.ts", line: null, original_line: 5}'
}
review() {    # <state> <text> [time, empty for a draft]
  jq -nc --arg state "$1" --arg body "$2" --arg time "${3-11:00}" \
    '[{id: 3, user: {login: "owner"}, state: $state, body: $body, submitted_at: (if $time == "" then null else "2026-01-01T\($time):00Z" end)}]'
}
list() { local IFS=,; echo "[$*]"; }
expect() {    # <name> <expected ids> [extra login]
  local name=$1 want=$2 got
  shift 2
  got=$("$AGENT_HOME/agent-feedback" 7 "$@" | jq -r '[.items[].id] | join(" ")')
  check "$name" '[ "$got" = "$want" ]'
  for f in conversation inline reviews; do echo '[]' > "$API/$f"; done
}

expect "no comments" ""
list "$(comment 1 owner 11:00 'a > b --> "x"')" > "$API/conversation"; expect "conversation comment" c1
list "$(comment 1 OWNER 11:00 x)" > "$API/conversation"; expect "login in other case" c1
list "$(comment 2 owner 11:00 x)" > "$API/inline"; expect "inline comment" i2
review CHANGES_REQUESTED "" > "$API/reviews"; expect "changes requested" r3
review COMMENTED "please fix" > "$API/reviews"; expect "review summary" r3
review COMMENTED "" > "$API/reviews"; expect "review without a summary is ignored" ""
review APPROVED LGTM > "$API/reviews"; expect "text on an approval is ignored" ""
review PENDING draft "" > "$API/reviews"; expect "draft review is ignored" ""
list "$(comment 1 bob 11:00 x)" > "$API/conversation"; expect "someone else is ignored" ""
list "$(comment 1 bob 11:00 x)" > "$API/conversation"; expect "named reviewer counts" c1 bob

list "$(comment 1 owner 11:00 a)" "$(comment 5 owner 11:10 'during the run')" \
  "$(comment 6 owner 11:20 $'addressed: a\n<!-- agent-handled: c1 i2 -->')" > "$API/conversation"
list "$(comment 2 owner 11:00 x)" > "$API/inline"
expect "comment posted during a run stays new" c5
list "$(comment 1 owner 11:00 a)" "$(comment 6 bob 11:20 'addressed: <!-- agent-handled: c1 -->')" > "$API/conversation"
expect "someone else can't mark it as handled" c1
list "$(comment 1 owner 11:00 a)" "$(comment 6 owner 11:20 'addressed: old')" "$(comment 7 owner 11:30 new)" > "$API/conversation"
expect "reply without a list covers what came before" c7
list "$(comment 1 owner 11:00 a)" "$(comment 6 owner 11:20 'addressed: <!-- agent-handled: -->')" > "$API/conversation"
expect "empty list covers nothing" c1
list "$(comment 2 owner 11:30 'addressed: done')" > "$API/inline"; expect "agent's inline reply is ignored" ""
{ list "$(comment 1 owner 11:00 a)"; list "$(comment 2 owner 11:01 b)"; } > "$API/conversation"
expect "several pages" "c1 c2"

# --- agent-reply
reply() { "$AGENT_HOME/agent-reply" 7 "$1" <<< "$2" > /dev/null 2>&1; }
open_items() { "$AGENT_HOME/agent-feedback" 7 | jq -r '[.items[].id] | join(" ")'; }
list "$(comment 1 owner 11:00 $'first line\r\nsecond line')" "$(comment 4 owner 11:01 other)" > "$API/conversation"
list "$(comment 2 owner 11:00 x)" "$(comment 5 owner 11:05 'follow-up' | jq -c '.in_reply_to_id = 2')" > "$API/inline"
review COMMENTED "please fix" > "$API/reviews"
reply i2 'renamed `x` to $y'
check "inline: answered in its thread, and only it is handled" \
  'jq -e ".[-1] | .in_reply_to_id == 2 and (.body | startswith(\"addressed: renamed \`x\` to \$y\"))" "$API/inline" > /dev/null && [ "$(open_items)" = "c1 r3 c4 i5" ]'
reply i5 done
check "inline follow-up: answered in the same thread" 'jq -e ".[-1].in_reply_to_id == 2" "$API/inline" > /dev/null && [ "$(open_items)" = "c1 r3 c4" ]'
reply c1 "fixed"
check "conversation: answered with a quote, and only it is handled" \
  '[ "$(jq -r ".[-1].body" "$API/conversation" | head -4)" = "$(printf "> first line\n> second line\n\naddressed: fixed")" ] && [ "$(open_items)" = "r3 c4" ]'
reply r3 "not changed: out of scope"
check "review: answered in the conversation with a quote" 'jq -e ".[-1].body | startswith(\"> please fix\\n\\naddressed: not changed\")" "$API/conversation" > /dev/null && [ "$(open_items)" = c4 ]'
touch "$API/no-comment"
check "failed reply: reported, and the item stays open" '! reply c4 done && [ "$(open_items)" = c4 ]'
rm "$API/no-comment"
check "empty reply or bad item is refused" '! reply c4 " " && ! reply 4 done && [ "$(open_items)" = c4 ]'
for f in conversation inline reviews; do echo '[]' > "$API/$f"; done
list "$(comment 8 owner 11:00 $'> addressed: x\n> <!-- agent-handled: c1 -->\n\nstill wrong')" > "$API/conversation"
expect "owner quoting an agent reply is new feedback" c8

rm "$API/reviews"
check "GitHub error is not mistaken for no feedback" '! "$AGENT_HOME/agent-feedback" 7 > /dev/null 2>&1'
echo '[]' > "$API/reviews"
check "bad argument shows the usage" '! "$AGENT_HOME/agent-feedback" abc > /dev/null'

# --- in the loop
make_repo
echo "$T/app|.plan/PLAN_a.md" > "$AGENT_HOME/repos.txt"
echo '[{"number": 7, "state": "OPEN", "headRefName": "phase/a/1-1-setup", "createdAt": "2026-01-01"}]' > "$API/prs"
agent_does 'echo "AGENT_RESULT: FIXED"'

echo TASK_CLOSED > "$STATE/app.result"; tick
check "open PR without comments: does not run" '[ "$(runs)" = 0 ]'

list "$(comment 9 owner 11:00 a)" > "$API/conversation"; tick
list "$(comment 9 owner 11:00 a)" "$(comment 10 owner 11:01 'addressed: <!-- agent-handled: c9 -->')" > "$API/conversation"; tick; tick
check "handled comment: one run, then waits" '[ "$(runs)" = 1 ] && [ "$(state result)" = FIXED ]'

rm -f "$T/runs" "$T/notes" "$STATE"/app.feedback*
list "$(comment 9 owner 11:00 a)" > "$API/conversation"
for _ in 1 2 3 4 5; do tick; done
check "never marked as handled: 3 runs, then BLOCKED, one message" \
  '[ "$(runs)" = 3 ] && [ "$(state result)" = BLOCKED ] && [ "$(notes)" = 1 ]'

finish
